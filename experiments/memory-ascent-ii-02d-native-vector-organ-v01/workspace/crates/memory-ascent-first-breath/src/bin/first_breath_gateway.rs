//! Bounded JSON gateway for the native numerical organ, over standard input and output.
//!
//! One request per line, one response per line. A line longer than the frame bound is refused as
//! FRAME_TOO_LARGE without being parsed, and its remainder is discarded so the next request starts
//! cleanly. No network listener is opened. The store must already exist; the gateway never creates one.
//!
//! Usage: first-breath-gateway --store <memory-ascent.sqlite>

use std::io::{self, BufReader, Write};
use std::path::PathBuf;
use std::process::ExitCode;

use memory_ascent_first_breath::framing::read_bounded_frame;
use memory_ascent_vector::wire::{handle_frame, MAX_FRAME_BYTES};
use memory_ascent_vector::NativeVectorOrgan;

fn usage() -> ExitCode {
    eprintln!("usage: first-breath-gateway --store <memory-ascent.sqlite>");
    ExitCode::from(2)
}

fn main() -> ExitCode {
    let mut args = std::env::args().skip(1);
    let mut store: Option<PathBuf> = None;
    while let Some(argument) = args.next() {
        match argument.as_str() {
            "--store" => store = args.next().map(PathBuf::from),
            other => {
                eprintln!("unknown argument: {other}");
                return usage();
            }
        }
    }
    let Some(store) = store else {
        return usage();
    };
    if !store.exists() {
        eprintln!("store does not exist: {}", store.display());
        return ExitCode::from(1);
    }
    let mut organ = match NativeVectorOrgan::open(&store) {
        Ok(organ) => organ,
        Err(error) => {
            eprintln!("store could not be opened: {error}");
            return ExitCode::from(1);
        }
    };

    let stdin = io::stdin();
    let mut reader = BufReader::new(stdin.lock());
    let stdout = io::stdout();
    let mut out = stdout.lock();
    loop {
        let frame = match read_bounded_frame(&mut reader, MAX_FRAME_BYTES) {
            Ok(Some(frame)) => frame,
            Ok(None) => break,
            Err(error) => {
                eprintln!("standard input failed: {error}");
                return ExitCode::from(1);
            }
        };
        let response = handle_frame(&mut organ, &frame);
        if out
            .write_all(&response)
            .and_then(|()| out.write_all(b"\n"))
            .and_then(|()| out.flush())
            .is_err()
        {
            return ExitCode::from(1);
        }
    }
    ExitCode::SUCCESS
}
