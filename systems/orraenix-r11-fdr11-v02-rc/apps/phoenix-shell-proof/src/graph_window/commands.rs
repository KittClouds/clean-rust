use super::{GraphGpuTelemetry, InteractionStressProof};
use graph_model::GraphSnapshot;
use phoenix_scene_archive::PositionRecord;
use phoenix_scene_contract::Manifold;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::SyncSender;
use std::sync::Arc;

pub(super) enum GraphWindowCommand {
    SyncKernelState,
    ShowResearchSnapshot {
        snapshot: GraphSnapshot,
        manifold_positions: Arc<[Vec<PositionRecord>; 6]>,
        manifold: Manifold,
    },
    ClearResearchSnapshot,
    RestoreResidentScene,
    OpenBrickArchive(std::path::PathBuf),
    CloseBrickArchive,
    SetV2LodDebug(bool),
    SetV2PoolTier(graph_render_wgpu::VramPoolTier),
    SetV2SseThreshold(f32),
    InspectCaps {
        space_only: bool,
        depth: u8,
        cutaway: bool,
    },
    FitGraph,
    ResetCamera,
    ResetSwitchTelemetry,
    RouteWalk(RouteWalkRequest),
    ReaderGlow(Option<ReaderGlowRequest>),
    StressInteraction(SyncSender<Result<InteractionStressProof, String>>),
    PickProbePoint(SyncSender<Option<(u32, u32)>>),
    RecoverRenderer(SyncSender<Result<(), String>>),
    ProbeFocus(SyncSender<bool>),
    Barrier(SyncSender<()>),
    Telemetry(SyncSender<GraphGpuTelemetry>),
    Shutdown,
}

/// The Reader's current segment as spoken byte ranges in its saved
/// revision. The graph thread resolves them through stored bindings.
#[derive(Clone, Debug)]
pub struct ReaderGlowRequest {
    pub binding: ReaderGlowBinding,
    pub segment: u32,
    pub ranges: std::sync::Arc<[(u32, u32)]>,
    pub research_members: Option<std::sync::Arc<[u64]>>,
    pub playing: bool,
    pub follow: bool,
    pub observed_at: std::time::Instant,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ReaderGlowBinding {
    pub generation: phoenix_scene_contract::GraphGeneration,
    pub document: u64,
    pub revision: u64,
    pub content_hash: [u8; 32],
}

impl ReaderGlowBinding {
    pub(super) fn matches(
        self,
        rendered: Option<phoenix_scene_contract::GraphGeneration>,
        current: phoenix_scene_contract::GraphGeneration,
        document: u64,
        revision: u64,
        content_hash: [u8; 32],
    ) -> bool {
        rendered == Some(self.generation)
            && current == self.generation
            && document == self.document
            && revision == self.revision
            && content_hash == self.content_hash
    }
}

#[cfg(test)]
#[test]
fn reader_glow_requires_the_rendered_generation_and_exact_document() {
    use phoenix_scene_contract::GraphGeneration;
    let g = GraphGeneration(7);
    let later = GraphGeneration(8);
    let binding = ReaderGlowBinding {
        generation: g,
        document: 9,
        revision: 10,
        content_hash: [11; 32],
    };
    assert!(binding.matches(Some(g), g, 9, 10, [11; 32]));
    assert!(!binding.matches(Some(g), later, 9, 10, [11; 32]));
    assert!(!binding.matches(Some(later), g, 9, 10, [11; 32]));
    assert!(!binding.matches(Some(g), g, 8, 10, [11; 32]));
    assert!(!binding.matches(Some(g), g, 9, 11, [11; 32]));
    assert!(!binding.matches(Some(g), g, 9, 10, [12; 32]));
}

/// Shell requests for the guided route walk. The renderer owns the frozen
/// route; the shell only issues transport commands and reads status.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RouteWalkRequest {
    Start,
    Transport(graph_render_wgpu::RouteWalkCommand),
    Exit,
    FlowStart,
    FlowExit,
    StoryStart,
    Story(graph_render_wgpu::StoryCommand),
    StoryExit,
}

#[derive(Default)]
pub(super) struct GraphQueueMetrics {
    pub(super) pending: AtomicU64,
    pub(super) high_water: AtomicU64,
}

impl GraphQueueMetrics {
    pub(super) fn begin_send(&self) {
        let pending = self
            .pending
            .fetch_add(1, Ordering::Relaxed)
            .saturating_add(1);
        self.high_water.fetch_max(pending, Ordering::Relaxed);
    }

    pub(super) fn cancel_send(&self) {
        self.pending.fetch_sub(1, Ordering::Relaxed);
    }

    pub(super) fn received(&self) {
        self.pending.fetch_sub(1, Ordering::Relaxed);
    }
}

#[allow(clippy::enum_variant_names)]
#[derive(Clone, Copy, Debug)]
pub(super) enum GraphWake {
    CommandsReady,
    ViewportReady,
    PickReady,
}
