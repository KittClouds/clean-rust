//! Status strip and runtime cards for Atlas Control.
//!
//! The strip answers "what state is my graph in and what do I do next" in one
//! line and one button. The runtime cards answer "what is actually loading":
//! one card per component with its lifecycle, the facts read from disk, and
//! live process memory.

use super::{
    kicker, AtlasBuildState, AtlasControlSnapshot, AtlasPrimaryAction, PhoenixShell, ATTENTION,
    BLOCKED, BLUE, BORDER, CARD_BG, READY, TEXT, TEXT_MUTED, WAITING,
};
use gpui::{div, prelude::*, px, rgb, Context, IntoElement};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::{Disableable, Icon, Sizable, StyledExt};
use super::runtime_inventory::{
    format_bytes, format_duration, inventory, AnalysisRuntimeInventory, RuntimeComponent,
    RuntimeComponentKind, RuntimeComponentState, RuntimeDiskInventory,
};
use phoenix_app_core::{AtlasWorkDisposition, NativeProducerRuntimeConfig};
use std::sync::Arc;
use std::time::{Duration, Instant};

const TRACK: u32 = 0x2a3230;
const LIFECYCLE: [&str; 4] = ["On disk", "Verified", "Loaded", "Ready"];
const SAMPLE_INTERVAL: Duration = Duration::from_millis(900);

/// Disk facts for the configured runtime (re-read when its identity changes
/// or on Recheck) and the latest process-memory sample.
#[derive(Default)]
pub(in crate::shell) struct RuntimeCache {
    disk: Option<Arc<RuntimeDiskInventory>>,
    processes: RuntimeProcessSample,
}

/// Working-set sizes of the analysis processes, sampled at most about once a
/// second while Atlas Control is on screen.
#[derive(Clone, Copy, Debug, Default)]
struct RuntimeProcessSample {
    taken: Option<Instant>,
    bridge: Option<ProcessMemory>,
    worker: Option<ProcessMemory>,
}

#[derive(Clone, Copy, Debug)]
struct ProcessMemory {
    pid: u32,
    working_set: u64,
}

impl RuntimeProcessSample {
    fn total(&self) -> u64 {
        self.bridge.map_or(0, |process| process.working_set)
            + self.worker.map_or(0, |process| process.working_set)
    }
}

/// The runtime inventory for this frame: cached disk facts joined with the
/// kernel's live runtime state.
fn runtime_inventory(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
) -> Option<AnalysisRuntimeInventory> {
    let config = NativeProducerRuntimeConfig::from_env().ok()?;
    let identity = config.resident_identity();
    let mut cache = shell.runtime_cache.borrow_mut();
    let disk = match cache.disk.as_ref() {
        Some(disk) if disk.identity() == identity => Arc::clone(disk),
        _ => {
            let disk = Arc::new(RuntimeDiskInventory::read(&config, identity));
            cache.disk = Some(Arc::clone(&disk));
            disk
        }
    };
    inventory(
        Some(&disk),
        &control.analysis_runtime,
        control.build_state == AtlasBuildState::Building,
    )
}

fn sample_processes(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    runtime: Option<&AnalysisRuntimeInventory>,
) -> RuntimeProcessSample {
    let mut cache = shell.runtime_cache.borrow_mut();
    if cache
        .processes
        .taken
        .is_some_and(|taken| taken.elapsed() < SAMPLE_INTERVAL)
    {
        return cache.processes;
    }
    let bridge_pid = runtime.and_then(|runtime| runtime.bridge_pid);
    cache.processes = processes::sample(bridge_pid, &control.analysis_runtime.producer);
    cache.processes.taken = Some(Instant::now());
    cache.processes
}

pub(super) fn state_tone(state: RuntimeComponentState) -> u32 {
    match state {
        RuntimeComponentState::Missing => BLOCKED,
        RuntimeComponentState::Cold => WAITING,
        RuntimeComponentState::Loading => ATTENTION,
        RuntimeComponentState::Resident => READY,
        RuntimeComponentState::Running => BLUE,
    }
}

