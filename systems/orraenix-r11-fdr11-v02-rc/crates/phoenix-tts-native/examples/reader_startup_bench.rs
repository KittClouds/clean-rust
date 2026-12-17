//! Cold Reader benchmark on the default output device, using the shell controller.
#[path = "../../../apps/phoenix-shell-proof/src/shell/reader/worker.rs"]
#[allow(dead_code)]
mod worker;

use anyhow::Context;
use phoenix_reader_session::VoiceChoice;
use phoenix_workspace::{ContentHash, DocumentLease, DocumentRevision, EntryId};
use std::{
    path::PathBuf,
    sync::Arc,
    thread,
    time::{Duration, Instant},
};
use worker::{Command, Status};

fn main() -> anyhow::Result<()> {
    let mut args = std::env::args_os().skip(1);
    let workspace = PathBuf::from(args.next().context("isolated workspace path")?);
    let fixture = PathBuf::from(args.next().context("Markdown fixture path")?);
    let voice = args.next().context("saved voice name")?;
    let speed: u16 = args
        .next()
        .context("speed in milli")?
        .to_string_lossy()
        .parse()?;
    anyhow::ensure!(args.next().is_none(), "unexpected argument");

    let mut config = worker::Config::read(&workspace)?;
    for directory in ["cache", "sessions"] {
        anyhow::ensure!(
            !config.storage.join(directory).exists(),
            "benchmark requires fresh {directory} storage"
        );
    }
    config.load_voices()?;
    let narrator = config
        .voices
        .iter()
        .find(|entry| entry.profile.name.as_str() == voice.to_string_lossy())
        .context("voice missing from isolated library")?;
    let voice_name = narrator.profile.name.clone();
    let narrator = VoiceChoice::of(&narrator.profile)?;
    let text = std::fs::read_to_string(fixture)?;
    let lease = Arc::new(DocumentLease {
        entry_id: EntryId(1),
        revision: DocumentRevision(1),
        content_hash: ContentHash::of(text.as_bytes()),
        content: Arc::from(text),
    });

    let deadline = Instant::now() + Duration::from_secs(600);
    worker::warm::prewarm(workspace.clone(), Some(narrator));
    let start = Instant::now();
    let reader = worker::start_with_voice(workspace, lease, false, Some(narrator), None);
    reader.send(Command::Speed(speed));
    reader.send(Command::Play);
    let first = wait(&reader, deadline, |status| {
        status.playing && status.elapsed_ms > 0
    })?;
    let first_audio_ms = start.elapsed().as_millis();
    println!(
        "{}",
        serde_json::json!({
            "phase": "first_audio", "voice": voice_name, "speed_milli": speed,
            "first_audio_ms": first_audio_ms, "buffered_seconds": first.buffered_seconds
        })
    );
    let completed = wait(&reader, deadline, |status| {
        status.message.starts_with("Completed")
    })?;
    println!(
        "{}",
        serde_json::json!({
            "phase": "completed", "voice": voice_name, "speed_milli": completed.speed_milli,
            "first_audio_ms": first_audio_ms, "audio_duration_ms": completed.total_ms,
            "rebufferings": completed.rebufferings, "device_gaps": completed.device_starvations,
            "generated_during_playback": completed.generated_during_playback
        })
    );
    worker::warm::release();
    reader.shutdown();
    anyhow::ensure!(
        completed.rebufferings == 0 && completed.device_starvations == 0,
        "Reader playback did not remain continuous"
    );
    anyhow::ensure!(completed.speed_milli == speed, "wrong playback speed");
    Ok(())
}

fn wait(
    reader: &worker::Bridge,
    deadline: Instant,
    predicate: impl Fn(&Status) -> bool,
) -> anyhow::Result<Status> {
    loop {
        let status = reader.status.lock().unwrap().clone();
        anyhow::ensure!(!status.finished, "{}", status.message);
        if predicate(&status) {
            return Ok(status);
        }
        anyhow::ensure!(Instant::now() < deadline, "timeout: {}", status.message);
        thread::sleep(Duration::from_millis(20));
    }
}
