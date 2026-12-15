use abyss_gf05_lab::generation::GenerationStore;
use abyss_gf05_lab::Error;
use std::fs;
use std::path::Path;
use std::thread;
use std::time::{Duration, Instant};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let code = match args.get(1).map(String::as_str) {
        Some("crash") => crash(&args),
        Some("race") => race(&args),
        _ => 2,
    };
    std::process::exit(code);
}

fn crash(args: &[String]) -> i32 {
    if args.len() != 5 {
        return 2;
    }
    let store = match GenerationStore::open(Path::new(&args[2])) {
        Ok(store) => store,
        Err(_) => return 3,
    };
    let parent = (args[3] != "-").then_some(args[3].as_str());
    match store.publish(parent, &args[4], b"gf05r injected process interruption") {
        Ok(_) => 0,
        Err(_) => 22,
    }
}

fn race(args: &[String]) -> i32 {
    if args.len() != 7 {
        return 2;
    }
    let root = Path::new(&args[2]);
    let parent = (args[3] != "-").then_some(args[3].as_str());
    let ready = Path::new(&args[5]);
    let go = Path::new(&args[6]);
    if fs::write(ready, b"ready").is_err() {
        return 3;
    }
    let start = Instant::now();
    while !go.exists() {
        if start.elapsed() > Duration::from_secs(15) {
            return 4;
        }
        thread::sleep(Duration::from_millis(1));
    }
    let store = match GenerationStore::open(root) {
        Ok(store) => store,
        Err(_) => return 5,
    };
    match store.publish(parent, &args[4], args[4].as_bytes()) {
        Ok(_) => 0,
        Err(Error::StaleHead | Error::Refused(_)) => 21,
        Err(_) => 22,
    }
}