fn state_label(state: RuntimeComponentState) -> &'static str {
    match state {
        RuntimeComponentState::Missing => "Needs fix",
        RuntimeComponentState::Cold => "Cold",
        RuntimeComponentState::Loading => "Loading",
        RuntimeComponentState::Resident => "Resident",
        RuntimeComponentState::Running => "Running",
    }
}

fn component_icon(kind: RuntimeComponentKind) -> &'static str {
    match kind {
        RuntimeComponentKind::DynamicNer => "icons/atlas-scan.svg",
        RuntimeComponentKind::Nli => "icons/atlas-scale.svg",
        RuntimeComponentKind::Bridge => "icons/atlas-server.svg",
    }
}

fn icon(path: &'static str, tone: u32) -> Icon {
    Icon::empty().path(path).text_color(rgb(tone))
}

/// What the strip says and does, derived once so the badge, icon and button
/// always agree.
struct StripState {
    tone: u32,
    icon: &'static str,
    badge: &'static str,
    headline: String,
    detail: String,
    fix: Option<String>,
}

fn strip_state(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    runtime: Option<&AnalysisRuntimeInventory>,
) -> StripState {
    let warming = shell.analysis_warm_pending || control.analysis_runtime.warming;
    let broken = runtime.and_then(|runtime| {
        runtime
            .components
            .iter()
            .find(|component| component.state == RuntimeComponentState::Missing)
    });
    let fix = broken
        .and_then(|component| {
            component
                .fix
                .as_ref()
                .map(|fix| format!("{}: {fix}", component.name))
        })
        .or_else(|| {
            shell
                .analysis_warm_error
                .as_ref()
                .map(|error| format!("Warming failed: {error}"))
        });
    let (tone, icon, badge) = match control.build_state {
        AtlasBuildState::Building => (BLUE, "icons/atlas-loader.svg", "RUNNING"),
        AtlasBuildState::Failed => (BLOCKED, "icons/atlas-alert.svg", "STOPPED"),
        _ if broken.is_some() => (BLOCKED, "icons/atlas-alert.svg", "NEEDS FIX"),
        _ if warming => (ATTENTION, "icons/atlas-loader.svg", "LOADING"),
        AtlasBuildState::Published => (READY, "icons/atlas-live.svg", "LIVE"),
        AtlasBuildState::VerificationRequired => (BLUE, "icons/atlas-graph.svg", "UNVERIFIED"),
        AtlasBuildState::Ready => (BLUE, "icons/atlas-graph.svg", "READY"),
        AtlasBuildState::Cancelled => (WAITING, "icons/atlas-graph.svg", "CANCELLED"),
        AtlasBuildState::RuntimeUnavailable if control.analysis_runtime.configured => {
            (WAITING, "icons/atlas-cold.svg", "MODELS COLD")
        }
        AtlasBuildState::RuntimeUnavailable => (BLOCKED, "icons/atlas-alert.svg", "NOT CONNECTED"),
        AtlasBuildState::WaitingForDocument => (WAITING, "icons/atlas-graph.svg", "NO NOTE"),
    };
    StripState {
        tone,
        icon,
        badge,
        headline: control.headline.to_string(),
        detail: strip_detail(shell, control, runtime, warming),
        fix,
    }
}

fn strip_detail(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    runtime: Option<&AnalysisRuntimeInventory>,
    warming: bool,
) -> String {
    if warming {
        let elapsed = shell
            .analysis_warm_started
            .map(|started| format!("{:.1} s", started.elapsed().as_secs_f32()))
            .unwrap_or_else(|| "just started".to_owned());
        let memory = sample_processes(shell, control, runtime).total();
        return if memory > 0 {
            format!(
                "Loading GLiNER, then ModernBERT · {elapsed} · {} in memory so far",
                format_bytes(memory)
            )
        } else {
            format!("Starting the analysis bridge · {elapsed}")
        };
    }
    let mut parts = Vec::with_capacity(4);
    if let Some(generation) = control.generation_id {
        parts.push(format!("Generation {generation}"));
    }
    if let (Some(document), Some(revision)) = (control.document_id, control.document_revision) {
        parts.push(format!("Note {document} · rev {revision}"));
    }
    if let Some(run) = control.last_run.as_ref() {
        parts.push(format!(
            "last run {}",
            format_duration(run.timings.total_micros)
        ));
        if matches!(
            run.reuse.analysis,
            AtlasWorkDisposition::ReusedResident | AtlasWorkDisposition::ReusedDurable
        ) {
            parts.push("analysis reused".to_owned());
        }
    }
    if parts.is_empty() {
        control.guidance.to_string()
    } else {
        parts.join(" · ")
    }
}

