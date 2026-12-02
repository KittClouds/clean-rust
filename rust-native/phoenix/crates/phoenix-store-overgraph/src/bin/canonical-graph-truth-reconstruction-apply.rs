use std::env;
use std::fs;
use std::path::{Path, PathBuf};

use phoenix_graph_kernel::{GraphTruthCommit, GraphTruthLineage};
use phoenix_store_native_core::{
    GraphTruthCommitAppend, PhoenixGraphKernelStoreV2, PhoenixNativeDecisionStore,
};
use phoenix_store_overgraph::PhoenixOvergraphStore;
use phoenix_types::{
    GraphDecisionRewardDimension, NativeDecisionReceipt, CANONICAL_HUMAN_EVALUATION_POLICY,
};
use serde::{Deserialize, Serialize};

const TOOL_SCHEMA: &str = "phoenix-canonical-graph-truth-reconstruction/v1";
const BUNDLE_SCHEMA: &str = "phoenix-reconstructed-graph-truth-bundle/v1";
const REPORT_SCHEMA: &str = "phoenix-reconstructed-graph-truth-report/v1";
const AUTHORITY: &str = "deterministic_reconstruction_not_original_recovery";
const EXPECTED_COHORT: &str = "b3-41b1287722cae9438c412f5a818f446c0386bbb44c7b48870a1e2806a4ea2a14";

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReconstructionBundle {
    schema_version: String,
    tool_schema: String,
    authority_class: String,
    cohort_blake3: String,
    source_manifest_id: String,
    source_snapshot_id: String,
    source_continuity_snapshot_id: String,
    reconstruction_receipt_id: String,
    commits_blake3: String,
    bundle_blake3: String,
    commits: Vec<GraphTruthCommit>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct ReconstructionReport {
    schema_version: &'static str,
    mode: &'static str,
    store_path: String,
    cohort_blake3: String,
    source_snapshot_id: String,
    bundle_path: String,
    bundle_blake3: String,
    commits_blake3: String,
    decisions: usize,
    candidates: usize,
    outcomes: usize,
    human_acceptance: usize,
    commits: usize,
    appended: usize,
    already_present: usize,
    kernel_generation: u64,
    exact_expected_commit_ids: bool,
    exact_decision_receipt_membership: bool,
    explicit_reconstruction_provenance: bool,
}

fn main() -> Result<(), String> {
    let mut arguments = env::args_os().skip(1);
    let mode = arguments
        .next()
        .ok_or_else(usage)?
        .to_string_lossy()
        .into_owned();
    if mode != "apply" && mode != "verify" {
        return Err(usage());
    }
    let store_path = path_arg(&mut arguments)?;
    let bundle_path = path_arg(&mut arguments)?;
    if arguments.next().is_some() {
        return Err(usage());
    }
    apply_or_verify(&store_path, &bundle_path, mode == "apply")
}

fn apply_or_verify(store_path: &Path, bundle_path: &Path, apply: bool) -> Result<(), String> {
    let bundle: ReconstructionBundle = read_json(bundle_path)?;
    validate_bundle(&bundle)?;
    let store = PhoenixOvergraphStore::open(store_path).map_err(stringify)?;
    verify_store_authorities(&store, &bundle, apply)?;

    let mut appended = 0;
    let mut already_present = 0;
    if apply {
        for commit in &bundle.commits {
            match store.append_graph_truth_commit(commit).map_err(stringify)? {
                GraphTruthCommitAppend::Appended => appended += 1,
                GraphTruthCommitAppend::AlreadyPresent { .. } => already_present += 1,
            }
        }
        store.publish_and_close().map_err(stringify)?;
    } else {
        already_present = bundle.commits.len();
        store.close_fast().map_err(stringify)?;
    }

    let reopened = PhoenixOvergraphStore::open(store_path).map_err(stringify)?;
    verify_store_authorities(&reopened, &bundle, false)?;
    let decisions = reopened
        .load_native_decision_receipts()
        .map_err(stringify)?;
    let outcomes = count_outcomes(&reopened, &decisions)?;
    let human_acceptance = count_human_acceptance(&reopened, &decisions)?;
    let kernel_generation = reopened.kernel_current_generation().map_err(stringify)?;
    reopened.close_fast().map_err(stringify)?;

    let report = ReconstructionReport {
        schema_version: REPORT_SCHEMA,
        mode: if apply { "apply" } else { "verify" },
        store_path: store_path.display().to_string(),
        cohort_blake3: bundle.cohort_blake3,
        source_snapshot_id: bundle.source_snapshot_id,
        bundle_path: bundle_path.display().to_string(),
        bundle_blake3: bundle.bundle_blake3,
        commits_blake3: bundle.commits_blake3,
        decisions: decisions.len(),
        candidates: decisions.iter().map(|row| row.candidates.len()).sum(),
        outcomes,
        human_acceptance,
        commits: bundle.commits.len(),
        appended,
        already_present,
        kernel_generation,
        exact_expected_commit_ids: true,
        exact_decision_receipt_membership: true,
        explicit_reconstruction_provenance: true,
    };
    println!(
        "{}",
        serde_json::to_string_pretty(&report).map_err(stringify)?
    );
    Ok(())
}

fn validate_bundle(bundle: &ReconstructionBundle) -> Result<(), String> {
    if bundle.schema_version != BUNDLE_SCHEMA
        || bundle.tool_schema != TOOL_SCHEMA
        || bundle.authority_class != AUTHORITY
        || bundle.cohort_blake3 != EXPECTED_COHORT
        || bundle.commits.len() != 760
    {
        return Err("reconstruction bundle contract mismatch".to_owned());
    }
    let commits_blake3 = content_id(&bundle.commits)?;
    if commits_blake3 != bundle.commits_blake3 {
        return Err("reconstruction commits digest mismatch".to_owned());
    }
    let bundle_blake3 = content_id(&(
        BUNDLE_SCHEMA,
        bundle.cohort_blake3.as_str(),
        bundle.source_manifest_id.as_str(),
        bundle.source_snapshot_id.as_str(),
        bundle.source_continuity_snapshot_id.as_str(),
        bundle.reconstruction_receipt_id.as_str(),
        bundle.commits_blake3.as_str(),
    ))?;
    if bundle_blake3 != bundle.bundle_blake3 {
        return Err("reconstruction bundle digest mismatch".to_owned());
    }
    for (index, commit) in bundle.commits.iter().enumerate() {
        commit.validate().map_err(stringify)?;
        if commit.header.generation != index as u64 + 1
            || !commit
                .header
                .receipt_ids
                .contains(&bundle.reconstruction_receipt_id.as_str().into())
        {
            return Err("reconstruction commit provenance/generation mismatch".to_owned());
        }
    }
    GraphTruthLineage::build(bundle.commits.clone()).map_err(stringify)?;
    Ok(())
}

fn verify_store_authorities(
    store: &PhoenixOvergraphStore,
    bundle: &ReconstructionBundle,
    allow_empty: bool,
) -> Result<(), String> {
    let decisions = store.load_native_decision_receipts().map_err(stringify)?;
    if decisions.len() != 760
        || decisions
            .iter()
            .map(|row| row.candidates.len())
            .sum::<usize>()
            != 2_718
    {
        return Err("store cohort identity drift".to_owned());
    }
    if count_outcomes(store, &decisions)? != 760
        || count_human_acceptance(store, &decisions)? != 760
    {
        return Err("store outcome/reward authority drift".to_owned());
    }
    let commits = store.load_graph_truth_commits().map_err(stringify)?;
    if allow_empty && commits.is_empty() {
        return Ok(());
    }
    if commits != bundle.commits {
        return Err(
            "store GraphTruth commits do not exactly match reconstruction bundle".to_owned(),
        );
    }
    Ok(())
}

fn count_outcomes(
    store: &PhoenixOvergraphStore,
    decisions: &[NativeDecisionReceipt],
) -> Result<usize, String> {
    decisions.iter().try_fold(0usize, |count, decision| {
        store
            .load_native_decision_outcome_receipts(&decision.receipt_id)
            .map(|rows| count + rows.len())
            .map_err(stringify)
    })
}

fn count_human_acceptance(
    store: &PhoenixOvergraphStore,
    decisions: &[NativeDecisionReceipt],
) -> Result<usize, String> {
    decisions.iter().try_fold(0usize, |count, decision| {
        store
            .load_native_decision_reward_evidence_for_decision(&decision.receipt_id)
            .map(|rows| {
                count
                    + rows
                        .into_iter()
                        .filter(|row| {
                            row.dimension == GraphDecisionRewardDimension::HumanAcceptance
                                && row.policy_id == CANONICAL_HUMAN_EVALUATION_POLICY
                        })
                        .count()
            })
            .map_err(stringify)
    })
}

fn read_json<T: for<'de> Deserialize<'de>>(path: &Path) -> Result<T, String> {
    let bytes = fs::read(path).map_err(stringify)?;
    serde_json::from_slice(&bytes).map_err(stringify)
}

fn content_id<T: Serialize>(value: &T) -> Result<String, String> {
    let bytes = serde_json::to_vec(value).map_err(stringify)?;
    Ok(format!("b3-{}", blake3::hash(&bytes).to_hex()))
}

fn path_arg(arguments: &mut impl Iterator<Item = std::ffi::OsString>) -> Result<PathBuf, String> {
    arguments.next().map(PathBuf::from).ok_or_else(usage)
}

fn stringify(error: impl std::fmt::Display) -> String {
    error.to_string()
}

fn usage() -> String {
    "usage: canonical-graph-truth-reconstruction-apply apply|verify <store> <bundle>".to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_noncanonical_bundle_contract() {
        let bundle = ReconstructionBundle {
            schema_version: BUNDLE_SCHEMA.to_owned(),
            tool_schema: TOOL_SCHEMA.to_owned(),
            authority_class: AUTHORITY.to_owned(),
            cohort_blake3: EXPECTED_COHORT.to_owned(),
            source_manifest_id: "manifest".to_owned(),
            source_snapshot_id: "snapshot".to_owned(),
            source_continuity_snapshot_id: "continuity".to_owned(),
            reconstruction_receipt_id: "receipt".to_owned(),
            commits_blake3: content_id(&Vec::<GraphTruthCommit>::new()).expect("digest"),
            bundle_blake3: "invalid".to_owned(),
            commits: Vec::new(),
        };

        assert_eq!(
            validate_bundle(&bundle),
            Err("reconstruction bundle contract mismatch".to_owned())
        );
    }

    #[test]
    fn content_ids_are_deterministic_and_domain_prefixed() {
        let value = ("cohort", 760_u64, 2_718_u64);
        let first = content_id(&value).expect("first digest");
        let second = content_id(&value).expect("second digest");

        assert_eq!(first, second);
        assert!(first.starts_with("b3-"));
        assert_eq!(first.len(), 67);
    }
}
