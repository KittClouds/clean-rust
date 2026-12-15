//! Shared committed-source checks for publication, startup, and recovery.
use std::path::Path;

use phoenix_graph_generation_v2::GenerationHeader;
use phoenix_scene_publisher::{
    ScenePublicationKind, ScenePublicationReceipt, ScenePublicationStore,
};
use phoenix_workspace::{open_document, DocumentLease, EntityRegistry, EntryId, WorkspaceDocument};

use crate::analysis::{restore_scene_analysis, RestoredAnalysis};
use crate::scene_authority_v2::ProductionSceneAuthorityV2;
use crate::KernelError;

pub fn verify_recovery_scene(
    workspace_path: &Path,
    scene_root: &Path,
    workspace: &WorkspaceDocument,
    registry: &EntityRegistry,
) -> Result<Option<ScenePublicationReceipt>, KernelError> {
    let publisher = ScenePublicationStore::at_root(scene_root);
    let Some(published) = publisher.open_current()? else {
        return Ok(None);
    };
    let receipt = published.receipt;
    if receipt.kind == ScenePublicationKind::Full {
        let note = receipt.document_id.ok_or(KernelError::InvalidV2CompilerAuthority)?;
        let lease = open_document(workspace_path, workspace, EntryId(note))?;
        reopen_current_authority(workspace_path, &publisher, receipt, &lease, registry.revision())?;
        crate::atlas_review::AtlasReviewLedger::open(workspace_path)?;
    }
    Ok(Some(receipt))
}

pub(super) fn reopen_current_authority(
    workspace_path: &Path,
    publisher: &ScenePublicationStore,
    receipt: ScenePublicationReceipt,
    lease: &DocumentLease,
    registry_revision: u64,
) -> Result<(ProductionSceneAuthorityV2, Option<RestoredAnalysis>), KernelError> {
    let compiler = crate::scene_compiler_authority::read(publisher, receipt)?;
    match crate::scene_compiler_authority_v3::verify(publisher, receipt) {
        Ok(visual) if visual.source_generation_hash != compiler.source_generation_hash => {
            return Err(KernelError::InvalidV3VisualAuthority);
        }
        Ok(_) => {}
        Err(KernelError::MissingV3VisualAuthority) if compiler.analysis.is_none() => {}
        Err(error) => return Err(error),
    }
    let authority = crate::scene_authority_v2::open_exact(
        workspace_path,
        receipt.document_id.ok_or(KernelError::InvalidV2CompilerAuthority)?,
        receipt.registry_revision,
        compiler.source_generation_hash,
    )?;
    let analysis = verify_source_dependencies(
        workspace_path, receipt, lease, registry_revision, authority.generation.header(),
    )?;
    if let Some(expected) = compiler.analysis {
        if analysis.as_ref().map(RestoredAnalysis::dependency_hashes) != Some(expected) {
            return Err(KernelError::InvalidV2CompilerAuthority);
        }
    }
    Ok((authority, analysis))
}

pub(super) fn verify_source_dependencies(
    workspace_path: &Path,
    receipt: ScenePublicationReceipt,
    lease: &DocumentLease,
    registry_revision: u64,
    header: &GenerationHeader,
) -> Result<Option<RestoredAnalysis>, KernelError> {
    if receipt.document_id != Some(lease.entry_id.0)
        || header.native_document_id != lease.entry_id.0
        || header.document_revision != lease.revision.0
        || header.content_hash != lease.content_hash.0
        || header.registry_revision != registry_revision
        || receipt.registry_revision != registry_revision
    {
        return Err(KernelError::AnalysisAuthorityMismatch);
    }
    #[cfg(test)]
    if header.cohort_hash == *blake3::hash(b"phoenix-app-core-v2-test-fixture").as_bytes() {
        return Ok(None);
    }
    restore_scene_analysis(workspace_path, lease, header)?
        .map(Some)
        .ok_or(KernelError::AnalysisAuthorityMismatch)
}