pub(super) fn render_status_strip(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    cx: &mut Context<PhoenixShell>,
) -> impl IntoElement {
    let runtime = runtime_inventory(shell, control);
    let strip = strip_state(shell, control, runtime.as_ref());
    let tone = strip.tone;
    div()
        .w_full()
        .flex()
        .rounded_lg()
        .border_1()
        .border_color(rgb(BORDER))
        .bg(rgb(CARD_BG))
        .overflow_hidden()
        .child(div().w(px(3.)).flex_shrink_0().bg(rgb(tone)))
        .child(
            div()
                .flex_1()
                .min_w_0()
                .p_4()
                .flex()
                .flex_col()
                .gap_3()
                .child(
                    div()
                        .flex()
                        .items_center()
                        .gap_4()
                        .child(
                            div()
                                .size(px(40.))
                                .flex_shrink_0()
                                .rounded_full()
                                .flex()
                                .items_center()
                                .justify_center()
                                .bg(rgb(tint(tone)))
                                .child(icon(strip.icon, tone).size(px(20.))),
                        )
                        .child(
                            div()
                                .flex_1()
                                .min_w_0()
                                .child(
                                    div()
                                        .flex()
                                        .items_center()
                                        .gap_2()
                                        .child(
                                            div()
                                                .truncate()
                                                .text_xl()
                                                .font_semibold()
                                                .text_color(rgb(TEXT))
                                                .child(strip.headline),
                                        )
                                        .child(pill(strip.badge, tone)),
                                )
                                .child(
                                    div()
                                        .mt_1()
                                        .truncate()
                                        .text_sm()
                                        .text_color(rgb(TEXT_MUTED))
                                        .child(strip.detail),
                                ),
                        )
                        .child(primary_button(shell, control, runtime.as_ref(), cx)),
                )
                .when_some(strip.fix, |column, fix| {
                    column.child(
                        div()
                            .flex()
                            .items_start()
                            .gap_2()
                            .px_3()
                            .py_2()
                            .rounded_md()
                            .bg(rgb(0x2a1d1b))
                            .child(icon("icons/atlas-alert.svg", BLOCKED).size(px(14.)))
                            .child(
                                div()
                                    .flex_1()
                                    .min_w_0()
                                    .text_sm()
                                    .text_color(rgb(0xe6b5ae))
                                    .child(fix),
                            ),
                    )
                }),
        )
}

fn primary_button(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    runtime: Option<&AnalysisRuntimeInventory>,
    cx: &mut Context<PhoenixShell>,
) -> impl IntoElement {
    let warming = shell.analysis_warm_pending || control.analysis_runtime.warming;
    let busy = warming || shell.graph_rebuild_pending;
    let broken = runtime.is_some_and(|runtime| {
        runtime
            .components
            .iter()
            .any(|component| component.state == RuntimeComponentState::Missing)
    });
    let (label, enabled): (String, bool) = if shell.graph_rebuild_pending
        || control.build_state == AtlasBuildState::Building
    {
        ("Running…".into(), false)
    } else if warming {
        let elapsed = shell
            .analysis_warm_started
            .map(|started| format!(" {:.0} s", started.elapsed().as_secs_f32()))
            .unwrap_or_default();
        (format!("Warming…{elapsed}"), false)
    } else if broken || control.primary_action == AtlasPrimaryAction::ConfigurePipeline {
        ("Recheck runtime".into(), true)
    } else {
        match control.primary_action {
            AtlasPrimaryAction::OpenDocument => ("Choose a note".into(), true),
            AtlasPrimaryAction::WarmModels => ("Warm models".into(), true),
            AtlasPrimaryAction::RunPipeline => (
                "Run pipeline".into(),
                control.analysis_runtime.ready && !busy,
            ),
            AtlasPrimaryAction::Wait | AtlasPrimaryAction::ConfigurePipeline => {
                ("Waiting…".into(), false)
            }
        }
    };
    let recheck = broken || control.primary_action == AtlasPrimaryAction::ConfigurePipeline;
    let action = control.primary_action;
    Button::new("atlas-strip-primary")
        .label(label)
        .primary()
        .disabled(!enabled)
        .on_click(cx.listener(move |this, _, window, cx| {
            if recheck {
                this.recheck_analysis_runtime(cx);
            } else {
                this.dispatch_atlas_action(action, window, cx);
            }
        }))
}

