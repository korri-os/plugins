//! A next item is probed before playbin gets it. playbin plays the next
//! item in the same pipeline as the current one, so a next item that fails
//! (a 404, a text file, a host that does not answer) would stop the current
//! one too. The probe opens the item in a pipeline of its own.
use crate::item::Item;
use gstreamer as gst;
use gstreamer_pbutils as pbutils;
use std::time::Duration;

/// The probe gives up after this long; korrid hears it as an error of the
/// next item.
const TIMEOUT: Duration = Duration::from_secs(15);

#[derive(Debug, Clone)]
pub struct Failure {
    pub kind: &'static str,
    pub message: String,
}

/// Opens `url` and checks that it has an audio stream. Blocks.
pub fn probe(item: &Item) -> Result<(), Failure> {
    let timeout = gst::ClockTime::from_nseconds(TIMEOUT.as_nanos() as u64);
    let discoverer = pbutils::Discoverer::new(timeout).map_err(|e| Failure {
        kind: "core",
        message: e.to_string(),
    })?;
    let policy = item.clone();
    discoverer.connect_source_setup(move |_, source| policy.configure(source));
    let info = discoverer.discover_uri(&item.url).map_err(|e| Failure {
        kind: crate::engine::error_kind(&e),
        message: "cannot open next stream".into(),
    })?;
    match info.result() {
        pbutils::DiscovererResult::Ok => {}
        pbutils::DiscovererResult::Timeout => {
            return Err(Failure {
                kind: "timeout",
                message: "no answer in time".into(),
            })
        }
        other => {
            return Err(Failure {
                kind: "stream",
                message: format!("cannot play: {other:?}"),
            })
        }
    }
    if info.audio_streams().is_empty() {
        return Err(Failure {
            kind: "stream",
            message: "no audio stream".into(),
        });
    }
    Ok(())
}
