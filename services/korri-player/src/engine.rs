//! GStreamer's playbin driven by the treaty's commands (ADR 0112).
//!
//! One thread owns the engine and takes every input from one channel:
//! korrid's commands, the bus, what the output heard, probe results and a
//! one-second tick. Only `about-to-finish`, which GStreamer calls from a
//! streaming thread, shares state with it (`Handoff`). The engine never holds
//! that lock across a playbin call: a state change can wait for a streaming
//! thread that waits for the lock.
use crate::item::{Item, SourceSetup};
use crate::output::Output;
use crate::probe;
use crate::ring::Heard;
use gst::prelude::*;
use gstreamer as gst;
use korri_player_treaty::{Command, Event};
use std::collections::HashMap;
use std::sync::{mpsc, Arc, Mutex};

pub enum Msg {
    Command(Command),
    Bus(gst::Message),
    Heard(Heard),
    Probed {
        token: u64,
        item: Item,
        outcome: Result<(), probe::Failure>,
    },
    Tick,
}

/// What `about-to-finish` and the engine share.
#[derive(Default)]
struct Handoff {
    /// Probed and ready for `about-to-finish`.
    ready: Option<Item>,
    /// Given to playbin; becomes current at its stream-start.
    queued: Option<Item>,
    /// `about-to-finish` came with nothing ready: hand the next item at once
    /// when its probe passes.
    missed: bool,
}

pub struct Engine {
    playbin: gst::Element,
    setup: SourceSetup,
    output: Output,
    events: mpsc::Sender<Event>,
    inbox: mpsc::Sender<Msg>,
    handoff: Arc<Mutex<Handoff>>,
    /// The item playbin decodes. The output may still be playing the one
    /// before it for a few hundred milliseconds.
    current: Option<Item>,
    probing: Option<u64>,
    token: u64,
    awaiting_preroll: bool,
    /// An error was reported for this pipeline run; later ones repeat it.
    failed: bool,
    upstream_eos: bool,
    want_playing: bool,
    buffering: bool,
    durations: HashMap<String, f64>,
}

/// The treaty's `kind` for a GStreamer error.
pub fn error_kind(error: &gst::glib::Error) -> &'static str {
    if error.is::<gst::ResourceError>() {
        "resource"
    } else if error.is::<gst::StreamError>() {
        "stream"
    } else if error.is::<gst::CoreError>() {
        "core"
    } else {
        "other"
    }
}

fn seconds(t: gst::ClockTime) -> f64 {
    t.nseconds() as f64 / 1e9
}

impl Engine {
    pub fn new(
        audio_sink: gst::Element,
        output: Output,
        events: mpsc::Sender<Event>,
        inbox: mpsc::Sender<Msg>,
    ) -> Result<Self, String> {
        // playbin, not playbin3: GStreamer 1.28's playbin3 loses most of an
        // Ogg/Opus item over HTTP (oggdemux's push-mode duration check and
        // seek back); playbin plays it whole and without a gap (bench, 2026-12-09).
        let playbin = gst::ElementFactory::make("playbin")
            .build()
            .map_err(|e| format!("playbin: {e}"))?;
        playbin.set_property_from_str("flags", "audio+buffering");
        playbin.set_property("audio-sink", &audio_sink);
        let setup = SourceSetup::install(&playbin);
        let handoff = Arc::new(Mutex::new(Handoff::default()));
        {
            let handoff = handoff.clone();
            let ring = output.ring.clone();
            let setup = setup.clone();
            playbin.connect("about-to-finish", false, move |args| {
                let playbin = args[0].get::<gst::Element>().ok()?;
                let mut h = handoff.lock().unwrap();
                match h.ready.take() {
                    Some(next) => {
                        eprintln!("korri-player: about-to-finish: hand {}", next.id);
                        ring.lock().unwrap().hand(&next.id, true);
                        setup.load(&playbin, &next);
                        h.queued = Some(next);
                    }
                    None => h.missed = true,
                }
                None
            });
        }
        let bus = playbin.bus().ok_or("playbin has no bus")?;
        {
            let inbox = inbox.clone();
            std::thread::Builder::new()
                .name("bus".into())
                .spawn(move || {
                    for message in bus.iter_timed(gst::ClockTime::NONE) {
                        if inbox.send(Msg::Bus(message)).is_err() {
                            return;
                        }
                    }
                })
                .map_err(|e| e.to_string())?;
        }
        Ok(Engine {
            playbin,
            setup,
            output,
            events,
            inbox,
            handoff,
            current: None,
            probing: None,
            token: 0,
            awaiting_preroll: false,
            failed: false,
            upstream_eos: false,
            want_playing: false,
            buffering: false,
            durations: HashMap::new(),
        })
    }

