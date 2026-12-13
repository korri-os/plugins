//! An item's HTTP policy belongs to its source element, not the pipeline
//! (ADR 0114, as the audio player applies it).
use gst::prelude::*;
use gstreamer as gst;
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

#[derive(Clone)] // deliberately no Debug: header values are secrets
pub struct Item {
    pub id: String,
    pub url: String,
    pub headers: BTreeMap<String, String>,
}

impl Item {
    pub fn valid(&self) -> bool {
        self.headers.is_empty()
            || ((self.url.starts_with("https://") || self.url.starts_with("http://"))
                && gst::Element::make_from_uri(gst::URIType::Src, &self.url, None)
                    .is_ok_and(|source| self.matches(&source))
                && self.headers.iter().all(|(k, v)| {
                    !k.is_empty()
                        && k.bytes()
                            .all(|c| c.is_ascii_alphanumeric() || b"!#$%&'*+-.^_`|~".contains(&c))
                        && v.bytes().all(|c| c == b'\t' || (c >= 0x20 && c != 0x7f))
                }))
    }

    fn matches(&self, source: &gst::Element) -> bool {
        source.factory().is_some_and(|f| f.name() == "souphttpsrc")
            && source.property::<Option<String>>("location").as_ref() == Some(&self.url)
    }

    // source-setup runs before this source starts. souphttpsrc uses the same
    // extra-headers for retries and Range requests. Never decorate a source
    // created for an embedded URL, or an alternate HTTP implementation.
    fn configure(&self, source: &gst::Element) {
        if self.headers.is_empty() || !self.matches(source) {
            return;
        }
        let mut fields = gst::Structure::new_empty("headers");
        for (name, value) in &self.headers {
            fields.set(name, value.as_str());
        }
        source.set_property("automatic-redirect", false);
        source.set_property("extra-headers", fields);
    }
}

/// The policy of the item that loads, shared by every playbin the player
/// builds (a software-only one replaces the first after a hardware failure).
#[derive(Default, Clone)]
pub struct SourceSetup(Arc<Mutex<Option<Item>>>);

impl SourceSetup {
    pub fn attach(&self, playbin: &gst::Element) {
        let slot = self.0.clone();
        playbin.connect("source-setup", false, move |args| {
            let source = args[1].get::<gst::Element>().ok()?;
            if let Some(item) = slot.lock().unwrap().as_ref() {
                item.configure(&source);
            }
            None
        });
    }

    // Install the policy before setting uri, including clearing it for a
    // headerless load.
    pub fn load(&self, playbin: &gst::Element, item: &Item) {
        *self.0.lock().unwrap() = (!item.headers.is_empty()).then(|| item.clone());
        playbin.set_property("uri", &item.url);
    }
}
