//! The pipeline's audio sink and clock: a `GstAudioSink` that writes into
//! the player's own PipeWire stream (`audio.rs`).
//!
//! GStreamer's audio base sink derives its clock from what this sink wrote
//! less `delay`, so picture and sound follow the device. `pipewiresink` was
//! not used: its clock jumps ahead by the time the pipeline stayed paused
//! before its first play, then stands still as long (aka, GStreamer 1.28,
//! PipeWire 1.6), and it makes a new node for every item.
use crate::audio::{self, CHANNELS, RATE};
use gst::glib;
use gst::prelude::*;
use gst::subclass::prelude::*;
use gst_audio::subclass::prelude::*;
use gstreamer as gst;
use gstreamer_audio as gst_audio;

mod imp {
    use super::*;
    use std::sync::LazyLock;

    #[derive(Default)]
    pub struct StreamSink;

    #[glib::object_subclass]
    impl ObjectSubclass for StreamSink {
        const NAME: &'static str = "KorriVideoStreamSink";
        type Type = super::StreamSink;
        type ParentType = gst_audio::AudioSink;
    }

    impl ObjectImpl for StreamSink {}
    impl GstObjectImpl for StreamSink {}

    impl ElementImpl for StreamSink {
        fn metadata() -> Option<&'static gst::subclass::ElementMetadata> {
            static META: LazyLock<gst::subclass::ElementMetadata> = LazyLock::new(|| {
                gst::subclass::ElementMetadata::new(
                    "Korri video player stream",
                    "Sink/Audio",
                    "Plays into the player's own PipeWire stream",
                    "Korri",
                )
            });
            Some(&META)
        }

        fn pad_templates() -> &'static [gst::PadTemplate] {
            static TEMPLATES: LazyLock<Vec<gst::PadTemplate>> = LazyLock::new(|| {
                let caps = gst_audio::AudioCapsBuilder::new_interleaved()
                    .format(gst_audio::AUDIO_FORMAT_F32)
                    .rate(RATE as i32)
                    .channels(CHANNELS as i32)
                    .build();
                vec![gst::PadTemplate::new(
                    "sink",
                    gst::PadDirection::Sink,
                    gst::PadPresence::Always,
                    &caps,
                )
                .expect("a valid pad template")]
            });
            TEMPLATES.as_ref()
        }
    }

    impl BaseSinkImpl for StreamSink {}
    impl AudioBaseSinkImpl for StreamSink {}

    fn stream() -> Result<&'static audio::Output, gst::LoggableError> {
        audio::output()
            .map(|o| o.as_ref())
            .ok_or_else(|| gst::loggable_error!(gst::CAT_RUST, "no PipeWire stream"))
    }

    impl AudioSinkImpl for StreamSink {
        fn open(&self) -> Result<(), gst::LoggableError> {
            stream().map(|_| ())
        }

        fn close(&self) -> Result<(), gst::LoggableError> {
            Ok(())
        }

        fn prepare(
            &self,
            _: &mut gst_audio::AudioRingBufferSpec,
        ) -> Result<(), gst::LoggableError> {
            let stream = stream()?;
            stream.reset();
            stream.set_active(true);
            Ok(())
        }

        fn unprepare(&self) -> Result<(), gst::LoggableError> {
            let stream = stream()?;
            stream.set_active(false);
            stream.reset();
            Ok(())
        }

        fn write(&self, data: &[u8]) -> Result<i32, gst::LoggableError> {
            let samples: Vec<f32> = data
                .as_chunks::<4>()
                .0
                .iter()
                .map(|b| f32::from_ne_bytes(*b))
                .collect();
            // A reset while it waits drops the rest, as a flush wants.
            stream()?.write(&samples);
            Ok(data.len() as i32)
        }

        fn delay(&self) -> u32 {
            audio::output().map_or(0, |o| o.delay())
        }

        fn reset(&self) {
            if let Some(stream) = audio::output() {
                stream.reset();
            }
        }
    }
}

glib::wrapper! {
    pub struct StreamSink(ObjectSubclass<imp::StreamSink>)
        @extends gst_audio::AudioSink, gst_audio::AudioBaseSink, gst_audio::gst_base::BaseSink, gst::Element, gst::Object;
}

/// The bin playbin takes as its audio sink: any format, converted to the
/// stream's.
pub fn bin() -> Result<gst::Element, String> {
    let bin = gst::Bin::new();
    let convert = gst::ElementFactory::make("audioconvert")
        .build()
        .map_err(|e| e.to_string())?;
    let resample = gst::ElementFactory::make("audioresample")
        .build()
        .map_err(|e| e.to_string())?;
    let sink: gst::Element = glib::Object::new::<StreamSink>().upcast();
    bin.add_many([&convert, &resample, &sink])
        .map_err(|e| e.to_string())?;
    gst::Element::link_many([&convert, &resample, &sink]).map_err(|e| e.to_string())?;
    let pad = convert
        .static_pad("sink")
        .ok_or("audioconvert has no sink pad")?;
    let ghost = gst::GhostPad::with_target(&pad).map_err(|e| e.to_string())?;
    bin.add_pad(&ghost).map_err(|e| e.to_string())?;
    Ok(bin.upcast())
}