impl PhoenixShell {
    pub(super) fn recheck_analysis_runtime(&mut self, cx: &mut Context<Self>) {
        self.analysis_warm_error = None;
        *self.runtime_cache.borrow_mut() = RuntimeCache::default();
        self.status = "ATLAS / RUNTIME RECHECKED".into();
        cx.notify();
    }
}

pub(super) fn render_runtime_section(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    cx: &mut Context<PhoenixShell>,
) -> impl IntoElement {
    let runtime = runtime_inventory(shell, control);
    let Some(runtime) = runtime.as_ref() else {
        return div()
            .mt_5()
            .p_4()
            .rounded_lg()
            .border_1()
            .border_color(rgb(BORDER))
            .bg(rgb(CARD_BG))
            .child(kicker("RUNTIME", BLOCKED))
            .child(
                div()
                    .mt_2()
                    .text_sm()
                    .text_color(rgb(TEXT_MUTED))
                    .child(control.analysis_runtime.detail.to_string()),
            )
            .into_any_element();
    };
    let processes = sample_processes(shell, control, Some(runtime));
    let resident = runtime
        .components
        .iter()
        .filter(|component| {
            matches!(
                component.state,
                RuntimeComponentState::Resident | RuntimeComponentState::Running
            )
        })
        .count();
    let disk: u64 = runtime
        .components
        .iter()
        .map(|component| component.disk_bytes)
        .sum();
    let mut summary = format!("{resident} of 3 resident");
    if processes.total() > 0 {
        summary.push_str(&format!(" · {} in memory", format_bytes(processes.total())));
    }
    summary.push_str(&format!(" · {} on disk", format_bytes(disk)));

    let mut cards = div().mt_3().flex().flex_wrap().gap_3();
    for component in &runtime.components {
        cards = cards.child(component_card(component, &processes));
    }
    div()
        .mt_5()
        .child(
            div()
                .flex()
                .items_center()
                .justify_between()
                .gap_3()
                .child(
                    div()
                        .flex()
                        .items_baseline()
                        .gap_3()
                        .child(kicker("RUNTIME", TEXT_MUTED))
                        .child(
                            div()
                                .text_sm()
                                .text_color(rgb(TEXT_MUTED))
                                .child(summary),
                        ),
                )
                .child(
                    Button::new("atlas-runtime-recheck")
                        .label("Recheck")
                        .small()
                        .ghost()
                        .disabled(shell.analysis_warm_pending)
                        .on_click(cx.listener(|this, _, _, cx| {
                            this.recheck_analysis_runtime(cx);
                        })),
                ),
        )
        .child(cards)
        .into_any_element()
}

