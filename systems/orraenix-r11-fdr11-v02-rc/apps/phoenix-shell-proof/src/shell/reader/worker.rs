#[path = "engines.rs"]
pub(super) mod engines;
#[path = "entity_cast.rs"]
pub(crate) mod entity_cast;
#[path = "prefetch.rs"]
mod prefetch;
#[path = "presentation.rs"]
pub(super) mod presentation;
use presentation::Phase;
#[path = "startup_buffer.rs"]
mod startup_buffer;
#[path = "timeline.rs"]
mod timeline;
#[path = "voices.rs"]
pub(super) mod voices;
#[path = "warm.rs"]
pub(super) mod warm;
use phoenix_audio::device::WaveOutput;
use phoenix_reader_session::*;
use phoenix_tts_native::Cancellation;
use phoenix_workspace::DocumentLease;
use prefetch::{Generator, Job};
use serde::Deserialize;
use std::{
    path::{Path, PathBuf},
    sync::{
        mpsc::{self, Receiver, SyncSender},
        Arc, Mutex,
    },
    thread,
    time::{Duration, Instant},
};

#[derive(Clone)]
pub enum Command {
    Assign {
        segment: u32,
        character: String,
        voice: VoiceChoice,
    },
    Play,
    Pause,
    Stop,
    Previous,
    Next,
    Bookmark,
    ReturnBookmark,
    Speed(u16),
    /// Scrubber: jump to a listening time (at the current speed) in the note.
    SeekMs(u64),
}
#[derive(Clone, Default, PartialEq)]
pub struct Status {
    pub phase: Phase,
    pub message: String,
    pub voice_name: String,
    pub source_ranges: Arc<[ByteRange]>,
    pub segment: u32,
    pub segments: usize,
    pub chapter: u32,
    pub chapters: usize,
    pub seconds: u64,
    pub playing: bool,
    pub finished: bool,
    pub requested: bool,
    pub buffered_seconds: u64,
    pub target_seconds: u64,
    pub synthesis_rtf: f32,
    pub speed_milli: u16,
    pub rebufferings: u32,
    pub generated_during_playback: u32,
    pub device_starvations: u32,
    /// Listening time at the current speed; estimated for passages not yet
    /// generated.
    pub elapsed_ms: u64,
    pub total_ms: u64,
}
pub struct Bridge {
    pub commands: SyncSender<Command>,
    pub status: Arc<Mutex<Status>>,
    cancel: Cancellation,
    join: Option<thread::JoinHandle<()>>,
}
impl Bridge {
    pub fn shutdown(mut self) {
        self.cancel.cancel();
        if let Some(join) = self.join.take() {
            let _ = join.join();
        }
    }
    pub fn send(&self, command: Command) {
        if matches!(command, Command::Stop) {
            self.cancel.cancel();
        }
        let _ = self.commands.try_send(command);
    }
}
impl Drop for Bridge {
    fn drop(&mut self) {
        self.cancel.cancel();
        let _ = self.commands.try_send(Command::Stop);
    }
}
#[derive(Deserialize)]
pub(super) struct Config {
    #[serde(default)]
    pub worker: PathBuf,
    #[serde(default)]
    pub model: PathBuf,
    #[serde(default)]
    pub dll_directory: PathBuf,
    pub storage: PathBuf,
    #[serde(default)]
    pub voices: Vec<voices::VoiceSpec>,
    #[serde(default)]
    cast: Option<CastProfile>,
    #[serde(default)]
    pub supertonic: Option<engines::CpuConfig>,
    /// Qwen3-TTS Base worker: the lighter GPU engine for cloned voices.
    #[serde(default)]
    pub qwen: Option<engines::QwenConfig>,
}
impl Config {
    pub fn read(workspace: &std::path::Path) -> anyhow::Result<Self> {
        let candidate = workspace.with_extension("reader.json");
        let config_path = if candidate.exists() {
            candidate
        } else if let Some(env_path) = std::env::var_os("PHOENIX_READER_CONFIG").map(PathBuf::from)
        {
            env_path
        } else {
            return Self::fallback_for_workspace(workspace);
        };
        anyhow::ensure!(
            std::fs::metadata(&config_path)?.len() <= 1_048_576,
            "Reader configuration is too large"
        );
        let mut config: Self = serde_json::from_slice(
            &std::fs::read(&config_path)
                .map_err(|e| anyhow::anyhow!("Configure {}: {e}", config_path.display()))?,
        )?;
        if config.storage.is_relative() {
            let root = config_path.parent().ok_or_else(|| anyhow::anyhow!("Reader config has no workspace root"))?;
            config.storage = root.join(&config.storage);
        }
        if let Some(root) = config_path.parent() {
            for voice in &mut config.voices {
                if let Some(asset) = voice.asset.as_mut() {
                    if asset.is_relative() {
                        *asset = root.join(&*asset);
                    }
                }
            }
        }
        Ok(config)
    }

