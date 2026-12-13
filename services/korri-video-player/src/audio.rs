//! The player's own PipeWire stream, made once at start and kept for the
//! life of the process (ADR 0112): korrid finds its node through the
//! client's `pipewire.sec.pid` and the unit's cgroup, and sets the media
//! level on it, before the first sound and once for every item.
//!
//! The stream is F32 48 kHz stereo and connects natively. It is INACTIVE
//! until the audio sink prepares and again after it unprepares. Its process
//! callback takes what the sink wrote into a small ring, and plays silence
//! when the ring is empty. The sink's writes wait for room, so the stream's
//! pace is the device's pace, and the sink's clock follows it.
use pipewire as pw;
use pw::{properties::properties, spa};
use std::collections::VecDeque;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::{mpsc, Arc, Condvar, Mutex, OnceLock};
use std::time::Duration;

pub const RATE: u32 = 48_000;
pub const CHANNELS: usize = 2;
/// About 21 ms. A pause resets the ring, and drops what it held.
const CAPACITY_FRAMES: usize = 1024;

#[derive(Default)]
struct Ring {
    samples: VecDeque<f32>,
    /// Goes up on every reset, so a waiting write gives up.
    resets: u64,
}

pub struct Output {
    ring: Mutex<Ring>,
    room: Condvar,
    /// The stream's delay to the device, in frames, from its last cycle.
    device_delay: AtomicU32,
    control: Mutex<pw::channel::Sender<bool>>,
}

static OUTPUT: OnceLock<Arc<Output>> = OnceLock::new();

/// The stream, once `start` made it.
pub fn output() -> Option<&'static Arc<Output>> {
    OUTPUT.get()
}

impl Output {
    pub fn set_active(&self, on: bool) {
        let _ = self.control.lock().unwrap().send(on);
    }

    /// Stores interleaved samples, waiting for room. Returns how many it
    /// took: fewer when a reset came while it waited.
    pub fn write(&self, mut samples: &[f32]) -> usize {
        let total = samples.len();
        let mut ring = self.ring.lock().unwrap();
        let resets = ring.resets;
        while !samples.is_empty() {
            if ring.resets != resets {
                return total - samples.len();
            }
            let room = CAPACITY_FRAMES * CHANNELS - ring.samples.len();
            if room == 0 {
                ring = self
                    .room
                    .wait_timeout(ring, Duration::from_millis(50))
                    .unwrap()
                    .0;
                continue;
            }
            let take = room.min(samples.len());
            ring.samples.extend(&samples[..take]);
            samples = &samples[take..];
        }
        total
    }

    /// Frames written and not yet heard.
    pub fn delay(&self) -> u32 {
        let queued = (self.ring.lock().unwrap().samples.len() / CHANNELS) as u32;
        queued + self.device_delay.load(Ordering::Relaxed)
    }

    pub fn reset(&self) {
        let mut ring = self.ring.lock().unwrap();
        ring.samples.clear();
        ring.resets += 1;
        self.room.notify_all();
    }

    /// Fills `out` from the ring, and with silence past its end.
    fn fill(&self, out: &mut [f32]) {
        let mut ring = self.ring.lock().unwrap();
        let n = out.len().min(ring.samples.len());
        for (slot, sample) in out.iter_mut().zip(ring.samples.drain(..n)) {
            *slot = sample;
        }
        out[n..].fill(0.0);
        self.room.notify_all();
    }
}

/// Makes the stream and its thread. Fails when PipeWire does not answer.
pub fn start() -> Result<(), String> {
    let (control, control_rx) = pw::channel::channel::<bool>();
    let output = Arc::new(Output {
        ring: Mutex::new(Ring::default()),
        room: Condvar::new(),
        device_delay: AtomicU32::new(0),
        control: Mutex::new(control),
    });
    let (ready_tx, ready_rx) = mpsc::channel();
    {
        let output = output.clone();
        std::thread::Builder::new()
            .name("pipewire".into())
            .spawn(move || {
                if let Err(e) = pw_thread(output, control_rx, &ready_tx) {
                    let _ = ready_tx.send(Err(e));
                }
            })
            .map_err(|e| e.to_string())?;
    }
    ready_rx
        .recv_timeout(Duration::from_secs(10))
        .map_err(|_| "PipeWire did not answer in 10 s".to_owned())??;
    OUTPUT
        .set(output)
        .map_err(|_| "the PipeWire stream started twice".to_owned())
}

fn properties() -> pw::properties::PropertiesBox {
    properties! {
        *pw::keys::MEDIA_TYPE => "Audio",
        *pw::keys::MEDIA_ROLE => "Movie",
        *pw::keys::MEDIA_CATEGORY => "Playback",
        *pw::keys::APP_NAME => "Korri video player",
        *pw::keys::NODE_NAME => "korri-video-player",
        *pw::keys::NODE_DESCRIPTION => "Korri video player",
        // korrid sets the media level; WirePlumber must not restore its own.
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

/// The stream's delay to the device, in frames at `RATE`.
fn device_delay(stream: &pw::stream::Stream) -> u32 {
    let Ok(time) = stream.time() else { return 0 };
    let rate = time.rate();
    if rate.denom == 0 || time.as_raw().delay <= 0 {
        return 0;
    }
    let frames =
        time.as_raw().delay as u64 * u64::from(rate.num) * u64::from(RATE) / u64::from(rate.denom);
    frames.min(u64::from(RATE)) as u32
}

fn pw_thread(
    output: Arc<Output>,
    control: pw::channel::Receiver<bool>,
    ready: &mpsc::Sender<Result<(), String>>,
) -> Result<(), String> {
    pw::init();
    let mainloop = pw::main_loop::MainLoopRc::new(None).map_err(|e| e.to_string())?;
    let context = pw::context::ContextRc::new(&mainloop, None).map_err(|e| e.to_string())?;
    let core = context
        .connect_rc(None)
        .map_err(|e| format!("PipeWire: {e}"))?;
    let stream = pw::stream::StreamRc::new(core.clone(), "korri-video-player", properties())
        .map_err(|e| e.to_string())?;
    let mut scratch: Vec<f32> = Vec::new();
    let _listener = stream
        .add_local_listener_with_user_data(())
        .state_changed(|_, _, _, new| {
            // A lost PipeWire connection: exit, and korrid starts the player
            // again, paused.
            if let pw::stream::StreamState::Error(e) = new {
                eprintln!("korri-video-player: PipeWire stream error: {e}");
                std::process::exit(1);
            }
        })
        .process(move |stream, _| {
            output
                .device_delay
                .store(device_delay(stream), Ordering::Relaxed);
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
                output.fill(&mut scratch);
                for (k, v) in scratch.iter().enumerate() {
                    slice[k * 4..k * 4 + 4].copy_from_slice(&v.to_le_bytes());
                }
            }
            let chunk = data.chunk_mut();
            *chunk.offset_mut() = 0;
            *chunk.stride_mut() = stride as _;
            *chunk.size_mut() = (stride * frames) as _;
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
