//! Bounded MCP stdio server for the native numerical organ.
//!
//! Usage: first-breath-mcp --store <memory-ascent.sqlite>
//!
//! One JSON-RPC message per line on standard input, one response per line on standard output.
//! Lines above the 1 MiB frame bound are refused without being parsed. No network listener is
//! opened. The store must already exist; the server never creates one.

use std::io::{self, BufReader, Write};
use std::path::PathBuf;
use std::process::ExitCode;

use memory_ascent_first_breath::framing::read_bounded_frame;
use memory_ascent_first_breath::mcp::McpServer;
use memory_ascent_vector::wire::MAX_FRAME_BYTES;
use memory_ascent_vector::NativeVectorOrgan;

fn usage() -> ExitCode {
    eprintln!("usage: first-breath-mcp --store <memory-ascent.sqlite>");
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
    let organ = match NativeVectorOrgan::open(&store) {
        Ok(organ) => organ,
        Err(error) => {
            eprintln!("store could not be opened: {error}");
            return ExitCode::from(1);
        }
    };
    let mut server = McpServer::new(organ);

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
        if let Some(response) = server.process_frame(&frame) {
            let written = out
                .write_all(&response)
                .and_then(|()| out.write_all(b"\n"))
                .and_then(|()| out.flush());
            if written.is_err() {
                return ExitCode::from(1);
            }
        }
    }
    ExitCode::SUCCESS
}