    fn fallback_for_workspace(workspace: &std::path::Path) -> anyhow::Result<Self> {
        let root = workspace
            .parent()
            .ok_or_else(|| anyhow::anyhow!("Reader workspace has no parent directory"))?;
        let storage = root.join("reader-tts-storage-v1");
        let voices_dir = storage.join("voices");
        let _ = std::fs::create_dir_all(&voices_dir);
        // Seed voices from the installed Phoenix voice store on first run so cloned/saved voices are available.
        if std::fs::read_dir(&voices_dir).map_or(true, |mut d| d.next().is_none()) {
            for seed_root in [
                Path::new(r"C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\reader-tts-storage-v1\voices"),
                Path::new(r"C:\phoenix-tts\reader-storage\voices"),
            ] {
                if let Ok(entries) = std::fs::read_dir(seed_root) {
                    for entry in entries.flatten() {
                        let p = entry.path();
                        if p.is_file() {
                            if let Some(name) = p.file_name() {
                                let dst = voices_dir.join(name);
                                if !dst.exists() {
                                    let _ = std::fs::copy(&p, &dst);
                                }
                            }
                        }
                    }
                    break;
                }
            }
        }
        let worker = PathBuf::from(r"C:\phoenix-bin\breeze-native-20260906\build\phoenix-breeze-voices-worker.exe");
        let model = PathBuf::from(r"C:\phoenix-tts\breeze-native-20260906\breeze-tts-2-q8_0.gguf");
        let dll_directory = PathBuf::from(r"C:\phoenix-bin\breeze-native-20260906\build\bin");
        anyhow::ensure!(
            worker.is_file() && model.is_file(),
            "Configure {} (installed TTS worker/model not found)",
            workspace.with_extension("reader.json").display()
        );
        let supertonic_runner = PathBuf::from(r"C:\phoenix-tts\supertonic-rust\example_onnx.exe");
        let supertonic_models = PathBuf::from(r"C:\phoenix-tts\supertonic-3");
        let supertonic = (supertonic_runner.is_file() && supertonic_models.is_dir()).then_some(
            engines::CpuConfig {
                runner: supertonic_runner,
                models: supertonic_models,
            },
        );
        let qwen_worker = PathBuf::from(r"C:\phoenix-bin\qwen-worker-20260927b\phoenix-qwen-worker.exe");
        let qwen_talker = PathBuf::from(r"C:\phoenix-tts\qwen3-tts-0.6b\qwen-talker-0.6b-base-Q8_0.gguf");
        let qwen_codec = PathBuf::from(r"C:\phoenix-tts\qwen3-tts-0.6b\qwen-tokenizer-12hz-Q8_0.gguf");
        let qwen = (qwen_worker.is_file() && qwen_talker.is_file() && qwen_codec.is_file())
            .then_some(engines::QwenConfig {
                worker: qwen_worker,
                talker: qwen_talker,
                codec: qwen_codec,
            });
        Ok(Self {
            worker,
            model,
            dll_directory,
            storage,
            voices: Vec::new(),
            cast: None,
            supertonic,
            qwen,
        })
    }
    pub fn load_voices(&mut self) -> anyhow::Result<()> {
        if self.supertonic.is_some() {
            voices::add_cpu_voices(&mut self.voices);
        }
        voices::load_library(&self.storage, &mut self.voices)
    }
}

#[allow(dead_code)] // Shared by the standalone controller smoke.
pub fn start(workspace: PathBuf, lease: Arc<DocumentLease>, plain: bool) -> Bridge {
    start_with_voice(workspace, lease, plain, None, None)
}
pub(super) fn start_with_voice(
    workspace: PathBuf,
    lease: Arc<DocumentLease>,
    plain: bool,
    voice: Option<VoiceChoice>,
    restart_segment: Option<u32>,
) -> Bridge {
    start_with_linked_dialogue(workspace, lease, plain, voice, restart_segment, Vec::new())
}

