//! The player's one ordinary X11 window (ADR 0123, point 3). It lives as long
//! as the process, across items, so korrid finds it once by the unit's PIDs
//! and makes it full screen. The player never asks for full screen itself.
//! glimagesink draws into it through `VideoOverlay`; between items it shows
//! its black background.
use crate::engine::Msg;
use std::sync::mpsc;
use x11rb::connection::Connection;
use x11rb::protocol::xproto::{
    AtomEnum, ConnectionExt, CreateGCAux, CreateWindowAux, EventMask, PropMode, WindowClass,
};
use x11rb::protocol::Event;
use x11rb::rust_connection::RustConnection;
use x11rb::wrapper::ConnectionExt as _;

const TITLE: &[u8] = b"Korri video";
/// WM_CLASS: instance, then class, each ending in NUL.
const CLASS: &[u8] = b"korri-video-player\0Korri-video-player\0";

/// Opens the window on `DISPLAY` and maps it. Returns its id for
/// `VideoOverlay`. A thread reports its size to `inbox` as `Msg::Resized`.
pub fn open(inbox: mpsc::Sender<Msg>) -> Result<u64, String> {
    let (conn, screen) = RustConnection::connect(None).map_err(|e| format!("X11: {e}"))?;
    let window = create(&conn, screen).map_err(|e| format!("X11 window: {e}"))?;
    std::thread::Builder::new()
        .name("x11".into())
        .spawn(move || watch(&conn, window, &inbox))
        .map_err(|e| e.to_string())?;
    Ok(u64::from(window))
}

fn create(conn: &RustConnection, screen: usize) -> Result<u32, Box<dyn std::error::Error>> {
    let root = &conn.setup().roots[screen];
    let window = conn.generate_id()?;
    conn.create_window(
        x11rb::COPY_DEPTH_FROM_PARENT,
        window,
        root.root,
        0,
        0,
        1280,
        720,
        0,
        WindowClass::INPUT_OUTPUT,
        x11rb::COPY_FROM_PARENT,
        &CreateWindowAux::new()
            .background_pixel(root.black_pixel)
            .event_mask(EventMask::STRUCTURE_NOTIFY | EventMask::EXPOSURE),
    )?;
    let atom = |name: &[u8]| -> Result<u32, Box<dyn std::error::Error>> {
        Ok(conn.intern_atom(false, name)?.reply()?.atom)
    };
    conn.change_property8(
        PropMode::REPLACE,
        window,
        AtomEnum::WM_NAME,
        AtomEnum::STRING,
        TITLE,
    )?;
    let utf8 = atom(b"UTF8_STRING")?;
    conn.change_property8(
        PropMode::REPLACE,
        window,
        atom(b"_NET_WM_NAME")?,
        utf8,
        TITLE,
    )?;
    conn.change_property8(
        PropMode::REPLACE,
        window,
        AtomEnum::WM_CLASS,
        AtomEnum::STRING,
        CLASS,
    )?;
    conn.change_property32(
        PropMode::REPLACE,
        window,
        atom(b"_NET_WM_PID")?,
        AtomEnum::CARDINAL,
        &[std::process::id()],
    )?;
    // The window manager's close goes to the player, which ignores it:
    // korrid ends the player, not the window.
    let delete = atom(b"WM_DELETE_WINDOW")?;
    conn.change_property32(
        PropMode::REPLACE,
        window,
        atom(b"WM_PROTOCOLS")?,
        AtomEnum::ATOM,
        &[delete],
    )?;
    blank_cursor(conn, window)?;
    conn.map_window(window)?;
    conn.flush()?;
    Ok(window)
}

/// A movie shows no pointer.
fn blank_cursor(conn: &RustConnection, window: u32) -> Result<(), Box<dyn std::error::Error>> {
    let pixmap = conn.generate_id()?;
    conn.create_pixmap(1, pixmap, window, 1, 1)?;
    let gc = conn.generate_id()?;
    conn.create_gc(gc, pixmap, &CreateGCAux::new().foreground(0))?;
    conn.poly_fill_rectangle(
        pixmap,
        gc,
        &[x11rb::protocol::xproto::Rectangle {
            x: 0,
            y: 0,
            width: 1,
            height: 1,
        }],
    )?;
    let cursor = conn.generate_id()?;
    conn.create_cursor(cursor, pixmap, pixmap, 0, 0, 0, 0, 0, 0, 0, 0)?;
    conn.change_window_attributes(
        window,
        &x11rb::protocol::xproto::ChangeWindowAttributesAux::new().cursor(cursor),
    )?;
    conn.free_cursor(cursor)?;
    conn.free_gc(gc)?;
    conn.free_pixmap(pixmap)?;
    Ok(())
}

fn watch(conn: &RustConnection, window: u32, inbox: &mpsc::Sender<Msg>) {
    let mut size = (0u16, 0u16);
    loop {
        let event = match conn.wait_for_event() {
            Ok(event) => event,
            Err(e) => {
                // The display went away: nothing can be shown any more.
                eprintln!("korri-video-player: X11 connection lost: {e}");
                std::process::exit(1);
            }
        };
        let resized = match event {
            Event::ConfigureNotify(c) if c.window == window => {
                let new = (c.width, c.height);
                let changed = new != size;
                size = new;
                changed
            }
            Event::Expose(e) if e.window == window && e.count == 0 => true,
            Event::ClientMessage(_) => {
                eprintln!("korri-video-player: the window manager asked to close; ignored");
                false
            }
            _ => false,
        };
        if resized && size != (0, 0) {
            let msg = Msg::Resized(i32::from(size.0), i32::from(size.1));
            if inbox.send(msg).is_err() {
                return;
            }
        }
    }
}
