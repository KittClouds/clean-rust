//! The Images tab: native image generation through `phoenix-image-gen`.
//!
//! Each generation runs `sd-cli` as a per-job worker. The model files are
//! checked against their pinned hashes before first use, the job is refused
//! unless free RAM and VRAM cover the chosen encoder placement, and every image
//! is written next to a receipt recording the prompt, seed, settings and model
//! identity.

use super::drawer::ACCENT;
use super::atlas_control::{BLOCKED, CARD_BG, READY, WAITING};
use super::{PhoenixShell, BORDER, TEXT, TEXT_MUTED};
use gpui::{div, img, prelude::*, px, rgb, Context, Entity, IntoElement, ObjectFit, StyledImage, Window};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::input::{Input, InputState};
use gpui_component::scroll::ScrollableElement;
use gpui_component::{Disableable, Sizable, StyledExt};
use phoenix_image_gen::{
    start, verify_models, EncoderPlacement, HashMode, ImageJob, JobError, JobOutcome, ModelState,
    Progress, Receipt, Runtime, Settings, VerifiedModels, PINS,
};
use std::path::PathBuf;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const DEFAULT_SD_CLI: &str = r"C:\phoenix-tools\sd-cpp\bin\sd-cli.exe";
const DEFAULT_MODELS: &str = r"C:\phoenix-models\qwen-image-2.1";
const POLL_INTERVAL: Duration = Duration::from_millis(250);

/// The finished image and its receipt, shown in the tab.
pub(super) struct ImageResult {
    pub(super) path: PathBuf,
    pub(super) receipt: Receipt,
}

pub(super) struct ImagesState {
    pub(super) prompt: Entity<InputState>,
    pub(super) seed: i64,
    pub(super) encoder: EncoderPlacement,
    /// `None` until the files have been checked this session.
    pub(super) models: Option<VerifiedModels>,
    pub(super) verifying: bool,
    pub(super) job: Option<ImageJob>,
    pub(super) progress: Option<Progress>,
    pub(super) started: Option<Instant>,
    /// Waiting for the finished job's outcome (receipt, output check).
    pub(super) finishing: bool,
    pub(super) result: Option<ImageResult>,
    pub(super) error: Option<String>,
}

impl ImagesState {
    pub(super) fn new(prompt: Entity<InputState>) -> Self {
        Self {
            prompt,
            seed: 42,
            encoder: EncoderPlacement::Cpu,
            models: None,
            verifying: false,
            job: None,
            progress: None,
            started: None,
            finishing: false,
            result: None,
            error: None,
        }
    }

    pub(super) fn running(&self) -> bool {
        self.job.is_some() || self.finishing
    }

    fn apply(&mut self, outcome: Result<JobOutcome, JobError>) {
        self.finishing = false;
        self.progress = None;
        match outcome {
            Ok(JobOutcome::Completed(receipt)) => {
                let path = PathBuf::from(&receipt.output.file);
                self.error = None;
                self.result = Some(ImageResult { path, receipt });
            }
            Ok(JobOutcome::Cancelled) => self.error = Some("Cancelled. The partial image was removed.".into()),
            Ok(JobOutcome::Failed { code, tail }) => {
                let last = tail.last().cloned().unwrap_or_else(|| "no output from the worker".into());
                self.error = Some(format!("Generation failed (exit {code:?}): {last}"));
            }
            Err(error) => self.error = Some(error.to_string()),
        }
    }
}

fn image_runtime() -> Runtime {
    Runtime {
        sd_cli: std::env::var_os("PHOENIX_SD_CLI")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(DEFAULT_SD_CLI)),
        model_dir: std::env::var_os("PHOENIX_IMAGE_MODELS")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(DEFAULT_MODELS)),
    }
}

fn images_dir() -> PathBuf {
    std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("Phoenix")
        .join("images")
}

fn unix_now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_secs())
        .unwrap_or(0)
}

/// Free RAM and VRAM in MiB. Fails closed: if either cannot be read, no job starts.
fn free_memory() -> Result<(u64, u64), String> {
    Ok((free_ram_mib()?, free_vram_mib()?))
}

