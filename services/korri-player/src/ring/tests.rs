use super::*;

fn frames(n: usize, value: f32) -> Vec<f32> {
    vec![value; n * CHANNELS]
}

fn drain(ring: &mut Ring, n: usize) -> (Vec<f32>, Vec<Heard>) {
    let mut out = vec![9.0; n * CHANNELS];
    let mut heard = Vec::new();
    ring.fill(&mut out, &mut heard);
    (out, heard)
}

#[test]
fn audio_before_the_first_segment_is_dropped() {
    let mut ring = Ring::default();
    ring.reset("a");
    ring.stream_start();
    assert_eq!(ring.push(0.0, frames(10, 0.5)), Push::Dropped);
    ring.segment();
    assert_eq!(ring.push(0.0, frames(10, 0.5)), Push::Stored);
}

#[test]
fn the_first_sound_is_started_and_the_seam_is_one_switch() {
    let mut ring = Ring::default();
    ring.reset("a");
    ring.stream_start();
    ring.segment();
    ring.push(0.0, frames(4, 0.1));
    ring.hand("b", true);
    ring.stream_start();
    ring.segment();
    ring.push(0.0, frames(4, 0.2));

    let (out, heard) = drain(&mut ring, 6);
    assert_eq!(&out[..8], &[0.1; 8]);
    assert_eq!(&out[8..], &[0.2; 4]);
    assert_eq!(
        heard,
        vec![
            Heard::Started { id: "a".into() },
            Heard::Switched {
                from: "a".into(),
                id: "b".into(),
                gapless: true
            },
        ]
    );
    assert_eq!(ring.playing_id(), Some("b"));
    assert!((ring.position() - 2.0 / f64::from(RATE)).abs() < 1e-9);
}

#[test]
fn ended_is_heard_once_after_the_last_frame() {
    let mut ring = Ring::default();
    ring.reset("a");
    ring.stream_start();
    ring.segment();
    ring.push(0.0, frames(2, 0.3));
    ring.mark_eos();
    let (out, heard) = drain(&mut ring, 4);
    assert_eq!(&out[4..], &[0.0; 4]);
    assert_eq!(
        heard,
        vec![
            Heard::Started { id: "a".into() },
            Heard::Ended { id: "a".into() }
        ]
    );
    let (_, heard) = drain(&mut ring, 4);
    assert!(heard.is_empty());
    assert!(ring.has_ended());
}

#[test]
fn a_flush_drops_buffered_audio_until_the_new_segment() {
    let mut ring = Ring::default();
    ring.reset("a");
    ring.stream_start();
    ring.segment();
    ring.push(0.0, frames(100, 0.4));
    ring.flush(30.0);
    assert_eq!(ring.position(), 30.0);
    assert_eq!(ring.push(1.0, frames(10, 0.4)), Push::Dropped);
    let (out, heard) = drain(&mut ring, 10);
    assert!(out.iter().all(|v| *v == 0.0));
    assert!(heard.is_empty());
    ring.segment();
    assert_eq!(ring.push(30.0, frames(10, 0.6)), Push::Stored);
    let (out, _) = drain(&mut ring, 10);
    assert!(out.iter().all(|v| *v == 0.6));
}

#[test]
fn a_full_ring_refuses_until_drained() {
    let mut ring = Ring::default();
    ring.reset("a");
    ring.stream_start();
    ring.segment();
    assert_eq!(ring.push(0.0, frames(CAPACITY_FRAMES, 0.1)), Push::Stored);
    assert!(matches!(ring.push(0.0, frames(1, 0.1)), Push::Full(_)));
    drain(&mut ring, 10);
    assert_eq!(ring.push(0.0, frames(10, 0.1)), Push::Stored);
}

#[test]
fn a_handed_item_can_be_taken_back_only_before_it_starts() {
    let mut ring = Ring::default();
    ring.reset("a");
    ring.stream_start();
    ring.hand("b", true);
    assert!(ring.take_back());
    assert!(!ring.take_back());
    ring.hand("b", true);
    ring.stream_start();
    assert!(!ring.take_back());
}

#[test]
fn a_restarted_next_reports_its_gap() {
    let mut ring = Ring::default();
    ring.reset("a");
    ring.stream_start();
    ring.segment();
    ring.push(0.0, frames(1, 0.1));
    ring.hand("b", false);
    ring.stream_start();
    ring.segment();
    ring.push(0.0, frames(1, 0.2));
    let (_, heard) = drain(&mut ring, 2);
    assert_eq!(
        heard[1],
        Heard::Switched {
            from: "a".into(),
            id: "b".into(),
            gapless: false
        }
    );
}
