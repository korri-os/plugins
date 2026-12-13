//! One clocked playbin: glimagesink draws into the player's window with
//! GLES on EGL/X11, and pipewiresink plays the sound through the player's
//! own PipeWire stream and gives the pipeline its clock.
//!
//! Hardware decoders (the stateful `v4l2h264dec` and `v4l2h265dec` on the
//! Thor's Iris) win by rank. When one fails before the item started, the
//! engine builds a software-only playbin: hardware decoders lose their rank
//! for it, and libav decodes.
use crate::engine::Msg;
use crate::item::SourceSetup;
use gst::prelude::*;
use gst_video::prelude::*;
use gstreamer as gst;
use gstreamer_video as gst_video;
use std::collections::HashMap;
use std::sync::{mpsc, OnceLock};

/// The node's properties. The unit also sets `state.restore-props=false`
/// through `PIPEWIRE_PROPS`; korrid sets the level (ADR 0112).
const STREAM: &str = "props, media.role=Movie, media.category=Playback, \
                      node.name=korri-video-player, state.restore-props=false";

pub struct Pipeline {
    pub playbin: gst::Element,
    video_sink: gst::Element,
    pub software: bool,
    /// Bus messages carry it, so a replaced pipeline's are dropped.
    pub generation: u64,
    bus: gst::Bus,
}

impl Drop for Pipeline {
    fn drop(&mut self) {
        let _ = self.playbin.set_state(gst::State::Null);
        // Ends the bus thread.
        self.bus.set_flushing(true);
    }
}

fn is_hardware_decoder(factory: &gst::ElementFactory) -> bool {
    let klass = factory.klass();
    klass.contains("Decoder") && klass.contains("Hardware")
}

/// Hardware decoders keep their own rank, or lose it for a software-only
/// pipeline. playbin reads ranks when it first lists its factories, so this
/// runs before a playbin is built.
fn hardware_decoders(enabled: bool) {
    static RANKS: OnceLock<HashMap<String, gst::Rank>> = OnceLock::new();
    let registry = gst::Registry::get();
    let factories = || {
        registry
            .features(gst::ElementFactory::static_type())
            .into_iter()
            .filter_map(|f| f.downcast::<gst::ElementFactory>().ok())
            .filter(is_hardware_decoder)
    };
    let ranks = RANKS.get_or_init(|| {
        factories()
            .map(|f| (f.name().to_string(), f.rank()))
            .collect()
    });
    for factory in factories() {
        let rank = match ranks.get(factory.name().as_str()) {
            Some(rank) if enabled => *rank,
            _ => gst::Rank::NONE,
        };
        factory.set_rank(rank);
    }
}

pub fn element_is_hardware_decoder(element: &gst::Element) -> bool {
    element.factory().is_some_and(|f| is_hardware_decoder(&f))
}

impl Pipeline {
    pub fn build(
        window: u64,
        software: bool,
        generation: u64,
        setup: &SourceSetup,
        inbox: mpsc::Sender<Msg>,
    ) -> Result<Self, String> {
        hardware_decoders(!software);
        let make = |name: &str| {
            gst::ElementFactory::make(name)
                .build()
                .map_err(|e| format!("{name}: {e}"))
        };
        let playbin = make("playbin")?;
        // No soft-volume: korrid sets the level on the stream. No text:
        // subtitle choice is not in this build.
        playbin.set_property_from_str("flags", "video+audio+buffering");
        let video_sink = make("glimagesink")?;
        video_sink.set_property("force-aspect-ratio", true);
        let overlay = video_sink
            .dynamic_cast_ref::<gst_video::VideoOverlay>()
            .ok_or("glimagesink is not a VideoOverlay")?;
        // SAFETY: the window id comes from window::open and lives as long as
        // the process.
        unsafe { overlay.set_window_handle(window as usize) };
        let audio_sink = make("pipewiresink")?;
        audio_sink.set_property("client-name", "korri-video-player");
        let props: gst::Structure = STREAM
            .parse()
            .map_err(|e| format!("stream properties: {e}"))?;
        audio_sink.set_property("stream-properties", props);
        playbin.set_property("video-sink", &video_sink);
        playbin.set_property("audio-sink", &audio_sink);
        setup.attach(&playbin);
        let bin = playbin
            .downcast_ref::<gst::Bin>()
            .ok_or("playbin is not a bin")?;
        bin.connect_deep_element_added(|_, _, element| {
            if let Some(factory) = element.factory() {
                if factory.klass().contains("Decoder") {
                    eprintln!("korri-video-player: decoder {}", factory.name());
                }
            }
        });
        let bus = playbin.bus().ok_or("playbin has no bus")?;
        {
            let bus = bus.clone();
            std::thread::Builder::new()
                .name("bus".into())
                .spawn(move || {
                    for message in bus.iter_timed(gst::ClockTime::NONE) {
                        if inbox.send(Msg::Bus(generation, message)).is_err() {
                            return;
                        }
                    }
                })
                .map_err(|e| e.to_string())?;
        }
        Ok(Pipeline {
            playbin,
            video_sink,
            software,
            generation,
            bus,
        })
    }

    pub fn resize(&self, width: i32, height: i32) {
        if let Some(overlay) = self
            .video_sink
            .dynamic_cast_ref::<gst_video::VideoOverlay>()
        {
            let _ = overlay.set_render_rectangle(0, 0, width, height);
            overlay.expose();
        }
    }

    /// The video decoder that runs, the picture's size, and the sink's
    /// rendered and dropped frames, for the journal. Names no URL or header.
    pub fn report(&self) -> String {
        let bin = self.playbin.downcast_ref::<gst::Bin>();
        let decoders: Vec<String> = bin
            .map(|b| {
                b.iterate_recurse()
                    .into_iter()
                    .flatten()
                    .filter_map(|e| e.factory())
                    .filter(|f| f.klass().contains("Decoder"))
                    .map(|f| f.name().to_string())
                    .collect()
            })
            .unwrap_or_default();
        let size = self
            .video_sink
            .static_pad("sink")
            .and_then(|p| p.current_caps())
            .and_then(|c| gst_video::VideoInfo::from_caps(&c).ok())
            .map(|i| format!("{}x{}", i.width(), i.height()))
            .unwrap_or_else(|| "none".into());
        let (rendered, dropped) = self.frames().unwrap_or((0, 0));
        format!(
            "decoders={} size={size} rendered={rendered} dropped={dropped} software_only={}",
            decoders.join(","),
            self.software
        )
    }

    fn frames(&self) -> Option<(u64, u64)> {
        let bin = self.video_sink.downcast_ref::<gst::Bin>()?;
        let sink = bin.iterate_recurse().into_iter().flatten().find(|e| {
            e.element_flags().contains(gst::ElementFlags::SINK)
                && e.find_property("stats").is_some()
        })?;
        let stats = sink.property::<gst::Structure>("stats");
        Some((stats.get("rendered").ok()?, stats.get("dropped").ok()?))
    }
}
