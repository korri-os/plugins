//! `@korri` video player (ADR 0123): plays a movie or an episode in one
//! ordinary X11 window, with its sound through its own PipeWire stream, and
//! tells korrid what plays.
//!
//! Usage: korri-video-player <socket>
//!
//! korrid binds `<socket>`; the player connects to it and speaks
//! `korri-player-treaty`. It opens its window at start and keeps it until it
//! exits; korrid finds it by the unit's PIDs and makes it full screen. Its
//! PipeWire stream is made at start too, inactive, so korrid can set the
//! media level before the first sound.
mod audio;
mod audiosink;
mod engine;
mod item;
mod link;
mod pipeline;
mod window;

use gstreamer as gst;
use std::process::ExitCode;
use std::sync::mpsc;
use std::time::Duration;

fn main() -> ExitCode {
    let mut args = std::env::args().skip(1);
    let (Some(socket), None) = (args.next(), args.next()) else {
        eprintln!("usage: korri-video-player <socket>");
        return ExitCode::from(2);
    };
    match run(&socket) {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("korri-video-player: {e}");
            ExitCode::FAILURE
        }
    }
}

fn run(socket: &str) -> Result<(), String> {
    // souphttpsrc logs extra-headers at DEBUG, and pipeline graphs include
    // element properties. Neither diagnostic is safe in a credential holder.
    std::env::remove_var("GST_DEBUG_DUMP_DOT_DIR");
    std::env::remove_var("GST_DEBUG");
    // GLES on EGL, in an X11 window: the device's Xwayland. A bench may
    // override them.
    for (name, value) in [
        ("GST_GL_WINDOW", "x11"),
        ("GST_GL_PLATFORM", "egl"),
        ("GST_GL_API", "gles2"),
    ] {
        if std::env::var_os(name).is_none() {
            std::env::set_var(name, value);
        }
    }
    gst::init().map_err(|e| format!("GStreamer: {e}"))?;
    gst::log::set_active(false);
    let (inbox, messages) = mpsc::channel::<engine::Msg>();
    audio::start()?;
    let window = window::open(inbox.clone())?;
    let stream = link::connect(socket)?;
    let events = link::start(stream, inbox.clone())?;
    let engine = engine::Engine::new(window, events, inbox.clone())?;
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
