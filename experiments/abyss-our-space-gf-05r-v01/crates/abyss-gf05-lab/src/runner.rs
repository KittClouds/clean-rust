use crate::authority::{
    authorize_disclosure, digest, evaluate_dependency_controls, key, BranchDependencyReceipt,
    ContentCache, Dependency, EvidenceReceipt, Permit,
};
use crate::generation::{GenerationBindings, GenerationStore};
use crate::graph::evaluate_frozen_graphs;
use crate::ranking::evaluate_frozen_rankings;
use crate::storage::evaluate_frozen_storage;
use crate::{
    read_limited, Error, MAX_FIXTURE_BYTES, MAX_TOTAL_INPUT_BYTES, WORKING_SET_GUARD_BYTES,
};
use serde::Serialize;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::Path;
use std::time::Instant;

#[derive(Debug, serde::Deserialize)]
struct PopulationManifest {
    population_revision: String,
    fixture_count: usize,
    total_frozen_bytes: u64,
    fixtures: Vec<FrozenFile>,
}

#[derive(Debug, serde::Deserialize)]
struct FrozenFile {
    path: String,
    bytes: u64,
    sha256: String,
}

#[derive(Debug, Serialize)]
struct ContinuityReceipt {
    generations_published: usize,
    expected_head_conflicts_refused: usize,
    pinned_reader_preserved_old_bytes: bool,
    restore_republished_verified_content: bool,
    current_head: String,
    retained_payload_bytes: u64,
    reclaimed_bytes: u64,
    verified_generation_binding_manifests: usize,
    publication_scope: &'static str,
    durability_limit: &'static str,
}

#[derive(Debug, Serialize)]
struct DisclosureCheck {
    valid_current_permission_delivered: bool,
    revoked_permission_refused: bool,
    computation_reused: bool,
    evidence_rebound: bool,
    delivered_bytes: u64,
}

#[derive(Debug, Serialize)]
struct CampaignReceipt {
    schema: &'static str,
    campaign: &'static str,
    run_id: String,
    execution_authority: &'static str,
    qualification: &'static str,
    frozen_population_sha256: String,
    source_manifest_sha256: String,
    total_frozen_input_bytes: u64,
    frozen_input_file_count: usize,
    frozen_input_hashes_verified: usize,
    working_set_guard_bytes: usize,
    estimated_peak_working_set_bytes: u64,
    guard_enforced: bool,
    os_process_memory_cap: &'static str,
    graph: crate::graph::GraphReceipt,
    ranking: crate::ranking::RankingReceipt,
    storage: crate::storage::StorageReceipt,
    branch_dependencies: BranchDependencyReceipt,
    continuity: ContinuityReceipt,
    disclosure: DisclosureCheck,
    total_elapsed_ns: u128,
    result: &'static str,
}