#[cfg(windows)]
fn free_ram_mib() -> Result<u64, String> {
    use windows::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
    let mut status = MEMORYSTATUSEX {
        dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32,
        ..Default::default()
    };
    // SAFETY: `status` is a correctly sized and initialized MEMORYSTATUSEX.
    unsafe { GlobalMemoryStatusEx(&mut status) }
        .map_err(|error| format!("could not read free RAM: {error}"))?;
    Ok(status.ullAvailPhys / (1024 * 1024))
}

#[cfg(not(windows))]
fn free_ram_mib() -> Result<u64, String> {
    Err("free RAM is only read on Windows".into())
}

fn free_vram_mib() -> Result<u64, String> {
    let mut command = std::process::Command::new("nvidia-smi");
    command.args(["--query-gpu=memory.total,memory.used", "--format=csv,noheader,nounits"]);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x0800_0000);
    }
    let output = command
        .output()
        .map_err(|error| format!("could not run nvidia-smi for free VRAM: {error}"))?;
    let text = String::from_utf8_lossy(&output.stdout);
    let line = text.lines().next().unwrap_or_default();
    let mut numbers = line.split(',').map(|part| part.trim().parse::<u64>());
    match (numbers.next(), numbers.next()) {
        (Some(Ok(total)), Some(Ok(used))) => Ok(total.saturating_sub(used)),
        _ => Err(format!("could not read free VRAM from nvidia-smi: {line:?}")),
    }
}

impl PhoenixShell {
    /// Checks the three model files. `Check files` reads sizes only; `Verify
    /// hashes` reads every byte against the pinned SHA-256 (several minutes).
    pub(super) fn verify_image_models(&mut self, mode: HashMode, window: &mut Window, cx: &mut Context<Self>) {
        if self.images.verifying {
            return;
        }
        self.images.verifying = true;
        self.images.error = None;
        cx.notify();
        let dir = image_runtime().model_dir;
        cx.spawn_in(window, async move |shell, async_cx| {
            let checked = async_cx
                .background_executor()
                .spawn(async move { verify_models(&dir, &PINS, mode) })
                .await;
            shell
                .update(async_cx, |this, cx| {
                    this.images.verifying = false;
                    match checked {
                        Ok(verified) => {
                            this.images.models = Some(verified);
                            this.images.error = None;
                        }
                        Err(error) => {
                            this.images.models = None;
                            this.images.error = Some(error.to_string());
                        }
                    }
                    cx.notify();
                })
                .ok();
        })
        .detach();
    }

    pub(super) fn start_image_generation(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.images.running() {
            return;
        }
        let Some(models) = self.images.models.clone() else {
            self.images.error = Some("Check the model files first.".into());
            cx.notify();
            return;
        };
        let settings = Settings {
            prompt: self.images.prompt.read(cx).value().to_string(),
            seed: self.images.seed,
            encoder: self.images.encoder,
            ..Settings::default()
        };
        let (free_ram, free_vram) = match free_memory() {
            Ok(memory) => memory,
            Err(error) => {
                self.images.error = Some(error);
                cx.notify();
                return;
            }
        };
        let out = images_dir().join(format!("phoenix-{}-seed{}.png", unix_now(), settings.seed));
        match start(&image_runtime(), &models, &settings, &out, free_ram, free_vram) {
            Ok(job) => {
                self.images.job = Some(job);
                self.images.progress = None;
                self.images.started = Some(Instant::now());
                self.images.error = None;
                cx.notify();
                self.poll_image_job(window, cx);
            }
            Err(error) => {
                self.images.error = Some(error.to_string());
                cx.notify();
            }
        }
    }

    /// Reads progress until the worker exits, then waits for its outcome
    /// (receipt and output check) off the UI thread.
    fn poll_image_job(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        cx.spawn_in(window, async move |shell, async_cx| loop {
            async_cx.background_executor().timer(POLL_INTERVAL).await;
            let step = shell
                .update(async_cx, |this, cx| {
                    let Some(job) = this.images.job.as_mut() else {
                        return Some(None);
                    };
                    if let Some(reading) = job.progress().last().copied() {
                        this.images.progress = Some(reading);
                    }
                    cx.notify();
                    if job.finished() {
                        this.images.finishing = true;
                        Some(this.images.job.take())
                    } else {
                        None
                    }
                })
                .ok()
                .flatten();
            match step {
                None => continue,
                Some(None) => break,
                Some(Some(job)) => {
                    let outcome = async_cx
                        .background_executor()
                        .spawn(async move { job.wait() })
                        .await;
                    shell
                        .update(async_cx, |this, cx| {
                            this.images.apply(outcome);
                            cx.notify();
                        })
                        .ok();
                    break;
                }
            }
        })
        .detach();
    }