fn component_card(
    component: &RuntimeComponent,
    processes: &RuntimeProcessSample,
) -> impl IntoElement {
    let tone = state_tone(component.state);
    let memory = match component.kind {
        RuntimeComponentKind::DynamicNer => processes.worker.map(|process| {
            format!(
                "{} · worker pid {}",
                format_bytes(process.working_set),
                process.pid
            )
        }),
        RuntimeComponentKind::Nli => processes
            .bridge
            .map(|_| "in the bridge process".to_owned()),
        RuntimeComponentKind::Bridge => processes.bridge.map(|process| {
            format!(
                "{} · pid {}",
                format_bytes(process.working_set),
                process.pid
            )
        }),
    };
    let mut facts = div().mt_3().flex().flex_col().gap_1();
    for fact in &component.facts {
        facts = facts.child(fact_row(fact.label, fact.value.to_string(), fact.problem));
    }
    if let Some(memory) = memory {
        facts = facts.child(fact_row("Memory", memory, false));
    }
    div()
        .flex_1()
        .min_w(px(260.))
        .p_4()
        .rounded_lg()
        .border_1()
        .border_color(rgb(if component.state == RuntimeComponentState::Missing {
            0x5a3632
        } else {
            BORDER
        }))
        .bg(rgb(CARD_BG))
        .child(
            div()
                .flex()
                .items_start()
                .gap_3()
                .child(
                    div()
                        .size(px(34.))
                        .flex_shrink_0()
                        .rounded_md()
                        .flex()
                        .items_center()
                        .justify_center()
                        .bg(rgb(0x222a27))
                        .child(icon(component_icon(component.kind), TEXT).size(px(18.))),
                )
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .justify_between()
                                .gap_2()
                                .child(
                                    div()
                                        .truncate()
                                        .font_semibold()
                                        .text_color(rgb(TEXT))
                                        .child(component.name.to_string()),
                                )
                                .child(pill(state_label(component.state), tone)),
                        )
                        .child(
                            div()
                                .mt_0p5()
                                .text_xs()
                                .text_color(rgb(TEXT_MUTED))
                                .child(component.purpose),
                        ),
                ),
        )
        .child(lifecycle(component))
        .child(facts)
        .when_some(
            component
                .fix
                .as_ref()
                .filter(|_| component.state == RuntimeComponentState::Missing),
            |card, fix| {
                card.child(
                    div()
                        .mt_3()
                        .px_3()
                        .py_2()
                        .rounded_md()
                        .bg(rgb(0x2a1d1b))
                        .text_xs()
                        .text_color(rgb(0xe6b5ae))
                        .child(fix.to_string()),
                )
            },
        )
}

/// Four segments: on disk → verified → loaded → ready. Reached steps take the
/// state's colour, a step in progress is half-filled, and the step that failed
/// is red.
fn lifecycle(component: &RuntimeComponent) -> impl IntoElement {
    let tone = state_tone(component.state);
    let reached = usize::from(component.steps_reached);
    let mut bars = div().mt_4().flex().gap_1();
    let mut labels = div().mt_1().flex().gap_1();
    for (index, label) in LIFECYCLE.iter().enumerate() {
        let (fill, fraction, text) = if index < reached {
            (tone, 1.0, TEXT)
        } else if index == reached && component.state == RuntimeComponentState::Loading {
            (ATTENTION, 0.5, TEXT)
        } else if index == reached && component.state == RuntimeComponentState::Missing {
            (BLOCKED, 1.0, BLOCKED)
        } else {
            (TRACK, 0.0, 0x66716d)
        };
        bars = bars.child(
            div()
                .flex_1()
                .h(px(4.))
                .rounded_full()
                .bg(rgb(TRACK))
                .overflow_hidden()
                .child(
                    div()
                        .h_full()
                        .w(gpui::relative(fraction))
                        .rounded_full()
                        .bg(rgb(fill)),
                ),
        );
        labels = labels.child(
            div()
                .flex_1()
                .text_xs()
                .text_color(rgb(text))
                .child(*label),
        );
    }
    div().child(bars).child(labels)
}

fn fact_row(label: &'static str, value: String, problem: bool) -> impl IntoElement {
    div()
        .flex()
        .items_start()
        .gap_3()
        .text_xs()
        .child(
            div()
                .w(px(62.))
                .flex_shrink_0()
                .text_color(rgb(0x7d8884))
                .child(label),
        )
        .child(
            div()
                .flex_1()
                .min_w_0()
                .truncate()
                .text_color(rgb(if problem { BLOCKED } else { 0xc9d2cf }))
                .child(value),
        )
}

pub(super) fn pill(label: &'static str, tone: u32) -> impl IntoElement {
    div()
        .flex_shrink_0()
        .px_2()
        .py_0p5()
        .rounded_full()
        .bg(rgb(tint(tone)))
        .text_xs()
        .font_semibold()
        .text_color(rgb(tone))
        .child(label)
}

