//! The connection to korrid (ADR 0113, build details): korrid binds a Unix
//! socket and starts the player with its path as the first argument; the
//! player connects. One connection, line-delimited JSON
//! (`korri-player-treaty`). When it drops, the player exits; korrid starts it
//! again, paused.
use crate::engine::Msg;
use korri_player_treaty::{decode, encode, Command, DecodeError, Event, MAX_MESSAGE_BYTES};
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::sync::mpsc;
use std::time::{Duration, Instant};

/// korrid may start the player a moment before its socket accepts.
const CONNECT_FOR: Duration = Duration::from_secs(5);

pub fn connect(path: &str) -> Result<UnixStream, String> {
    let deadline = Instant::now() + CONNECT_FOR;
    loop {
        match UnixStream::connect(path) {
            Ok(stream) => return Ok(stream),
            Err(e) if Instant::now() >= deadline => {
                return Err(format!("cannot connect to {path}: {e}"))
            }
            Err(_) => std::thread::sleep(Duration::from_millis(100)),
        }
    }
}

/// Starts the reader (commands into `inbox`) and the writer (events out).
/// Either side ending ends the process.
pub fn start(stream: UnixStream, inbox: mpsc::Sender<Msg>) -> Result<mpsc::Sender<Event>, String> {
    let reader = stream.try_clone().map_err(|e| e.to_string())?;
    let (events, outbox) = mpsc::channel::<Event>();
    let protocol_errors = events.clone();
    std::thread::Builder::new()
        .name("reader".into())
        .spawn(move || {
            if read_commands(reader, &inbox, &protocol_errors) == Ended::Closed {
                eprintln!("korri-video-player: korrid closed the connection");
                std::process::exit(0);
            }
            // On quit the engine stops the pipeline and the process ends.
        })
        .map_err(|e| e.to_string())?;
    std::thread::Builder::new()
        .name("writer".into())
        .spawn(move || {
            let mut stream = stream;
            for event in outbox {
                if let Err(e) = stream.write_all(encode(&event).as_bytes()) {
                    eprintln!("korri-video-player: cannot write to korrid: {e}");
                    std::process::exit(0);
                }
            }
        })
        .map_err(|e| e.to_string())?;
    Ok(events)
}

#[derive(PartialEq)]
enum Ended {
    Quit,
    Closed,
}

fn read_commands(
    stream: UnixStream,
    inbox: &mpsc::Sender<Msg>,
    events: &mpsc::Sender<Event>,
) -> Ended {
    let mut reader = BufReader::new(stream);
    let mut line = Vec::new();
    loop {
        line.clear();
        // One byte past the budget is enough to know a line is too long.
        let limit = (MAX_MESSAGE_BYTES + 2) as u64;
        match std::io::Read::take(&mut reader, limit).read_until(b'\n', &mut line) {
            Ok(0) | Err(_) => return Ended::Closed,
            Ok(_) => {}
        }
        if line.last() != Some(&b'\n') {
            if line.len() as u64 >= limit {
                protocol_error(events, "a command line is too long".into());
                // Skip the rest of that line.
                let mut rest = Vec::new();
                if reader.read_until(b'\n', &mut rest).unwrap_or(0) == 0 {
                    return Ended::Closed;
                }
                continue;
            }
            return Ended::Closed; // the peer closed mid-line
        }
        let text = String::from_utf8_lossy(&line[..line.len() - 1]);
        let text = text.trim_end_matches('\r');
        if text.is_empty() {
            continue;
        }
        let quit = match decode::<Command>(text) {
            Ok(command) => {
                let quit = command == Command::Quit;
                if inbox.send(Msg::Command(command)).is_err() {
                    return Ended::Closed;
                }
                quit
            }
            Err(DecodeError::TooLong) => {
                protocol_error(events, "a command line is too long".into());
                false
            }
            Err(DecodeError::Invalid(_)) => {
                protocol_error(events, "invalid player command".into());
                false
            }
        };
        if quit {
            return Ended::Quit;
        }
    }
}

fn protocol_error(events: &mpsc::Sender<Event>, message: String) {
    let _ = events.send(Event::Error {
        id: None,
        kind: "protocol".into(),
        message,
    });
}
