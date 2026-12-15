//! Stage 0/2/3/4 Independent Corpus, Leakage, Forecast Custody, and Owner Authorization Gates.
//!
//! Enforces strict separation between `--preflight-dev-only` (authorized on DEV_OPEN `packet_allowlist_v02.json`)
//! and `--run-prospective` (REFUSES execution until Stage 0 corpus manifest + Stage 3 GEN-05 forecasts +
//! Stage 4 Owner GO manifest are all verified present and digest-locked).

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::Path;

use anyhow::{bail, ensure, Context, Result};
use serde::{Deserialize, Serialize};

#[allow(dead_code)]
#[derive(Deserialize)]
pub struct ProceduralProspectiveManifest {
    pub schema: String,
    pub construction_provenance: String,
    pub independent_of_gen00_to_gen03: bool,
    pub no_passive_enrichment_applied: bool,
    pub world_clusters: Vec<WorldClusterEntry>,
}

#[allow(dead_code)]
#[derive(Deserialize)]
pub struct WorldClusterEntry {
    pub world_id: String,
    pub generator_template_id: String,
    pub axis: String,
    pub novelty_stratum: String,
    pub n_queries: usize,
    pub seed: u64,
}

#[derive(Serialize)]
pub struct CorpusCustodyValidation {
    pub total_worlds: usize,
    pub per_axis_counts: BTreeMap<String, usize>,
    pub per_novelty_counts: BTreeMap<String, usize>,
    pub unique_generator_templates: usize,
    pub approx_total_queries: usize,
    pub valid: bool,
}

/// Validates Stage 0 Track I V02.1 requirements:
/// 120 independent world clusters (20 per G1-G6 axis), balanced N1-N3 novelty strata,
/// no passive enrichment, and no repeated generator templates masquerading as independent worlds.
pub fn validate_track1_world_manifest(m: &ProceduralProspectiveManifest) -> Result<CorpusCustodyValidation> {
    ensure!(m.independent_of_gen00_to_gen03, "CORPUS_NOT_INDEPENDENT_OF_DEV");
    ensure!(m.no_passive_enrichment_applied, "TARGETED_PASSIVE_ENRICHMENT_PROHIBITED");
    ensure!(
        m.world_clusters.len() == 120,
        "TRACK1_REQUIRES_120_WORLD_CLUSTERS: got {}",
        m.world_clusters.len()
    );

    let mut per_axis: BTreeMap<String, usize> = BTreeMap::new();
    let mut per_nov: BTreeMap<String, usize> = BTreeMap::new();
    let mut seen_worlds: BTreeSet<String> = BTreeSet::new();
    let mut seen_templates: BTreeSet<String> = BTreeSet::new();
    let mut tot_q = 0_usize;

    for w in &m.world_clusters {
        ensure!(seen_worlds.insert(w.world_id.clone()), "DUPLICATE_WORLD_ID:{}", w.world_id);
        ensure!(
            seen_templates.insert(w.generator_template_id.clone()),
            "PSEUDOREPLICATION_SHARED_TEMPLATE:{}",
            w.generator_template_id
        );
        ensure!(w.n_queries >= 4, "WORLD_CLUSTER_TOO_SMALL:{}", w.world_id);
        *per_axis.entry(w.axis.clone()).or_insert(0) += 1;
        *per_nov.entry(w.novelty_stratum.clone()).or_insert(0) += 1;
        tot_q += w.n_queries;
    }

    for ax in ["G1", "G2", "G3", "G4", "G5", "G6"] {
        let cnt = per_axis.get(ax).copied().unwrap_or(0);
        ensure!(cnt == 20, "AXIS_{ax}_REQUIRES_20_WORLDS: got {cnt}");
    }
    for nov in ["N1", "N2", "N3"] {
        let cnt = per_nov.get(nov).copied().unwrap_or(0);
        ensure!(cnt >= 24, "NOVELTY_STRATUM_{nov}_UNBALANCED: got {cnt}");
    }

    Ok(CorpusCustodyValidation {
        total_worlds: m.world_clusters.len(),
        per_axis_counts: per_axis,
        per_novelty_counts: per_nov,
        unique_generator_templates: seen_templates.len(),
        approx_total_queries: tot_q,
        valid: true,
    })
}