pub fn run_campaign(root: &Path, output: &Path) -> Result<(), Error> {
    if output.exists()
        && fs::read_dir(output)
            .map_err(|e| Error::Io(e.to_string()))?
            .next()
            .is_some()
    {
        return Err(Error::Refused(
            "output directory must be empty to preserve immutable attempt",
        ));
    }
    fs::create_dir_all(output).map_err(|e| Error::Io(e.to_string()))?;
    let started = Instant::now();
    let population_path = root.join("POPULATION-MANIFEST-GF05-V03.json");
    let population_manifest = read_limited(&population_path, MAX_FIXTURE_BYTES)?;
    let population: PopulationManifest = serde_json::from_slice(&population_manifest)
        .map_err(|_| Error::InvalidFixture("population manifest"))?;
    let frozen_dir = root.join("data/gf05-frozen");
    let mut expected_names = hashbrown::HashSet::new();
    let mut input_bytes = 0u64;
    for fixture in &population.fixtures {
        let relative = Path::new(&fixture.path);
        if relative.is_absolute()
            || relative
                .components()
                .any(|c| !matches!(c, std::path::Component::Normal(_)))
            || fixture.bytes > MAX_FIXTURE_BYTES as u64
        {
            return Err(Error::InvalidFixture(
                "unsafe path or oversized frozen fixture",
            ));
        }
        let name = relative
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or(Error::InvalidFixture("fixture filename"))?;
        if !expected_names.insert(name.to_owned()) {
            return Err(Error::InvalidFixture("duplicate fixture path"));
        }
        let path = frozen_dir.join(relative);
        let metadata_len = fs::metadata(&path)
            .map_err(|e| Error::Io(e.to_string()))?
            .len();
        if metadata_len != fixture.bytes {
            return Err(Error::InvalidFixture("frozen fixture length mismatch"));
        }
        let data = read_limited(&path, MAX_FIXTURE_BYTES)?;
        if digest(&data) != fixture.sha256 {
            return Err(Error::Integrity);
        }
        input_bytes = input_bytes
            .checked_add(metadata_len)
            .ok_or(Error::Overflow)?;
    }
    let actual_names: hashbrown::HashSet<String> = fs::read_dir(&frozen_dir)
        .map_err(|e| Error::Io(e.to_string()))?
        .map(|entry| entry.map_err(|e| Error::Io(e.to_string())))
        .collect::<Result<Vec<_>, _>>()?
        .into_iter()
        .map(|entry| entry.file_name().to_string_lossy().into_owned())
        .collect();
    if population.population_revision != "V03"
        || actual_names != expected_names
        || population.fixture_count != population.fixtures.len()
        || population.total_frozen_bytes != input_bytes
    {
        return Err(Error::InvalidFixture(
            "population manifest inventory mismatch",
        ));
    }
    if input_bytes as usize > MAX_TOTAL_INPUT_BYTES {
        return Err(Error::Limit("frozen input aggregate"));
    }
    let estimated_peak = input_bytes
        .checked_mul(8)
        .and_then(|v| v.checked_add(128 * 1024 * 1024))
        .ok_or(Error::Overflow)?;
    if estimated_peak > WORKING_SET_GUARD_BYTES as u64 {
        return Err(Error::Limit("planned working-set guard"));
    }

    let source_manifest = read_limited(
        &root.join("SOURCE-MANIFEST-GF05-V01.json"),
        MAX_FIXTURE_BYTES,
    )?;
    let source_hash = digest(&source_manifest);
    let population_hash = digest(&population_manifest);

    let graph = evaluate_frozen_graphs(root)?;
    let ranking = evaluate_frozen_rankings(root)?;
    let storage = evaluate_frozen_storage(root)?;
    let branch_dependencies = evaluate_dependency_controls(root)?;
    if !graph.zero_mismatches
        || ranking.exact_order_mismatches != 0
        || storage.mismatches != 0
        || storage.population_revision != "V03"
        || graph.checks.iter().any(|x| x.invalid_witnesses != 0)
        || ranking
            .checks
            .iter()
            .any(|x| x.exact_topk != x.reserve_topk || x.exact_topk != x.frontier_topk)
        || storage.cells.iter().any(|x| !x.parity)
    {
        return Err(Error::InvalidFixture("candidate correctness gate failed"));
    }

    let store_root = output.join("continuity-store");
    let store = GenerationStore::open(&store_root)?;
    let initial = fs::read(root.join("data/gf05-frozen/storage-dev.bin"))
        .map_err(|e| Error::Io(e.to_string()))?;
    let bindings_for = |payload: &[u8]| GenerationBindings {
        canonical_identity: format!("synthetic-payload-{}", digest(payload)),
        source_snapshot_digest: digest(payload),
        operation_version: "gf05.mutable-body.v1".into(),
        representation_version: "gf05.immutable-generation.v2".into(),
        configuration_signature: digest(b"GF05-FROZEN-CONFIG-V01"),
        dependency_signature: digest(b"GF05-SYNTHETIC-DEPENDENCIES-V01"),
        relationship_policy: "synthetic-typed-relationship-policy-v1".into(),
        arithmetic_contract: "byte-exact-generation-payload-v1".into(),
        evidence_obligations: "source-digest-and-manifest-verification-v1".into(),
        permission_policy: "recheck-current-permit-before-disclosure-v1".into(),
        output_contract: "immutable-complete-generation-v1".into(),
    };
    let initial_bindings = bindings_for(&initial);
    let g1 = store.publish_with_bindings(None, "generation-0001", &initial, &initial_bindings)?;
    let pin = store.pin(&g1.id)?;
    let mut changed = initial.clone();
    if let Some(byte) = changed.get_mut(17) {
        *byte ^= 0x5a;
    }
    let changed_bindings = bindings_for(&changed);
    let g2 = store.publish_with_bindings(
        Some(&g1.id),
        "generation-0002",
        &changed,
        &changed_bindings,
    )?;
    let stale = store.publish(Some(&g1.id), "stale-writer", b"must not publish");
    if !matches!(stale, Err(Error::StaleHead)) {
        return Err(Error::InvalidFixture("stale-head control failed"));
    }
    let g3 = store.restore(&g2.id, &g1.id, "generation-0003-restore")?;
    let restored = store.pin(&g3.id)?;
    let old_pin_ok = pin.payload.as_ref() == initial.as_slice();
    let restored_ok = restored.payload.as_ref() == initial.as_slice();
    let verified_generation_binding_manifests = [&g1.id, &g2.id, &g3.id]
        .into_iter()
        .filter(|id| store.manifest_bytes(id).is_ok())
        .count();
    let reclaimed = store.reclaim_orphans(&[g1.id.clone()])?;
    let head = store.head()?.ok_or(Error::Integrity)?;
    let continuity = ContinuityReceipt {
        generations_published: 3,
        expected_head_conflicts_refused: 1,
        pinned_reader_preserved_old_bytes: old_pin_ok,
        restore_republished_verified_content: restored_ok,
        current_head: head.id,
        retained_payload_bytes: fs::read_dir(store_root.join("payloads")).map_err(|e| Error::Io(e.to_string()))?
            .filter_map(Result::ok).filter_map(|e| e.metadata().ok()).map(|m| m.len()).sum(),
        reclaimed_bytes: reclaimed,
        verified_generation_binding_manifests,
        publication_scope: "same-volume process-level immutable payload plus verified manifest and commit marker",
        durability_limit: "process exits were injected; OS crash, power-loss and hardware write-cache durability were not tested",
    };
    if !continuity.pinned_reader_preserved_old_bytes
        || !continuity.restore_republished_verified_content
        || continuity.verified_generation_binding_manifests != 3
    {
        return Err(Error::Integrity);
    }

    let mut cache = ContentCache::default();
    let ckey = key(
        b"synthetic-source",
        "op-v1",
        "cfg-v1",
        "fixture-scope",
        vec![Dependency {
            name: "symbol:absent".into(),
            resolution: None,
            value_digest: None,
        }],
    );
    let content = cache.insert(ckey.clone(), b"exact-result")?;
    let evidence = EvidenceReceipt {
        evidence_id: "evidence-r1".into(),
        source_revision: "source-r1".into(),
        source_digest: content.source_digest.clone(),
        span_digest: digest(b"synthetic-span"),
        generation: g3.id.clone(),
        scope: "fixture-scope".into(),
    };
    let permit = Permit {
        principal: "synthetic-principal".into(),
        generation: g3.id.clone(),
        scope: "fixture-scope".into(),
        policy_epoch: 7,
        allowed: true,
    };
    let delivered = authorize_disclosure(&content, &evidence, &permit, &permit, 12);
    let denied = authorize_disclosure(
        &content,
        &evidence,
        &permit,
        &Permit {
            allowed: false,
            ..permit.clone()
        },
        12,
    )
    .is_err();
    let disclosure = DisclosureCheck {
        valid_current_permission_delivered: delivered.is_ok(),
        revoked_permission_refused: denied,
        computation_reused: cache.lookup(ckey).is_some(),
        evidence_rebound: delivered
            .as_ref()
            .is_ok_and(|r| r.evidence_id == evidence.evidence_id),
        delivered_bytes: delivered.map_or(0, |r| r.delivered_bytes),
    };
    if !disclosure.valid_current_permission_delivered
        || !disclosure.revoked_permission_refused
        || !disclosure.evidence_rebound
    {
        return Err(Error::InvalidAuthority);
    }

    write_json(output.join("GF05-STRUCTURAL-REPAIR-RAW-V01.json"), &graph)?;
    write_json(output.join("GF05-RANKING-FRONTIER-RAW-V01.json"), &ranking)?;
    write_json(output.join("GF05-PERSISTENT-BODY-RAW-V01.json"), &storage)?;
    write_json(
        output.join("GF05-BRANCH-DEPENDENCY-RAW-V01.json"),
        &branch_dependencies,
    )?;
    write_json(
        output.join("GF05-CONTINUITY-DISCLOSURE-RAW-V01.json"),
        &(&continuity, &disclosure),
    )?;
    let receipt = CampaignReceipt {
        schema: "abyss.gf05.execution-receipt.v1",
        campaign: "abyss-our-space-gf-05-v01",
        run_id: output
            .file_name()
            .and_then(|name| name.to_str())
            .ok_or(Error::InvalidFixture("run output identity"))?
            .to_owned(),
        execution_authority: "GO",
        qualification: "HOLD",
        frozen_population_sha256: population_hash,
        source_manifest_sha256: source_hash,
        total_frozen_input_bytes: input_bytes,
        frozen_input_file_count: population.fixture_count,
        frozen_input_hashes_verified: population.fixture_count,
        working_set_guard_bytes: WORKING_SET_GUARD_BYTES,
        estimated_peak_working_set_bytes: estimated_peak,
        guard_enforced: true,
        os_process_memory_cap:
            "not applied; bounded file, dimension and estimated working-set admission only",
        graph,
        ranking,
        storage,
        branch_dependencies,
        continuity,
        disclosure,
        total_elapsed_ns: started.elapsed().as_nanos(),
        result: "PASS_WITH_SCIENTIFIC_HOLD",
    };
    write_json(output.join("GF05-EXECUTION-RECEIPT-V01.json"), &receipt)?;
    Ok(())
}

fn write_json(path: impl AsRef<Path>, value: &impl Serialize) -> Result<(), Error> {
    let bytes = serde_json::to_vec_pretty(value).map_err(|e| Error::Io(e.to_string()))?;
    let mut f = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path.as_ref())
        .map_err(|e| Error::Io(e.to_string()))?;
    f.write_all(&bytes).map_err(|e| Error::Io(e.to_string()))?;
    f.write_all(b"\n").map_err(|e| Error::Io(e.to_string()))?;
    f.flush().map_err(|e| Error::Io(e.to_string()))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn v02_population_manifest_deserializes_with_frozen_inventory() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        let bytes = read_limited(
            &root.join("POPULATION-MANIFEST-GF05-V03.json"),
            MAX_FIXTURE_BYTES,
        )
        .unwrap();
        let manifest: PopulationManifest = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(manifest.population_revision, "V03");
        assert_eq!(manifest.fixture_count, manifest.fixtures.len());
        assert!(manifest.total_frozen_bytes > 0);
    }
}