    pub fn run(mut self, inbox: mpsc::Receiver<Msg>) {
        for msg in inbox {
            match msg {
                Msg::Command(Command::Quit) => break,
                Msg::Command(command) => self.command(command),
                Msg::Bus(message) => self.bus(&message),
                Msg::Heard(heard) => self.heard(heard),
                Msg::Probed {
                    token,
                    item,
                    outcome,
                } => self.probed(token, item, outcome),
                Msg::Tick => self.tick(),
            }
        }
        let _ = self.playbin.set_state(gst::State::Null);
    }

    fn emit(&self, event: Event) {
        let _ = self.events.send(event);
    }

    fn command(&mut self, command: Command) {
        match command {
            Command::LoadCurrent { id, url, headers } => self.load(
                true,
                Item {
                    id,
                    url,
                    headers: headers.unwrap_or_default(),
                },
            ),
            Command::LoadNext { id, url, headers } => self.load(
                false,
                Item {
                    id,
                    url,
                    headers: headers.unwrap_or_default(),
                },
            ),
            Command::Play => {
                self.want_playing = true;
                self.output.set_active(true);
            }
            Command::Pause => {
                self.want_playing = false;
                self.output.set_active(false);
            }
            Command::Seek { pos } => self.seek(pos),
            Command::Quit => {}
        }
    }

    fn load(&mut self, current: bool, item: Item) {
        if !item.valid() {
            self.emit(Event::Error {
                id: Some(item.id),
                kind: "protocol".into(),
                message: "invalid HTTP load".into(),
            });
        } else if current {
            self.load_current(item);
        } else {
            self.load_next(item);
        }
    }

    fn load_current(&mut self, item: Item) {
        self.output.set_active(false);
        self.want_playing = false;
        let _ = self.playbin.set_state(gst::State::Null);
        *self.handoff.lock().unwrap() = Handoff::default();
        self.token += 1;
        self.probing = None;
        self.output.ring.lock().unwrap().reset(&item.id);
        self.awaiting_preroll = true;
        self.failed = false;
        self.upstream_eos = false;
        self.buffering = false;
        self.durations.clear();
        self.setup.load(&self.playbin, &item);
        let id = item.id.clone();
        self.current = Some(item);
        // The pipeline runs while the player is paused: it fills the ring,
        // and the inactive stream consumes nothing.
        if self.playbin.set_state(gst::State::Playing).is_err() {
            self.fail_current(Some(id), "state", "cannot start the pipeline".into());
        }
    }

    fn load_next(&mut self, item: Item) {
        if self.current.is_none() {
            self.emit(Event::Error {
                id: Some(item.id),
                kind: "protocol".into(),
                message: "load_next without a current item".into(),
            });
            return;
        }
        self.token += 1;
        self.probing = Some(self.token);
        // A newer next replaces one that was probed but not yet handed.
        self.handoff.lock().unwrap().ready = None;
        let (token, inbox) = (self.token, self.inbox.clone());
        let spawned = std::thread::Builder::new()
            .name("probe".into())
            .spawn(move || {
                let outcome = probe::probe(&item);
                let _ = inbox.send(Msg::Probed {
                    token,
                    item,
                    outcome,
                });
            });
        if let Err(e) = spawned {
            eprintln!("korri-player: cannot start a probe: {e}");
        }
    }

    fn probed(&mut self, token: u64, item: Item, outcome: Result<(), probe::Failure>) {
        if self.probing != Some(token) {
            return;
        }
        self.probing = None;
        if let Err(failure) = outcome {
            eprintln!(
                "korri-player: next {} failed its probe: {}",
                item.id, failure.message
            );
            self.emit(Event::Error {
                id: Some(item.id),
                kind: failure.kind.into(),
                message: failure.message,
            });
            return;
        }
        let mut h = self.handoff.lock().unwrap();
        if !h.missed {
            h.ready = Some(item);
            return;
        }
        h.missed = false;
        if self.upstream_eos || self.failed {
            // Too late for this run: the current item ends, korrid hears
            // `ended` and loads this one as current.
            eprintln!("korri-player: next {} arrived after the end", item.id);
            return;
        }
        // playbin asked already; it still takes a uri until its source ends.
        eprintln!("korri-player: hand {} after about-to-finish", item.id);
        self.output.ring.lock().unwrap().hand(&item.id, true);
        h.queued = Some(item.clone());
        drop(h);
        self.setup.load(&self.playbin, &item);
    }