    pub(super) fn cancel_image_generation(&mut self, cx: &mut Context<Self>) {
        if let Some(job) = self.images.job.as_mut() {
            if let Err(error) = job.cancel() {
                self.images.error = Some(format!("could not stop the worker: {error}"));
            }
            cx.notify();
        }
    }

    pub(super) fn new_image_seed(&mut self, cx: &mut Context<Self>) {
        self.images.seed = (unix_now() % 1_000_000) as i64;
        cx.notify();
    }

    pub(super) fn render_images_tab(&self, cx: &mut Context<Self>) -> gpui::AnyElement {
        let images = &self.images;
        let running = images.running();
        let model_text = match &images.models {
            None => ("NOT CHECKED", WAITING, "Check the model files before the first image."),
            Some(verified) if verified.state == ModelState::Pinned => {
                ("PINNED", READY, "Sizes and SHA-256 match the published files.")
            }
            Some(_) => ("SIZES OK", ACCENT, "Sizes match. Verify hashes to confirm the exact files."),
        };
        let encoder_label = match images.encoder {
            EncoderPlacement::Cpu => "Text encoder: CPU (recommended)",
            EncoderPlacement::Gpu => "Text encoder: GPU (faster, needs ~10 GB VRAM)",
        };

        let mut panel = div()
            .size_full()
            .min_w_0()
            .min_h_0()
            .overflow_y_scrollbar()
            .p_5()
            .flex()
            .flex_col()
            .gap_4()
            .child(
                div()
                    .child(super::atlas_control::kicker("IMAGES", ACCENT))
                    .child(
                        div()
                            .mt_1()
                            .text_2xl()
                            .font_semibold()
                            .text_color(rgb(TEXT))
                            .child("Qwen Image 2.1 on this GPU"),
                    )
                    .child(
                        div()
                            .mt_1()
                            .text_sm()
                            .text_color(rgb(TEXT_MUTED))
                            .child("Q4_K_M · 1024 × 1024 · 20 steps · runs locally. Research license: check before any product use."),
                    ),
            )
            .child(
                div()
                    .p_4()
                    .rounded_lg()
                    .border_1()
                    .border_color(rgb(BORDER))
                    .bg(rgb(CARD_BG))
                    .flex()
                    .items_center()
                    .justify_between()
                    .gap_3()
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .child(super::atlas_control::kicker("MODEL FILES", model_text.1))
                            .child(
                                div()
                                    .mt_1()
                                    .font_semibold()
                                    .text_color(rgb(TEXT))
                                    .child(model_text.0),
                            )
                            .child(div().mt_1().text_xs().text_color(rgb(TEXT_MUTED)).child(model_text.2)),
                    )
                    .child(
                        Button::new("images-check-files")
                            .label("Check files")
                            .small()
                            .ghost()
                            .disabled(images.verifying || running)
                            .on_click(cx.listener(|this, _, window, cx| {
                                this.verify_image_models(HashMode::SizeOnly, window, cx);
                            })),
                    )
                    .child(
                        Button::new("images-verify-hashes")
                            .label(if images.verifying { "Verifying…" } else { "Verify hashes" })
                            .small()
                            .ghost()
                            .disabled(images.verifying || running)
                            .on_click(cx.listener(|this, _, window, cx| {
                                this.verify_image_models(HashMode::Full, window, cx);
                            })),
                    ),
            )
            .child(
                div()
                    .p_4()
                    .rounded_lg()
                    .border_1()
                    .border_color(rgb(BORDER))
                    .bg(rgb(CARD_BG))
                    .flex()
                    .flex_col()
                    .gap_3()
                    .child(Input::new(&images.prompt))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_3()
                            .flex_wrap()
                            .child(
                                div()
                                    .text_sm()
                                    .text_color(rgb(TEXT_MUTED))
                                    .child(format!("Seed {}", images.seed)),
                            )
                            .child(
                                Button::new("images-new-seed")
                                    .label("New seed")
                                    .small()
                                    .ghost()
                                    .disabled(running)
                                    .on_click(cx.listener(|this, _, _, cx| this.new_image_seed(cx))),
                            )
                            .child(
                                Button::new("images-encoder")
                                    .label(encoder_label)
                                    .small()
                                    .ghost()
                                    .disabled(running)
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.images.encoder = match this.images.encoder {
                                            EncoderPlacement::Cpu => EncoderPlacement::Gpu,
                                            EncoderPlacement::Gpu => EncoderPlacement::Cpu,
                                        };
                                        cx.notify();
                                    })),
                            )
                            .child(div().flex_1())
                            .when(running, |row| {
                                row.child(
                                    Button::new("images-cancel")
                                        .label("Cancel")
                                        .small()
                                        .danger()
                                        .on_click(cx.listener(|this, _, _, cx| this.cancel_image_generation(cx))),
                                )
                            })
                            .when(!running, |row| {
                                row.child(
                                    Button::new("images-generate")
                                        .label("Generate")
                                        .small()
                                        .primary()
                                        .disabled(images.models.is_none() || images.verifying)
                                        .on_click(cx.listener(|this, _, window, cx| {
                                            this.start_image_generation(window, cx);
                                        })),
                                )
                            }),
                    ),
            );

        if running {
            let status = match images.progress {
                Some(reading) => format!(
                    "Step {}/{} · {:.1} s/step · {:.0} s elapsed",
                    reading.step,
                    reading.total,
                    reading.seconds_per_step,
                    images.started.map(|t| t.elapsed().as_secs_f32()).unwrap_or(0.0)
                ),
                None => "Loading the models…".into(),
            };
            let fraction = images
                .progress
                .map(|reading| reading.step as f32 / reading.total.max(1) as f32)
                .unwrap_or(0.0);
            panel = panel.child(
                div()
                    .p_4()
                    .rounded_lg()
                    .border_1()
                    .border_color(rgb(BORDER))
                    .bg(rgb(CARD_BG))
                    .child(div().text_sm().text_color(rgb(TEXT)).child(status))
                    .child(
                        div()
                            .mt_2()
                            .h(px(4.))
                            .rounded_full()
                            .bg(rgb(0x2a3230))
                            .child(div().h_full().rounded_full().bg(rgb(ACCENT)).w(gpui::relative(fraction))),
                    ),
            );
        }

        if let Some(error) = &images.error {
            panel = panel.child(
                div()
                    .p_3()
                    .rounded_md()
                    .bg(rgb(0x2a1d1b))
                    .text_sm()
                    .text_color(rgb(BLOCKED))
                    .child(error.clone()),
            );
        }

        if let Some(result) = &images.result {
            let receipt = &result.receipt;
            panel = panel.child(
                div()
                    .p_4()
                    .rounded_lg()
                    .border_1()
                    .border_color(rgb(BORDER))
                    .bg(rgb(CARD_BG))
                    .flex()
                    .flex_col()
                    .gap_3()
                    .child(
                        img(result.path.clone())
                            .object_fit(ObjectFit::Contain)
                            .max_h(px(560.))
                            .w_full(),
                    )
                    .child(div().text_sm().text_color(rgb(TEXT)).child(receipt.settings.prompt.clone()))
                    .child(
                        div().text_xs().text_color(rgb(TEXT_MUTED)).child(format!(
                            "seed {} · {} steps · {}×{} · {:.1} s · encoder {:?} · receipt next to the image",
                            receipt.settings.seed,
                            receipt.settings.steps,
                            receipt.output.width,
                            receipt.output.height,
                            receipt.elapsed_ms as f32 / 1000.0,
                            receipt.settings.encoder,
                        )),
                    )
                    .child(
                        div()
                            .text_xs()
                            .text_color(rgb(TEXT_MUTED))
                            .child(result.path.display().to_string()),
                    ),
            );
        }

        panel.into_any_element()
    }
}
