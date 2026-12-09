//! The player's own PipeWire stream, fed from an appsink through the ring.
//!
//! The stream is made once at start, INACTIVE, as F32 48 kHz stereo, and
//! connects natively, so korrid finds its node through the client's
//! `pipewire.sec.pid` and this unit's cgroup (ADR 0112). Play and pause turn
//! the stream on and off; the node never changes and its loop never blocks,
//! so korrid can set the volume while the player is paused, before the
//! first sound.
use crate::ring::{Heard, Push, Ring, CHANNELS, RATE};
use gst::prelude::*;
use gstreamer as gst;
use gstreamer_app as gst_app;
use pipewire as pw;
use pw::{properties::properties, spa};
use std::sync::{mpsc, Arc, Mutex};
use std::time::Duration;

pub struct Output {
    pub ring: Arc<Mutex<Ring>>,
    control: pw::channel::Sender<bool>,
}

impl Output {
    pub fn set_active(&self, on: bool) {
        let _ = self.control.send(on);
    }
}

/// Starts the PipeWire thread and the appsink reader. Returns the bin that
/// playbin takes as its audio sink, and the output. What the stream hears
/// goes to `heard`.
pub fn start(heard: mpsc::Sender<Heard>) -> Result<(gst::Element, Output), String> {
    let ring = Arc::new(Mutex::new(Ring::default()));
    let (control, control_rx) = pw::channel::channel::<bool>();
    let (ready_tx, ready_rx) = mpsc::channel();
    {
        let ring = ring.clone();
        std::thread::Builder::new()
            .name("pipewire".into())
            .spawn(move || {
                if let Err(e) = pw_thread(ring, control_rx, heard, &ready_tx) {
                    let _ = ready_tx.send(Err(e));
                }
            })
            .map_err(|e| e.to_string())?;
    }
    ready_rx
        .recv_timeout(Duration::from_secs(10))
        .map_err(|_| "PipeWire did not answer in 10 s".to_owned())??;

    let description = format!(
        "audioconvert ! audioresample ! \
         audio/x-raw,format=F32LE,layout=interleaved,rate={RATE},channels={CHANNELS} ! \
         appsink name=out sync=false max-buffers=4"
    );
    let bin = gst::parse::bin_from_description(&description, true).map_err(|e| e.to_string())?;
    let sink = bin
        .by_name("out")
        .and_then(|e| e.downcast::<gst_app::AppSink>().ok())
        .ok_or("no appsink in the output bin")?;
    {
        let ring = ring.clone();
        std::thread::Builder::new()
            .name("appsink".into())
            .spawn(move || appsink_thread(&sink, &ring))
            .map_err(|e| e.to_string())?;
    }
    Ok((bin.upcast(), Output { ring, control }))
}

fn appsink_thread(sink: &gst_app::AppSink, ring: &Mutex<Ring>) {
    let trace = std::env::var_os("KORRI_PLAYER_TRACE").is_some();
    let mut segment = gst::FormattedSegment::<gst::ClockTime>::new();
    loop {
        let Some(object) = sink.try_pull_object(gst::ClockTime::from_mseconds(100)) else {
            if sink.is_eos() {
                ring.lock().unwrap().mark_eos();
                std::thread::sleep(Duration::from_millis(20));
            }
            continue;
        };
        if let Some(event) = object.downcast_ref::<gst::Event>() {
            if trace {
                eprintln!("korri-player: appsink event {:?}", event.type_());
            }
            match event.view() {
                gst::EventView::StreamStart(_) => ring.lock().unwrap().stream_start(),
                gst::EventView::Segment(s) => {
                    if let Ok(time) = s.segment().clone().downcast::<gst::ClockTime>() {
                        segment = time;
                    }
                    ring.lock().unwrap().segment();
                }
                _ => {}
            }
            continue;
        }
        let Some(buffer) = object
            .downcast_ref::<gst::Sample>()
            .and_then(|s| s.buffer())
        else {
            continue;
        };
        let t0 = buffer
            .pts()
            .and_then(|pts| segment.to_stream_time(pts))
            .map_or(0.0, |t| t.nseconds() as f64 / 1e9);
        let Ok(map) = buffer.map_readable() else {
            continue;
        };
        let data: Vec<f32> = map
            .as_slice()
            .as_chunks::<4>()
            .0
            .iter()
            .map(|b| f32::from_le_bytes(*b))
            .collect();
        drop(map);
        if trace {
            eprintln!(
                "korri-player: appsink t0={t0:.3} frames={}",
                data.len() / CHANNELS
            );
        }
        store(ring, t0, data);
    }
}

/// Waits for room: PipeWire's pace is the pipeline's pace.
fn store(ring: &Mutex<Ring>, t0: f64, mut data: Vec<f32>) {
    loop {
        let pushed = ring.lock().unwrap().push(t0, data);
        match pushed {
            Push::Stored | Push::Dropped => return,
            Push::Full(back) => data = back,
        }
        std::thread::sleep(Duration::from_millis(5));
    }
}