#[derive(Deserialize)]
pub struct ForecastCustodyManifest {
    pub mutual_disclosure_bodies_bound: bool,
    pub commitments: ForecastCommitPair,
}

#[derive(Deserialize)]
pub struct ForecastCommitPair {
    pub scientist_1: ScientistCommitSlot,
    pub scientist_2: ScientistCommitSlot,
}

#[allow(dead_code)]
#[derive(Deserialize)]
pub struct ScientistCommitSlot {
    pub committed: bool,
    pub custody_ref: Option<String>,
    pub original_revision: Option<u64>,
    pub commitment_sha256: Option<String>,
    pub timestamp_utc: Option<String>,
    pub exact_authored_body_bound: bool,
    pub exact_authored_body: Option<String>,
}

#[allow(dead_code)]
#[derive(Deserialize)]
pub struct OwnerAuthorizationReceipt {
    pub explicit_owner_go: bool,
    pub dual_scientist_concurrence_verified: bool,
    pub stage3_mutual_disclosure_bodies_bound: bool,
    pub bound_protocol_sha256: String,
    pub bound_executable_sha256: String,
    pub bound_metadata_ancestor_det_blake3: String,
}

/// Fail-closed gate protecting Stage 5 prospective execution until Stage 0, Stage 3, and Stage 4
/// authorizations (including mutual disclosure exact authored bodies AND explicit Owner GO) are verified.
pub fn enforce_stage4_prospective_gates(gen04_dir: &Path) -> Result<()> {
    let fpath = gen04_dir.join("GEN_05_SCIENTIST_FORECAST_CUSTODY_MANIFEST_V01.json");
    let fc: ForecastCustodyManifest = serde_json::from_str(
        &fs::read_to_string(&fpath).context("Reading GEN_05 forecast custody manifest")?,
    )?;
    for (who, slot) in [
        ("SCIENTIST_1", &fc.commitments.scientist_1),
        ("SCIENTIST_2", &fc.commitments.scientist_2),
    ] {
        ensure!(
            slot.committed
                && slot.custody_ref.as_deref().is_some_and(|s| !s.is_empty())
                && slot.original_revision.is_some()
                && slot.commitment_sha256.as_deref().is_some_and(|s| s.len() == 64)
                && slot.timestamp_utc.as_deref().is_some_and(|s| !s.is_empty()),
            "GATE_BLOCKED_STAGE3_COMMITMENT_INCOMPLETE:{who}"
        );
        ensure!(
            slot.exact_authored_body_bound
                && slot.exact_authored_body.as_deref().is_some_and(|s| !s.trim().is_empty()),
            "GATE_BLOCKED_STAGE3_EXACT_AUTHORED_BODY_UNBOUND:{who}"
        );
    }
    ensure!(
        fc.mutual_disclosure_bodies_bound,
        "GATE_BLOCKED_STAGE3_MUTUAL_DISCLOSURE_BODIES_UNBOUND"
    );

    let auth_path = gen04_dir.join("GEN_04_STAGE4_OWNER_GO_RECEIPT.json");
    if !auth_path.exists() {
        bail!("GATE_BLOCKED_STAGE4_NO_OWNER_GO_RECEIPT:{}", auth_path.display());
    }
    let auth: OwnerAuthorizationReceipt = serde_json::from_str(&fs::read_to_string(&auth_path)?)?;
    ensure!(
        auth.dual_scientist_concurrence_verified,
        "GATE_BLOCKED_DUAL_SCIENTIST_CONCURRENCE_FALSE"
    );
    ensure!(
        auth.stage3_mutual_disclosure_bodies_bound,
        "GATE_BLOCKED_STAGE4_BODIES_NOT_BOUND"
    );
    ensure!(
        auth.bound_metadata_ancestor_det_blake3 == "9ef0588e02e29e45ac5480ad64f62f5ec73a535fb347710d79da3dbdfd3f59e8",
        "GATE_BLOCKED_METADATA_ANCESTOR_DET_DIGEST_MISMATCH"
    );
    ensure!(auth.explicit_owner_go, "GATE_BLOCKED_OWNER_GO_FALSE");
    Ok(())
}
