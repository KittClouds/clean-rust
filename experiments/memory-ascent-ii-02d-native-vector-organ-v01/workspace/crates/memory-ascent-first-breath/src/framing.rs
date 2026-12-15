//! Newline framing shared by the stdio surfaces.
//!
//! One message is one line. A line longer than the bound is read only as far as `limit + 1` bytes,
//! so it can be refused without being held in memory, and the rest of the line is consumed so the
//! next message starts cleanly.

use std::io::{self, BufRead};

/// Reads one line. Returns `Ok(None)` at end of input.
pub fn read_bounded_frame(reader: &mut impl BufRead, limit: usize) -> io::Result<Option<Vec<u8>>> {
    let mut frame = Vec::new();
    let mut seen_any = false;
    loop {
        let available = reader.fill_buf()?;
        if available.is_empty() {
            return Ok(if seen_any { Some(frame) } else { None });
        }
        seen_any = true;
        let newline = available.iter().position(|byte| *byte == b'\n');
        let chunk_len = newline.unwrap_or(available.len());
        let room = (limit + 1).saturating_sub(frame.len());
        frame.extend_from_slice(&available[..chunk_len.min(room)]);
        let consumed = newline.map_or(available.len(), |index| index + 1);
        reader.consume(consumed);
        if newline.is_some() {
            if frame.last() == Some(&b'\r') {
                frame.pop();
            }
            return Ok(Some(frame));
        }
    }
}