fn properties() -> pw::properties::PropertiesBox {
    properties! {
        *pw::keys::MEDIA_TYPE => "Audio",
        *pw::keys::MEDIA_ROLE => "Music",
        *pw::keys::MEDIA_CATEGORY => "Playback",
        *pw::keys::APP_NAME => "Korri player",
        *pw::keys::NODE_NAME => "korri-player",
        *pw::keys::NODE_DESCRIPTION => "Korri player",
        // korrid sets the music level; WirePlumber must not restore its own.
        "state.restore-props" => "false",
    }
}

fn format_param() -> Result<Vec<u8>, String> {
    let mut info = spa::param::audio::AudioInfoRaw::new();
    info.set_format(spa::param::audio::AudioFormat::F32LE);
    info.set_rate(RATE);
    info.set_channels(CHANNELS as u32);
    let mut position = [0; spa::param::audio::MAX_CHANNELS];
    position[0] = spa::sys::SPA_AUDIO_CHANNEL_FL;
    position[1] = spa::sys::SPA_AUDIO_CHANNEL_FR;
    info.set_position(position);
    let object = spa::pod::Value::Object(spa::pod::Object {
        type_: spa::sys::SPA_TYPE_OBJECT_Format,
        id: spa::sys::SPA_PARAM_EnumFormat,
        properties: info.into(),
    });
    spa::pod::serialize::PodSerializer::serialize(std::io::Cursor::new(Vec::new()), &object)
        .map(|(cursor, _)| cursor.into_inner())
        .map_err(|e| format!("format pod: {e:?}"))
}

fn pw_thread(
    ring: Arc<Mutex<Ring>>,
    control: pw::channel::Receiver<bool>,
    heard: mpsc::Sender<Heard>,
    ready: &mpsc::Sender<Result<(), String>>,
) -> Result<(), String> {
    pw::init();
    let mainloop = pw::main_loop::MainLoopRc::new(None).map_err(|e| e.to_string())?;
    let context = pw::context::ContextRc::new(&mainloop, None).map_err(|e| e.to_string())?;
    let core = context
        .connect_rc(None)
        .map_err(|e| format!("PipeWire: {e}"))?;
    let stream = pw::stream::StreamRc::new(core.clone(), "korri-player", properties())
        .map_err(|e| e.to_string())?;
    let mut scratch: Vec<f32> = Vec::new();
    let mut events: Vec<Heard> = Vec::new();
    let _listener = stream
        .add_local_listener_with_user_data(())
        .state_changed(|_, _, _, new| {
            // A lost PipeWire connection: exit, and korrid starts the player
            // again, paused.
            if let pw::stream::StreamState::Error(e) = new {
                eprintln!("korri-player: PipeWire stream error: {e}");
                std::process::exit(1);
            }
        })
        .process(move |stream, _| {
            let Some(mut buffer) = stream.dequeue_buffer() else {
                return;
            };
            let requested = buffer.requested() as usize;
            let stride = 4 * CHANNELS;
            let data = &mut buffer.datas_mut()[0];
            let mut frames = 0;
            if let Some(slice) = data.data() {
                let room = slice.len() / stride;
                frames = if requested > 0 {
                    requested.min(room)
                } else {
                    room
                };
                scratch.resize(frames * CHANNELS, 0.0);
                ring.lock().unwrap().fill(&mut scratch, &mut events);
                for (k, v) in scratch.iter().enumerate() {
                    slice[k * 4..k * 4 + 4].copy_from_slice(&v.to_le_bytes());
                }
            }
            let chunk = data.chunk_mut();
            *chunk.offset_mut() = 0;
            *chunk.stride_mut() = stride as _;
            *chunk.size_mut() = (stride * frames) as _;
            for event in events.drain(..) {
                let _ = heard.send(event);
            }
        })
        .register()
        .map_err(|e| e.to_string())?;

    let values = format_param()?;
    let mut params = [spa::pod::Pod::from_bytes(&values).ok_or("format pod")?];
    stream
        .connect(
            spa::utils::Direction::Output,
            None,
            pw::stream::StreamFlags::AUTOCONNECT
                | pw::stream::StreamFlags::MAP_BUFFERS
                | pw::stream::StreamFlags::RT_PROCESS
                | pw::stream::StreamFlags::INACTIVE,
            &mut params,
        )
        .map_err(|e| e.to_string())?;
    let toggled = stream.clone();
    let _control = control.attach(mainloop.loop_(), move |on| {
        let _ = toggled.set_active(on);
    });
    let _ = ready.send(Ok(()));
    mainloop.run();
    Err("the PipeWire loop stopped".into())
}
