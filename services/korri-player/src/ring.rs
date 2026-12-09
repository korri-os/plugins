//! The audio between GStreamer and PipeWire: decoded F32 frames, each chunk
//! tagged with the item it belongs to. PipeWire's process callback drains it,
//! so what this module reports as started, switched and ended is what the
//! output actually consumed, not what the decoder produced.
//!
//! Items are counted by stream-start: the n-th stream-start that reaches the
//! appsink belongs to `ids[n-1]`. The engine names an item (`hand`) before
//! GStreamer can start it, so the name is always there when its audio is.
use std::collections::VecDeque;

pub const RATE: u32 = 48_000;
pub const CHANNELS: usize = 2;
/// About 250 ms of audio: short enough that a seek or a jump is heard at once.
pub const CAPACITY_FRAMES: usize = RATE as usize / 4;

struct Chunk {
    seq: u64,
    /// Stream time of the chunk's first frame, in seconds.
    t0: f64,
    data: Vec<f32>,
    /// Floats already consumed.
    pos: usize,
}

struct Named {
    id: String,
    gapless: bool,
}

/// What the output heard while it drained the ring.
#[derive(Clone, Debug, PartialEq)]
pub enum Heard {
    Started {
        id: String,
    },
    Switched {
        from: String,
        id: String,
        gapless: bool,
    },
    Ended {
        id: String,
    },
}

/// What became of a chunk.
#[derive(Debug, PartialEq)]
pub enum Push {
    Stored,
    /// The ring is full: here is the chunk back, to try again when the
    /// output has drained some.
    Full(Vec<f32>),
    /// The audio is stale (before a flush or a reset) and was dropped.
    Dropped,
}

#[derive(Default)]
pub struct Ring {
    chunks: VecDeque<Chunk>,
    frames: usize,
    ids: Vec<Named>,
    in_seq: u64,
    playing_seq: u64,
    position: f64,
    eos: bool,
    ended: bool,
    /// Set by a reset or a flush; cleared by the next segment.
    dropping: bool,
    pub underruns: u64,
}

impl Ring {
    /// A new current item: forget everything, drop stale audio until its
    /// first segment.
    pub fn reset(&mut self, first: &str) {
        *self = Ring {
            ids: vec![Named {
                id: first.to_owned(),
                gapless: true,
            }],
            dropping: true,
            ..Ring::default()
        };
    }

    /// The item GStreamer will start next. `gapless` is false when the engine
    /// had to restart the pipeline for it.
    pub fn hand(&mut self, id: &str, gapless: bool) {
        self.ids.push(Named {
            id: id.to_owned(),
            gapless,
        });
    }

    /// Takes back the last handed item if GStreamer has not started it.
    pub fn take_back(&mut self) -> bool {
        if self.ids.len() as u64 > self.in_seq && self.ids.len() > 1 {
            self.ids.pop();
            return true;
        }
        false
    }

    pub fn stream_start(&mut self) {
        self.in_seq += 1;
        self.eos = false;
        self.ended = false;
    }

    pub fn segment(&mut self) {
        self.dropping = false;
    }

    pub fn mark_eos(&mut self) {
        self.eos = true;
    }

    /// A seek: what is buffered is from the old position.
    pub fn flush(&mut self, position: f64) {
        self.chunks.clear();
        self.frames = 0;
        self.dropping = true;
        self.eos = false;
        self.ended = false;
        self.position = position;
    }

    /// Stores interleaved stereo frames that start at stream time `t0`.
    pub fn push(&mut self, t0: f64, data: Vec<f32>) -> Push {
        if self.dropping || self.in_seq == 0 {
            return Push::Dropped;
        }
        let frames = data.len() / CHANNELS;
        if self.frames > 0 && self.frames + frames > CAPACITY_FRAMES {
            return Push::Full(data);
        }
        self.frames += frames;
        self.chunks.push_back(Chunk {
            seq: self.in_seq,
            t0,
            data,
            pos: 0,
        });
        Push::Stored
    }

    pub fn playing_id(&self) -> Option<&str> {
        self.id_of(self.playing_seq)
    }

    /// The item whose audio the output is consuming, if any has started.
    pub fn position(&self) -> f64 {
        self.position
    }

    pub fn has_ended(&self) -> bool {
        self.ended
    }

    fn id_of(&self, seq: u64) -> Option<&str> {
        let index = usize::try_from(seq.checked_sub(1)?).ok()?;
        self.ids.get(index).map(|n| n.id.as_str())
    }

    /// Fills `out` (interleaved) and reports what that made heard. Silence
    /// fills whatever the ring cannot.
    pub fn fill(&mut self, out: &mut [f32], heard: &mut Vec<Heard>) {
        let mut i = 0;
        while i < out.len() {
            let Some(chunk) = self.chunks.front_mut() else {
                break;
            };
            let n = (chunk.data.len() - chunk.pos).min(out.len() - i);
            out[i..i + n].copy_from_slice(&chunk.data[chunk.pos..chunk.pos + n]);
            chunk.pos += n;
            let (seq, t0, consumed) = (chunk.seq, chunk.t0, chunk.pos);
            if chunk.pos == chunk.data.len() {
                self.chunks.pop_front();
            }
            self.frames -= n / CHANNELS;
            i += n;
            if seq != self.playing_seq {
                self.enter(seq, heard);
            }
            self.position = t0 + (consumed / CHANNELS) as f64 / f64::from(RATE);
        }
        if i < out.len() {
            out[i..].fill(0.0);
            if self.eos && self.chunks.is_empty() {
                if !self.ended {
                    self.ended = true;
                    if let Some(id) = self.playing_id().or(self.id_of(self.in_seq)) {
                        heard.push(Heard::Ended { id: id.to_owned() });
                    }
                }
            } else if !self.dropping && self.playing_seq > 0 {
                self.underruns += 1;
            }
        }
    }

    fn enter(&mut self, seq: u64, heard: &mut Vec<Heard>) {
        let from = self.playing_id().map(str::to_owned);
        self.playing_seq = seq;
        let Some(named) = usize::try_from(seq - 1).ok().and_then(|i| self.ids.get(i)) else {
            return;
        };
        match from {
            None => heard.push(Heard::Started {
                id: named.id.clone(),
            }),
            Some(from) => heard.push(Heard::Switched {
                from,
                id: named.id.clone(),
                gapless: named.gapless,
            }),
        }
    }
}

#[cfg(test)]
mod tests;