/// The tone mixed toward the card background, for pill and icon grounds.
fn tint(tone: u32) -> u32 {
    let mix = |shift: u32| {
        let channel = (tone >> shift) & 0xff;
        let base = (CARD_BG >> shift) & 0xff;
        ((channel * 22 + base * 78) / 100) << shift
    };
    mix(16) | mix(8) | mix(0)
}

#[cfg(windows)]
mod processes {
    use super::{ProcessMemory, RuntimeProcessSample};
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
        TH32CS_SNAPPROCESS,
    };
    use windows::Win32::System::ProcessStatus::{K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
    use windows::Win32::System::Threading::{
        OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION, PROCESS_VM_READ,
    };

    struct Entry {
        pid: u32,
        parent: u32,
        exe: String,
    }

    /// Finds the bridge (by pid, or as this process's child running the
    /// producer executable) and the GLiNER worker it spawned.
    pub(super) fn sample(bridge_pid: Option<u32>, producer: &str) -> RuntimeProcessSample {
        let entries = entries();
        let own = std::process::id();
        let bridge = bridge_pid.or_else(|| {
            entries
                .iter()
                .find(|entry| entry.parent == own && entry.exe.eq_ignore_ascii_case(producer))
                .map(|entry| entry.pid)
        });
        let worker = bridge.and_then(|bridge| {
            entries
                .iter()
                .find(|entry| entry.parent == bridge && entry.exe.to_ascii_lowercase().contains("gliner"))
                .map(|entry| entry.pid)
        });
        RuntimeProcessSample {
            taken: None,
            bridge: bridge.and_then(memory),
            worker: worker.and_then(memory),
        }
    }

    fn entries() -> Vec<Entry> {
        let mut entries = Vec::new();
        // SAFETY: the snapshot handle is checked, used only in this scope and
        // closed once; `entry.dwSize` is initialized before the first call.
        unsafe {
            let Ok(snapshot) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else {
                return entries;
            };
            let mut entry = PROCESSENTRY32W {
                dwSize: std::mem::size_of::<PROCESSENTRY32W>() as u32,
                ..Default::default()
            };
            let mut next = Process32FirstW(snapshot, &mut entry).is_ok();
            while next {
                let length = entry
                    .szExeFile
                    .iter()
                    .position(|unit| *unit == 0)
                    .unwrap_or(entry.szExeFile.len());
                entries.push(Entry {
                    pid: entry.th32ProcessID,
                    parent: entry.th32ParentProcessID,
                    exe: String::from_utf16_lossy(&entry.szExeFile[..length]),
                });
                next = Process32NextW(snapshot, &mut entry).is_ok();
            }
            let _ = CloseHandle(snapshot);
        }
        entries
    }

    fn memory(pid: u32) -> Option<ProcessMemory> {
        // SAFETY: the process handle is checked and closed in this scope, and
        // `counters` is a correctly sized, writable PROCESS_MEMORY_COUNTERS.
        unsafe {
            let handle = OpenProcess(
                PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_VM_READ,
                false,
                pid,
            )
            .ok()?;
            let mut counters = PROCESS_MEMORY_COUNTERS {
                cb: std::mem::size_of::<PROCESS_MEMORY_COUNTERS>() as u32,
                ..Default::default()
            };
            let ok = K32GetProcessMemoryInfo(handle, &mut counters, counters.cb).as_bool();
            let _ = CloseHandle(handle);
            ok.then_some(ProcessMemory {
                pid,
                working_set: counters.WorkingSetSize as u64,
            })
        }
    }
}

#[cfg(not(windows))]
mod processes {
    use super::RuntimeProcessSample;

    pub(super) fn sample(_: Option<u32>, _: &str) -> RuntimeProcessSample {
        RuntimeProcessSample::default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tint_moves_a_tone_toward_the_card() {
        let tinted = tint(READY);
        assert_ne!(tinted, READY);
        assert_ne!(tinted, CARD_BG);
        assert!((tinted >> 8) & 0xff > (CARD_BG >> 8) & 0xff);
    }
}
