//! The treaty's commands drive one clocked playbin (ADR 0112, ADR 0123).
//!
//! One thread owns the engine and takes every input from one channel:
//! korrid's commands, the bus, the window's size and a one-second tick.
use crate::item::{Item, SourceSetup};
use crate::pipeline::{element_is_hardware_decoder, Pipeline};
use gst::prelude::*;
use gstreamer as gst;
use korri_player_treaty::{Command, Event};
use std::sync::mpsc;

pub enum Msg {
    Command(Command),
    /// A bus message, with the generation of the pipeline that sent it.
    Bus(u64, gst::Message),
    Resized(i32, i32),
    Tick,
}

pub struct Engine {
    pipeline: Pipeline,
    window: u64,
    setup: SourceSetup,
    events: mpsc::Sender<Event>,
    inbox: mpsc::Sender<Msg>,
    size: Option<(i32, i32)>,
    current: Option<Item>,
    awaiting_preroll: bool,
    loaded_sent: bool,
    pending_seek: Option<f64>,
    /// The last seek before the item started: a software retry seeks there.
    seek_before_start: Option<f64>,
    want_playing: bool,
    started: bool,
    ended: bool,
    /// An error was reported for this item; later ones repeat it.
    failed: bool,
    buffering: bool,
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
        window: u64,
        events: mpsc::Sender<Event>,
        inbox: mpsc::Sender<Msg>,
    ) -> Result<Self, String> {
        let setup = SourceSetup::default();
        let pipeline = Pipeline::build(window, false, 0, &setup, inbox.clone())?;
        Ok(Engine {
            pipeline,
            window,
            setup,
            events,
            inbox,
            size: None,
            current: None,
            awaiting_preroll: false,
            loaded_sent: false,
            pending_seek: None,
            seek_before_start: None,
            want_playing: false,
            started: false,
            ended: false,
            failed: false,
            buffering: false,
        })
    }

    pub fn run(mut self, inbox: mpsc::Receiver<Msg>) {
        for msg in inbox {
            match msg {
                Msg::Command(Command::Quit) => break,
                Msg::Command(command) => self.command(command),
                Msg::Bus(generation, message) if generation == self.pipeline.generation => {
                    self.bus(&message)
                }
                Msg::Bus(..) => {}
                Msg::Resized(width, height) => {
                    self.size = Some((width, height));
                    self.pipeline.resize(width, height);
                }
                Msg::Tick => self.tick(),
            }
        }
        if self.current.is_some() {
            eprintln!("korri-video-player: quit: {}", self.pipeline.report());
        }
        let _ = self.pipeline.playbin.set_state(gst::State::Null);
    }

    fn emit(&self, event: Event) {
        let _ = self.events.send(event);
    }

    fn set_state(&self, state: gst::State) -> bool {
        self.pipeline.playbin.set_state(state).is_ok()
    }

    fn command(&mut self, command: Command) {
        match command {
            Command::LoadCurrent { id, url, headers } => {
                let item = Item {
                    id,
                    url,
                    headers: headers.unwrap_or_default(),
                };
                if item.valid() {
                    self.load_current(item);
                } else {
                    self.emit(Event::Error {
                        id: Some(item.id),
                        kind: "protocol".into(),
                        message: "invalid HTTP load".into(),
                    });
                }
            }
            Command::LoadNext { id, .. } => self.emit(Event::Error {
                id: Some(id),
                kind: "protocol".into(),
                message: "the video player takes no next item".into(),
            }),
            Command::Play => self.play(),
            Command::Pause => {
                self.want_playing = false;
                if self.current.is_some() && !self.failed {
                    self.set_state(gst::State::Paused);
                }
            }
            Command::Seek { pos } => self.seek(pos),
            Command::Quit => {}
        }
    }

    /// A new pipeline replaces the current one: generation goes up, so the
    /// old pipeline's late bus messages are dropped.
    fn rebuild(&mut self, software: bool) -> Result<(), String> {
        let generation = self.pipeline.generation + 1;
        let pipeline = Pipeline::build(
            self.window,
            software,
            generation,
            &self.setup,
            self.inbox.clone(),
        )?;
        self.pipeline = pipeline;
        if let Some((width, height)) = self.size {
            self.pipeline.resize(width, height);
        }
        Ok(())
    }

    fn load_current(&mut self, item: Item) {
        if self.current.is_some() {
            eprintln!("korri-video-player: replaced: {}", self.pipeline.report());
        }
        self.set_state(gst::State::Null);
        let id = item.id.clone();
        self.current = Some(item);
        self.want_playing = false;
        self.loaded_sent = false;
        self.pending_seek = None;
        self.seek_before_start = None;
        if self.pipeline.software {
            if let Err(e) = self.rebuild(false) {
                self.fail(Some(id), "core", format!("cannot build the pipeline: {e}"));
                return;
            }
        }
        self.start_item();
    }

    /// Prerolls the current item, paused, in the pipeline there is now.
    fn start_item(&mut self) {
        let Some(item) = self.current.clone() else {
            return;
        };
        self.awaiting_preroll = true;
        self.started = false;
        self.ended = false;
        self.failed = false;
        self.buffering = false;
        self.setup.load(&self.pipeline.playbin, &item);
        if !self.set_state(gst::State::Paused) {
            self.fail(Some(item.id), "state", "cannot start the pipeline".into());
        }
    }

    fn play(&mut self) {
        self.want_playing = true;
        if self.current.is_some()
            && !self.failed
            && !self.awaiting_preroll
            && !self.buffering
            && !self.ended
        {
            self.set_state(gst::State::Playing);
        }
    }

    fn seek(&mut self, pos: f64) {
        if self.current.is_none() || self.failed || !pos.is_finite() || pos < 0.0 {
            self.emit(Event::Error {
                id: None,
                kind: "protocol".into(),
                message: "seek needs a current item and a position of 0 or more".into(),
            });
            return;
        }
        if !self.started {
            self.seek_before_start = Some(pos);
        }
        if self.awaiting_preroll {
            self.pending_seek = Some(pos);
            return;
        }
        self.ended = false;
        let target = gst::ClockTime::from_nseconds((pos * 1e9) as u64);
        let flags = gst::SeekFlags::FLUSH | gst::SeekFlags::ACCURATE;
        if self.pipeline.playbin.seek_simple(flags, target).is_err() {
            let id = self.current.as_ref().map(|c| c.id.clone());
            self.emit(Event::Error {
                id,
                kind: "seek".into(),
                message: "seek failed".into(),
            });
        } else if self.want_playing && !self.buffering {
            // A seek after the end leaves the pipeline paused.
            self.set_state(gst::State::Playing);
        }
    }

    fn tick(&self) {
        if !self.want_playing || !self.started || self.ended || self.failed {
            return;
        }
        let Some(current) = &self.current else { return };
        let playbin = &self.pipeline.playbin;
        let Some(pos) = playbin.query_position::<gst::ClockTime>().map(seconds) else {
            return;
        };
        let dur = playbin.query_duration::<gst::ClockTime>().map(seconds);
        self.emit(Event::Position {
            id: current.id.clone(),
            pos,
            dur,
        });
    }

    fn bus(&mut self, message: &gst::Message) {
        use gst::MessageView as M;
        let from_playbin = message.src() == Some(self.pipeline.playbin.upcast_ref());
        match message.view() {
            M::AsyncDone(_) if self.awaiting_preroll => self.prerolled(),
            M::StateChanged(s) if from_playbin && s.current() == gst::State::Playing => {
                if !self.started {
                    if let Some(current) = &self.current {
                        self.started = true;
                        eprintln!("korri-video-player: started: {}", self.pipeline.report());
                        self.emit(Event::Started {
                            id: current.id.clone(),
                        });
                    }
                }
            }
            M::Eos(_) => self.on_eos(),
            M::Buffering(b) => self.on_buffering(b.percent()),
            M::Error(e) => {
                let source = message
                    .src()
                    .and_then(|s| s.downcast_ref::<gst::Element>().cloned());
                self.on_error(&e.error(), source);
            }
            _ => {}
        }
    }

    fn prerolled(&mut self) {
        self.awaiting_preroll = false;
        let playbin = &self.pipeline.playbin;
        let dur = playbin.query_duration::<gst::ClockTime>().map(seconds);
        let mut query = gst::query::Seeking::new(gst::Format::Time);
        let seekable = playbin.query(&mut query) && query.result().0;
        eprintln!("korri-video-player: loaded: {}", self.pipeline.report());
        if let (Some(current), false) = (&self.current, self.loaded_sent) {
            self.loaded_sent = true;
            self.emit(Event::Loaded {
                id: current.id.clone(),
                dur,
                seekable,
            });
        }
        if let Some(pos) = self.pending_seek.take() {
            self.seek(pos);
        }
        if self.want_playing && !self.buffering {
            self.set_state(gst::State::Playing);
        }
    }

    fn on_eos(&mut self) {
        if self.ended {
            return;
        }
        let Some(current) = &self.current else { return };
        let id = current.id.clone();
        eprintln!("korri-video-player: ended: {}", self.pipeline.report());
        self.ended = true;
        self.want_playing = false;
        self.set_state(gst::State::Paused);
        self.emit(Event::Ended { id });
    }

    fn on_buffering(&mut self, percent: i32) {
        // The clock runs with the pipeline: pause it while the network
        // buffer refills, then go on when korrid still wants it playing.
        let percent = percent.clamp(0, 100) as u8;
        if percent < 100 && !self.buffering {
            self.buffering = true;
            if self.want_playing && !self.awaiting_preroll {
                self.set_state(gst::State::Paused);
            }
            self.emit(Event::Buffering { percent });
        } else if percent == 100 && self.buffering {
            self.buffering = false;
            if self.want_playing && !self.awaiting_preroll && !self.ended {
                self.set_state(gst::State::Playing);
            }
            self.emit(Event::Buffering { percent });
        }
    }

    fn uses_hardware_decoder(&self) -> bool {
        let Some(bin) = self.pipeline.playbin.downcast_ref::<gst::Bin>() else {
            return false;
        };
        bin.iterate_recurse()
            .into_iter()
            .flatten()
            .any(|e| element_is_hardware_decoder(&e))
    }

    fn on_error(&mut self, error: &gst::glib::Error, source: Option<gst::Element>) {
        if self.failed {
            return;
        }
        let from_hardware = source.as_ref().is_some_and(element_is_hardware_decoder);
        // A hardware decoder that fails, or a picture path that cannot take
        // its output, before the item started: once more in software.
        if !self.started
            && !self.pipeline.software
            && (from_hardware || self.uses_hardware_decoder())
        {
            eprintln!(
                "korri-video-player: hardware decode failed ({}): {}; trying software",
                source.map(|s| s.name().to_string()).unwrap_or_default(),
                error.message()
            );
            match self.rebuild(true) {
                Ok(()) => {
                    self.pending_seek = self.seek_before_start;
                    return self.start_item();
                }
                Err(e) => eprintln!("korri-video-player: cannot build the software pipeline: {e}"),
            }
        }
        let id = self.current.as_ref().map(|c| c.id.clone());
        self.fail(id, error_kind(error), "cannot play this stream".into());
    }

    fn fail(&mut self, id: Option<String>, kind: &str, message: String) {
        self.failed = true;
        self.want_playing = false;
        self.set_state(gst::State::Null);
        self.emit(Event::Error {
            id,
            kind: kind.into(),
            message,
        });
    }
}