    fn seek(&mut self, pos: f64) {
        if self.current.is_none() || !pos.is_finite() || pos < 0.0 {
            self.emit(Event::Error {
                id: None,
                kind: "protocol".into(),
                message: "seek needs a current item and a position of 0 or more".into(),
            });
            return;
        }
        self.output.ring.lock().unwrap().flush(pos);
        self.upstream_eos = false;
        self.handoff.lock().unwrap().missed = false;
        let target = gst::ClockTime::from_nseconds((pos * 1e9) as u64);
        let flags = gst::SeekFlags::FLUSH | gst::SeekFlags::ACCURATE;
        if self.playbin.seek_simple(flags, target).is_err() {
            let id = self.current.as_ref().map(|c| c.id.clone());
            self.emit(Event::Error {
                id,
                kind: "seek".into(),
                message: "seek failed".into(),
            });
        }
    }

    fn heard(&mut self, heard: Heard) {
        match heard {
            Heard::Started { id } => self.emit(Event::Started { id }),
            Heard::Switched { from, id, gapless } => {
                self.emit(Event::Switched { from, id, gapless })
            }
            Heard::Ended { id } => {
                self.want_playing = false;
                self.output.set_active(false);
                self.emit(Event::Ended { id });
            }
        }
    }

    fn tick(&self) {
        if !self.want_playing {
            return;
        }
        let (id, pos) = {
            let ring = self.output.ring.lock().unwrap();
            if ring.has_ended() {
                return;
            }
            let Some(id) = ring.playing_id() else { return };
            (id.to_owned(), ring.position())
        };
        let dur = self.durations.get(&id).copied();
        self.emit(Event::Position { id, pos, dur });
    }

    fn bus(&mut self, message: &gst::Message) {
        use gst::MessageView as M;
        match message.view() {
            M::StreamStart(_) => {
                if let Some(next) = self.handoff.lock().unwrap().queued.take() {
                    self.current = Some(next);
                }
            }
            M::AsyncDone(_) if self.awaiting_preroll => {
                self.awaiting_preroll = false;
                let dur = self.note_duration();
                let mut query = gst::query::Seeking::new(gst::Format::Time);
                let seekable = self.playbin.query(&mut query) && query.result().0;
                if let Some(current) = &self.current {
                    let id = current.id.clone();
                    self.emit(Event::Loaded { id, dur, seekable });
                }
            }
            M::DurationChanged(_) => {
                self.note_duration();
            }
            M::Eos(_) => self.upstream_eos = true,
            M::Buffering(b) => self.on_buffering(b.percent()),
            M::Error(e) => {
                let kind = error_kind(&e.error());
                self.on_error(kind, "cannot play this stream".into());
            }
            _ => {}
        }
    }

    /// The current item's duration, kept by id: the output may still be
    /// playing the item before it.
    fn note_duration(&mut self) -> Option<f64> {
        let dur = self
            .playbin
            .query_duration::<gst::ClockTime>()
            .map(seconds)?;
        let id = self.current.as_ref()?.id.clone();
        self.durations.insert(id, dur);
        Some(dur)
    }

    fn on_buffering(&mut self, percent: i32) {
        // The pipeline is paced by the ring, not a clock, so buffering only
        // informs korrid; a stall is heard as silence.
        let percent = percent.clamp(0, 100) as u8;
        if percent < 100 && !self.buffering {
            self.buffering = true;
            self.emit(Event::Buffering { percent });
        } else if percent == 100 && self.buffering {
            self.buffering = false;
            self.emit(Event::Buffering { percent });
        }
    }

    fn on_error(&mut self, kind: &str, message: String) {
        if self.failed {
            return;
        }
        self.failed = true;
        let queued = self.handoff.lock().unwrap().queued.take();
        if let Some(next) = queued {
            // A next item that passed its probe and failed in playbin still
            // takes the pipeline down. The current item plays out what the
            // ring holds, then ends.
            let _ = self.playbin.set_state(gst::State::Null);
            let mut ring = self.output.ring.lock().unwrap();
            ring.take_back();
            ring.mark_eos();
            drop(ring);
            self.emit(Event::Error {
                id: Some(next.id),
                kind: kind.into(),
                message,
            });
            return;
        }
        let id = self.current.as_ref().map(|c| c.id.clone());
        self.fail_current(id, kind, message);
    }

    fn fail_current(&mut self, id: Option<String>, kind: &str, message: String) {
        self.failed = true;
        self.want_playing = false;
        self.output.set_active(false);
        let _ = self.playbin.set_state(gst::State::Null);
        let mut ring = self.output.ring.lock().unwrap();
        let pos = ring.position();
        ring.flush(pos);
        drop(ring);
        self.emit(Event::Error {
            id,
            kind: kind.into(),
            message,
        });
    }
}
