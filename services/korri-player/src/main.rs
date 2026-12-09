//! `@korri` player (ADR 0112): plays what korrid hands it, through its own
//! PipeWire stream, and tells korrid what was heard.
//!
//! Usage: korri-player <socket>
//!
//! korrid binds `<socket>`; the player connects to it and speaks
//! `korri-player-treaty`. It starts paused, with its PipeWire stream already
//! made, so korrid can set the music level before the first sound.
mod engine;
mod item;
mod link;
mod output;
mod probe;
mod ring;

use gstreamer as gst;
use std::process::ExitCode;
use std::sync::mpsc;
use std::time::Duration;

fn main() -> ExitCode {
    let mut args = std::env::args().skip(1);
    let (Some(socket), None) = (args.next(), args.next()) else {
        eprintln!("usage: korri-player <socket>");
        return ExitCode::from(2);
    };
    match run(&socket) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("korri-player: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run(socket: &str) -> Result<(), String> {
    // souphttpsrc logs extra-headers at DEBUG, and pipeline graphs include
    // element properties. Neither diagnostic is safe in a credential holder.
    std::env::remove_var("GST_DEBUG_DUMP_DOT_DIR");
    std::env::remove_var("GST_DEBUG");
    gst::init().map_err(|e| format!("GStreamer: {e}"))?;
    gst::log::set_active(false);
    let (inbox, messages) = mpsc::channel::<engine::Msg>();

    let (heard_tx, heard_rx) = mpsc::channel();
    let (audio_sink, output) = output::start(heard_tx)?;
    forward(heard_rx, inbox.clone(), engine::Msg::Heard)?;

    let stream = link::connect(socket)?;
    let events = link::start(stream, inbox.clone())?;
    let engine = engine::Engine::new(audio_sink, output, events, inbox.clone())?;
    {
        let inbox = inbox.clone();
        std::thread::Builder::new()
            .name("tick".into())
            .spawn(move || loop {
                std::thread::sleep(Duration::from_secs(1));
                if inbox.send(engine::Msg::Tick).is_err() {
                    return;
                }
            })
            .map_err(|e| e.to_string())?;
    }
    drop(inbox);
    engine.run(messages);
    Ok(())
}

fn forward<T: Send + 'static>(
    from: mpsc::Receiver<T>,
    to: mpsc::Sender<engine::Msg>,
    wrap: fn(T) -> engine::Msg,
) -> Result<(), String> {
    std::thread::Builder::new()
        .name("forward".into())
        .spawn(move || {
            for value in from {
                if to.send(wrap(value)).is_err() {
                    return;
                }
            }
        })
        .map(|_| ())
        .map_err(|e| e.to_string())
}