pub(super) fn start_with_linked_dialogue(
    workspace: PathBuf,
    lease: Arc<DocumentLease>,
    plain: bool,
    voice: Option<VoiceChoice>,
    restart_segment: Option<u32>,
    linked: Vec<entity_cast::LinkedDialogue>,
) -> Bridge {
    start_source(
        workspace,
        lease,
        plain,
        voice,
        false,
        restart_segment,
        linked,
    )
}

pub(super) fn start_selection_with_voice(
    workspace: PathBuf,
    lease: Arc<DocumentLease>,
    voice: Option<VoiceChoice>,
) -> Bridge {
    start_source(workspace, lease, true, voice, true, None, Vec::new())
}

fn start_source(
    workspace: PathBuf,
    lease: Arc<DocumentLease>,
    plain: bool,
    voice: Option<VoiceChoice>,
    selection: bool,
    restart_segment: Option<u32>,
    linked: Vec<entity_cast::LinkedDialogue>,
) -> Bridge {
    let (tx, rx) = mpsc::sync_channel(16);
    let status = Arc::new(Mutex::new(Status {
        phase: Phase::Preparing,
        message: "Opening saved revision…".into(),
        ..Default::default()
    }));
    let shared = status.clone();
    let cancel = Cancellation::default();
    let token = cancel.clone();
    let join = thread::spawn(move || {
        let result = run(
            workspace,
            lease,
            plain,
            voice,
            selection,
            restart_segment,
            &linked,
            rx,
            &shared,
            &token,
        );
        let mut status = shared.lock().unwrap();
        status.playing = false;
        status.requested = false;
        status.finished = true;
        status.phase = if result.is_err() && !token.is_cancelled() {
            Phase::Failed
        } else {
            Phase::Stopped
        };
        status.message = match result {
            Ok(()) if status.message.starts_with("Cast saved") => status.message.clone(),
            Ok(()) => "Stopped · position saved".into(),
            Err(_) if token.is_cancelled() => "Preparation cancelled. Listen when ready.".into(),
            Err(e) => format!("Reader stopped: {e:#}"),
        };
    });
    Bridge {
        commands: tx,
        status,
        cancel,
        join: Some(join),
    }
}
fn run(
    workspace: PathBuf,
    lease: Arc<DocumentLease>,
    plain: bool,
    selected_voice: Option<VoiceChoice>,
    selection: bool,
    restart_segment: Option<u32>,
    linked: &[entity_cast::LinkedDialogue],
    rx: Receiver<Command>,
    shared: &Mutex<Status>,
    cancel: &Cancellation,
) -> anyhow::Result<()> {
    let mut config = Config::read(&workspace)?;
    let stage = StageClock::new();
    let workspace_root = workspace.parent().ok_or_else(|| anyhow::anyhow!("Reader workspace has no root"))?;
    let workspace_id = phoenix_workspace::WorkspaceIdentity::read(workspace_root)?
        .map_or_else(
            || *blake3::hash(workspace.to_string_lossy().as_bytes()).as_bytes(),
            |identity| identity.recall_namespace,
        );
    let plan = if plain {
        plan_plain_chapter(
            &lease.content,
            DocumentBinding::from_lease(workspace_id, &lease)?,
        )?
    } else {
        plan_markdown(
            workspace_id,
            &lease,
            PlannerConfig {
                max_segment_bytes: 512,
                ..Default::default()
            },
        )?
        .plan
    };
    if plan
        .spec()
        .segments
        .iter()
        .any(|s| s.spoken.end - s.spoken.start > 2048)
    {
        anyhow::bail!("Paragraph too long; split the saved document into shorter paragraphs");
    }
    stage.mark("plan");
    let snapshots = SnapshotStore::open(config.storage.join("snapshots"))?;
    snapshots.retain(&lease)?;
    snapshots.retain_plan(&plan)?;
    shared.lock().unwrap().message = "Verifying local narrator files…".into();
    stage.mark("snapshots");
    phoenix_tts_native::use_digest_memo(config.storage.join("pinned-digests.memo"));
    config.load_voices()?;
    stage.mark("voices");
    if selection {
        config.cast = None;
    }
    if config.cast.is_none() && !selection {
        config.cast =
            VoiceLibrary::open(config.storage.join("voices"))?.load_cast(&lease.content, &plan)?;
    }
    stage.mark("cast");
    let mut explicit = match entity_cast::overlay(&plan, &lease.content, &config, selected_voice, linked) {
        Ok(Some(cast)) => {
            tracing::info!(
                members = cast.members.len(),
                assignments = cast.assignments.len(),
                "Projected linked character voices onto Reader narration plan"
            );
            Some(config.cast.replace(cast))
        }
        Ok(None) => {
            if !linked.is_empty() {
                tracing::info!(
                    linked_lines = linked.len(),
                    "Linked dialogue lines did not match eligible full-quote segments; using saved/book voice"
                );
            }
            None
        }
        Err(error) => {
            tracing::warn!(%error, "Optional entity cast could not be projected; using book voice");
            None
        }
    };
    let prepare = |config: &Config| -> anyhow::Result<_> {
        let bundle = engines::Bundles::for_plan(config, &plan, selected_voice, cancel)?;
        stage.mark("bundles");
        let prepared = voices::prepare(
            &config.voices,
            selected_voice,
            config.cast.as_ref(),
            &lease.content,
            &plan,
            &bundle,
        )?;
        stage.mark("prepare");
        Ok((bundle, prepared))
    };
    let (bundle, prepared) = match prepare(&config) {
        Err(error) if explicit.is_some() && !cancel.is_cancelled() => {
            tracing::warn!(%error, "Optional entity cast unavailable; using saved narration");
            config.cast = explicit.take().flatten();
            prepare(&config)?
        }
        result => result?,
    };
    let voices::PreparedVoices {
        voices,
        slots,
        table,
    } = prepared;
    let mut startup = (bundle.gpu.is_some() && bundle.cpu.is_none() && voices.len() == 1)
        .then(startup_buffer::StartupBuffer::default);
    let identity = table.identity(0)?.clone();
    let voice_binding = table.fingerprint();
    let mut id = blake3::Hasher::new();
    id.update(&plan.id());
    id.update(&voice_binding);
    let session_id = *id.finalize().as_bytes();
    let mut sessions = SessionStore::open(config.storage.join("sessions"))?;
    let (mut session, restored) = if selection {
        (ReaderSession::new(session_id, &plan, voice_binding)?, false)
    } else {
        match sessions.load(session_id, &plan) {
            Ok(s) => (s, true),
            Err(Error::Io(e)) if e.kind() == std::io::ErrorKind::NotFound => {
                (ReaderSession::new(session_id, &plan, voice_binding)?, false)
            }
            Err(e) => return Err(e.into()),
        }
    };
    if let Some(segment) = restart_segment {
        anyhow::ensure!(!selection, "selection cannot inherit book position");
        session.restart_at_segment(&plan, segment)?;
    }
    stage.mark("sessions");
    let cache = AudioCache::open(config.storage.join("cache"), 1024 * 1024 * 1024)?;
    stage.mark("cache");
    let provider = engines::Providers::new(bundle, config.storage.clone())?;
    stage.mark("providers");
    let mut runtime = if restored && restart_segment.is_none() {
        ReaderRuntime::restore(
            WaveOutput::open_default()?,
            plan,
            session_id,
            identity,
            &sessions,
        )?
    } else {
        ReaderRuntime::new(WaveOutput::open_default()?, plan, session, identity)?
    };
    runtime.bind_voices(table)?;
    // Even sentence, paragraph and chapter pauses instead of each clip's tail.
    runtime.shape_joins(true)?;
    if restart_segment.is_some() {
        runtime.checkpoint(&mut sessions, 0, true)?;
    }
    stage.mark("runtime");
    let mut timeline = timeline::Timeline::new(runtime.plan());
    for segment in 0..runtime.plan().spec().segments.len() as u32 {
        if let Some(frames) = cache.clip_frames(runtime.required_key(segment)?) {
            timeline.learn(segment, frames as f32 / 24_000.0);
        }
    }
    stage.mark("timeline");
    let mut generator = Generator::new(provider, cache);
    let mut active = false;
    let mut priming = true;
    let mut started = false;
    let mut rebufferings = 0;
    let mut generated_during_playback = 0;
    let clock = Instant::now();
    let mut generation_epoch = 1u64;
    let mut inflight = None;
    let mut selected = None;
    let mut rtf = 1.0f64;
    let mut paint_segment = None;
    let mut source_ranges: Arc<[ByteRange]> = Arc::from([]);
    let mut last_status = Instant::now() - Duration::from_secs(1);
    loop {
        if cancel.is_cancelled() {
            break;
        }
        while let Ok(command) = rx.try_recv() {
            match command {
                Command::Assign {
                    segment,
                    ref character,
                    voice,
                } => {
                    generator.cancel();
                    if runtime.state() == PlaybackState::Playing {
                        runtime.pause(true)?;
                    }
                    let narrator = selected_voice
                        .or_else(|| config.cast.as_ref().map(|c| c.narrator))
                        .unwrap_or(VoiceChoice::of(&config.voices[0].profile)?);
                    voices::assign_passage(
                        &config.storage,
                        explicit
                            .as_ref()
                            .map_or(config.cast.as_ref(), Option::as_ref),
                        &lease.content,
                        runtime.plan(),
                        segment,
                        character,
                        voice,
                        narrator,
                    )?;
                    shared.lock().unwrap().message =
                        "Cast saved. Press Listen to continue from this passage.".into();
                    cancel.cancel();
                    break;
                }
                Command::Stop => {
                    cancel.cancel();
                    break;
                }
                Command::Play => {
                    active = true;
                    generator.set_active(true);
                    if runtime.state() == PlaybackState::Paused && !priming {
                        runtime.pause(false)?;
                    }
                }
                Command::Pause => {
                    active = false;
                    generator.set_active(false);
                    if runtime.state() == PlaybackState::Playing {
                        runtime.pause(true)?;
                    }
                    if !selection {
                        runtime.checkpoint(
                            &mut sessions,
                            clock.elapsed().as_millis() as u64,
                            true,
                        )?;
                    }
                }
                Command::Bookmark => {
                    runtime.bookmark(1)?;
                    if !selection {
                        runtime.checkpoint(
                            &mut sessions,
                            clock.elapsed().as_millis() as u64,
                            true,
                        )?;
                    }
                }
                Command::ReturnBookmark => {
                    if let Some(p) = runtime.session().bookmarks().get(&1) {
                        selected = Some((p.segment, p.source_frame));
                    }
                }
                Command::Speed(speed_milli) => {
                    if runtime.speed_milli() != speed_milli {
                        generation_epoch = generation_epoch
                            .checked_add(1)
                            .ok_or_else(|| anyhow::anyhow!("generation epoch exhausted"))?;
                        generator.cancel();
                        runtime.set_speed(speed_milli)?;
                        priming = true;
                        if !selection {
                            runtime.checkpoint(
                                &mut sessions,
                                clock.elapsed().as_millis() as u64,
                                true,
                            )?;
                        }
                    }
                }
                Command::SeekMs(ms) => {
                    let speed = runtime.speed_milli() as f32 / 1000.0;
                    let (segment, offset) = timeline.locate(ms as f32 / 1000.0 * speed);
                    selected = Some((segment, (offset * 24_000.0) as u64));
                }
                Command::Previous | Command::Next => {
                    let plan = runtime.plan();
                    let current = plan.segment(runtime.session().position().segment)?.chapter;
                    let chapter = if matches!(command, Command::Next) {
                        (current + 1).min(plan.spec().chapters.len() as u32 - 1)
                    } else {
                        current.saturating_sub(1)
                    };
                    selected = plan
                        .spec()
                        .segments
                        .iter()
                        .position(|s| s.chapter == chapter)
                        .map(|s| (s as u32, 0));
                }
            }
            if matches!(
                command,
                Command::Previous | Command::Next | Command::ReturnBookmark | Command::SeekMs(_)
            ) && selected.is_some()
            {
                if !started {
                    if let Some(buffer) = &mut startup {
                        *buffer = Default::default();
                    }
                }
                generation_epoch = generation_epoch
                    .checked_add(1)
                    .ok_or_else(|| anyhow::anyhow!("generation epoch exhausted"))?;
                generator.cancel();
                priming = true;
                if runtime.state() == PlaybackState::Playing {
                    runtime.pause(true)?;
                }
                if !selection {
                    runtime.checkpoint(&mut sessions, clock.elapsed().as_millis() as u64, true)?;
                }
            }
        }
        if cancel.is_cancelled() {
            break;
        }
        if let Ok(receipt) = generator.rx.try_recv() {
            inflight = None;
            if receipt.epoch == generation_epoch {
                let audio = receipt.result.map_err(anyhow::Error::msg)?;
                timeline.learn(receipt.segment, audio.manifest().frames as f32 / 24_000.0);
                if receipt.generated {
                    if !started {
                        if let Some(startup) = &mut startup {
                            startup.observe(receipt.seconds, audio.manifest().frames);
                        }
                    }
                    if runtime.state() == PlaybackState::Playing {
                        generated_during_playback += 1;
                    }
                    let observed = receipt.seconds / (audio.manifest().frames as f64 / 24000.0);
                    rtf = (rtf * 0.75 + observed * 0.25).clamp(0.1, 5.0);
                }
                if let Some((segment, frame)) = selected.take() {
                    anyhow::ensure!(receipt.segment == segment, "seek receipt segment");
                    // A scrubbed offset may fall past a clip shorter than estimated.
                    let frame = frame.min(audio.manifest().frames.saturating_sub(1));
                    runtime.seek(segment, frame, audio)?;
                    runtime.pause(true)?;
                } else if matches!(runtime.state(), PlaybackState::NeedsAudio(_)) {
                    let frames = audio.manifest().frames;
                    runtime.attach(runtime.epoch(), receipt.segment, audio)?;
                    runtime.pause(true)?;
                    // A reopened, completed note may have an exact checkpoint at EOF.
                    // The first Listen should restart the chapter, just like Replay.
                    if !started
                        && active
                        && !selection
                        && receipt.segment as usize + 1 == runtime.plan().spec().segments.len()
                        && runtime.session().position().source_frame == frames
                    {
                        let chapter = runtime.plan().segment(receipt.segment)?.chapter;
                        selected = runtime.plan().spec().segments.iter()
                            .position(|segment| segment.chapter == chapter)
                            .map(|segment| (segment as u32, 0));
                    }
                } else {
                    runtime.enqueue(runtime.epoch(), receipt.segment, audio)?;
                }
            }
        }
        // Keep the single provider busy ahead of the device. Breeze can deliver
        // bursts slower than real time even when its average is near 1x.
        // A bounded, larger reservoir absorbs those bursts without changing
        // model precision, voice identity, or the PCM delivered to the device.
        let speed = runtime.speed_milli() as f64 / 1000.0;
        let target_seconds = (12.0 + rtf * 24.0).clamp(45.0, 75.0);
        let target = (target_seconds * speed * 24000.0) as u64;
        let start_target = if started {
            target
        } else {
            let seconds = startup
                .as_ref()
                .map_or(24.0, |buffer| buffer.target_seconds(speed));
            (seconds * speed * 24000.0) as u64
        };
        let end = runtime.plan().spec().segments.len() as u32;
        if active
            && priming
            && selected.is_none()
            && runtime.state() == PlaybackState::Paused
            && (runtime.buffered_frames() >= start_target
                || runtime.ahead_count() == PREFETCH_SEGMENTS
                || runtime.next_prefetch_segment() >= end)
        {
            runtime.pause(false)?;
            priming = false;
            started = true;
            stage.mark("first-audio");
        }
        if active && !priming {
            runtime.tick()?;
            if runtime.state() == PlaybackState::Completed {
                active = false;
                generator.set_active(false);
            }
            if matches!(runtime.state(), PlaybackState::NeedsAudio(_)) {
                priming = true;
                if started {
                    rebufferings += 1;
                }
            }
        }
        if inflight.is_none() {
            let needed = selected.map(|(s, _)| s).or_else(|| {
                if !active {
                    return None;
                }
                match runtime.state() {
                    PlaybackState::NeedsAudio(s) => Some(s),
                    PlaybackState::Playing | PlaybackState::Paused
                        if runtime.buffered_frames() < target
                            && runtime.ahead_count() < PREFETCH_SEGMENTS =>
                    {
                        let s = runtime.next_prefetch_segment();
                        (s < end).then_some(s)
                    }
                    _ => None,
                }
            });
            if let Some(segment) = needed {
                let text = runtime
                    .plan()
                    .segment(segment)?
                    .spoken
                    .slice(&runtime.plan().spec().spoken)?
                    .to_owned();
                generator.submit(Job {
                    epoch: generation_epoch,
                    segment,
                    plan: runtime.plan().id(),
                    key: runtime.required_key(segment)?,
                    text,
                    voice: Arc::clone(&voices[usize::from(slots[segment as usize])]),
                    cancel: Cancellation::default(),
                })?;
                inflight = Some(segment);
            }
        }
        if !selection {
            runtime.checkpoint(&mut sessions, clock.elapsed().as_millis() as u64, false)?;
        }
        if last_status.elapsed() >= Duration::from_millis(100) {
            let p = runtime.session().position();
            let segment = runtime.plan().segment(p.segment)?;
            if paint_segment != Some(p.segment) {
                let mut ranges = Vec::new();
                runtime
                    .plan()
                    .project(segment.spoken, |range| ranges.push(range))?;
                source_ranges = ranges.into();
                paint_segment = Some(p.segment);
            }
            let label = if active && priming {
                "Buffering".to_owned()
            } else {
                format!("{:?}", runtime.state())
            };
            *shared.lock().unwrap() = Status {
                phase: if active && priming {
                    Phase::Buffering
                } else {
                    match runtime.state() {
                        PlaybackState::Playing => Phase::Playing,
                        PlaybackState::Paused => Phase::Paused,
                        PlaybackState::Completed => Phase::Completed,
                        PlaybackState::NeedsAudio(_) => Phase::Ready,
                        _ => Phase::Stopped,
                    }
                },
                message: format!(
                    "{label} · saved revision {} · {:.2}×",
                    lease.revision.0, speed
                ),
                voice_name: voices[usize::from(slots[p.segment as usize])].name.clone(),
                source_ranges: Arc::clone(&source_ranges),
                segment: p.segment,
                segments: end as usize,
                chapter: segment.chapter,
                chapters: runtime.plan().spec().chapters.len(),
                seconds: p.source_frame / 24000,
                playing: runtime.state() == PlaybackState::Playing,
                finished: false,
                requested: active && runtime.state() != PlaybackState::Completed,
                buffered_seconds: (runtime.buffered_frames() as f64 / (24000.0 * speed)) as u64,
                target_seconds: target_seconds as u64,
                synthesis_rtf: rtf as f32,
                speed_milli: runtime.speed_milli(),
                rebufferings,
                generated_during_playback,
                device_starvations: runtime.device_starvations(),
                elapsed_ms: ((timeline.start_of(p.segment) + p.source_frame as f32 / 24_000.0)
                    / speed as f32
                    * 1000.0) as u64,
                total_ms: (timeline.total() / speed as f32 * 1000.0) as u64,
            };
            last_status = Instant::now();
        }
        thread::sleep(Duration::from_millis(10));
    }
    runtime.cancel()?;
    if !selection {
        runtime.checkpoint(&mut sessions, clock.elapsed().as_millis() as u64, true)?;
    }
    // Generator drop cancels and joins its owned request before stores close.
    Ok(())
}

