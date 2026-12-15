pub mod backend;
pub mod confluence;
pub mod contract;
pub mod environment;
pub mod index;
pub mod lexical_index;
pub mod organs;
pub mod planner;
pub mod plug;
pub mod weaver;

pub use backend::*;
pub use contract::*;
pub use environment::ContextEnvironment;
pub use index::*;
pub use organs::PharosBridgeConfig;
pub use plug::{PlugConfig, PlugConnection, PlugPassport};

use orraea_foundation::{Database, RequestActor};

/// Executes a unified native ORRÆA Recall operation across planning, pre-candidate ACL/temporal
/// eligibility, multi-organ gathering, RRF fusion + correspondence, obligation verification, and
/// Context Weaver packet assembly.
pub fn execute_recall(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
    plug: Option<&mut PlugConnection>,
    pharos: Option<&PharosBridgeConfig>,
) -> Result<RecallPacket, RecallError> {
    execute_recall_with_policy(db, actor, req, plug, pharos, None)
}

pub fn execute_recall_with_policy(
    db: &Database,
    actor: &RequestActor,
    req: &RecallRequest,
    plug: Option<&mut PlugConnection>,
    pharos: Option<&PharosBridgeConfig>,
    compatibility_policy: Option<&CompatibilityPolicy>,
) -> Result<RecallPacket, RecallError> {
    if actor.domain_id != req.domain_id {
        return Err(RecallError::Foundation(
            orraea_foundation::DatabaseError::PermissionDenied(
                "recall request domain mismatches authenticated actor domain".into(),
            ),
        ));
    }
    let prepared = planner::prepare_query(db, actor, req)?;
    let gathered = organs::gather_all_organs_with_policy(
        db,
        actor,
        req,
        &prepared,
        plug,
        pharos,
        compatibility_policy,
    )?;
    let fused = confluence::fuse_and_reconcile(
        gathered.candidates,
        &req.obligations,
        req.rrf_k,
        req.budgets.max_total_candidates,
    );
    weaver::weave_context(
        db,
        actor,
        req,
        Some(prepared),
        fused,
        gathered.relationships,
        gathered.trace,
        gathered.capsule_loaded,
        gathered.discovered_total,
        gathered.exposed_total,
        gathered.warnings,
    )
}
pub mod chrysalis;