/// Logs Reader startup stages to stderr (`PHOENIX_READER_STAGE`) so slow
/// preparation can be attributed from the product log.
struct StageClock {
    start: Instant,
    last: std::cell::Cell<Instant>,
}

impl StageClock {
    fn new() -> Self {
        let now = Instant::now();
        Self {
            start: now,
            last: std::cell::Cell::new(now),
        }
    }

    fn mark(&self, stage: &str) {
        let now = Instant::now();
        eprintln!(
            "PHOENIX_READER_STAGE {stage} ms={} total_ms={}",
            now.duration_since(self.last.get()).as_millis(),
            now.duration_since(self.start).as_millis()
        );
        self.last.set(now);
    }
}


#[cfg(test)]
mod tests {
    use super::Config;
    use std::path::Path;

    #[test]
    fn config_read_falls_back_cleanly_when_reader_json_is_absent() {
        let dir = std::env::temp_dir().join(format!("phoenix-reader-fallback-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let workspace = dir.join("workspace-v1.json");
        let installed_worker =
            Path::new(r"C:\phoenix-bin\breeze-native-20260906\build\phoenix-breeze-voices-worker.exe");
        let installed_model =
            Path::new(r"C:\phoenix-tts\breeze-native-20260906\breeze-tts-2-q8_0.gguf");
        let result = Config::read(&workspace);
        assert!(dir.join("reader-tts-storage-v1").join("voices").is_dir());
        if installed_worker.is_file() && installed_model.is_file() {
            let config = result.expect("fallback config should succeed when installed TTS exists");
            assert_eq!(config.worker, installed_worker);
            assert_eq!(config.model, installed_model);
        } else {
            let err = result.err().expect("missing reader.json should error").to_string();
            assert!(err.contains("reader.json"), "unexpected error: {err}");
        }
        let _ = std::fs::remove_dir_all(&dir);
    }
}
