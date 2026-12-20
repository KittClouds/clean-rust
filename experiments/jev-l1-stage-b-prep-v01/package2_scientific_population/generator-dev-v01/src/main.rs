#![allow(dead_code)]

#[path = "../../../../jev-information-density-v08n/generator/src/generator.rs"]
mod base_generator;
#[path = "../../../../jev-information-density-v08n/generator/src/families.rs"]
mod families;

use anyhow::{Context, Result, ensure};
use jev_decision_world_v01 as world;
use serde::{Deserialize, Serialize};
use serde_json::json;
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File, OpenOptions};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};

use base_generator::{Triplet, build_triplet};
use families::TRAIN_FAMILY_COUNT;

const PARTITION: &str = "jev_l1_dev_v01";
const SEED_LABEL: &str = "jev-l1-stage-b-dev-panel-v01/panel-seed";
const FAMILY_ORDER: [&str; 4] = [
    "exposure_control",
    "respiratory_monitoring",
    "salinity_control",
    "vibration_monitoring",
];
// 4 families x 2 directions x 4 crossed pairings x 20 neighborhoods = 640 neighborhoods
const NEIGHBORHOODS_PER_CELL: usize = 20;
const CANDIDATE_BUDGET_PER_FAMILY: usize = 320;
const IDENTITY_FIELDS: [&str; 5] = [
    "world_id",
    "root_id",
    "episode_id",
    "full_rendered_input_hash",
    "selector_input_hash",
];

#[derive(Deserialize)]
struct ExclusionSets {
    schema: String,
    fields: BTreeMap<String, Vec<String>>,
    e1_neighborhood_hashes: Vec<String>,
}

#[derive(Deserialize)]
struct CatalogCandidate {
    slot_role: String,
    candidate_semantic_id: String,
    name: String,
    description: String,
    text: String,
}

#[derive(Deserialize)]
struct CatalogFamily {
    family_slug: String,
    high_pole: [CatalogCandidate; 2],
    low_pole: [CatalogCandidate; 2],
    fixed_other_roles: [CatalogCandidate; 2],
}

#[derive(Deserialize)]
struct CandidateCatalog {
    schema: String,
    families: Vec<CatalogFamily>,
}

#[derive(Serialize)]
struct TargetFreeTextRow<'a> {
    row_index: usize,
    neighborhood_index: usize,
    neighborhood_id: &'a str,
    family_slug: &'a str,
    direction: &'static str,
    pairing_index: usize,
    view: &'static str,
    episode_id: &'a str,
    full_rendered_input_hash: &'a str,
    text: &'a str,
}

#[derive(Serialize)]
struct CustodyTargetRow<'a> {
    neighborhood_index: usize,
    neighborhood_id: &'a str,
    family_slug: &'a str,
    direction: &'static str,
    pairing_index: usize,
    candidate_semantic_ids: Vec<String>,
    old_semantic_id: String,
    new_semantic_id: String,
    anchor_target: Vec<f64>,
    fact_target: Vec<f64>,
}

fn default_seed_u64() -> u64 {
    let mut hasher = Sha256::new();
    hasher.update(SEED_LABEL.as_bytes());
    let digest = hasher.finalize();
    u64::from_le_bytes(digest[..8].try_into().unwrap())
}

fn main() -> Result<()> {
    let mut args = std::env::args().skip(1);
    let dev_manifest_dir = PathBuf::from(args.next().context("dev_manifest_dir required")?);
    let custody_targets_dir = PathBuf::from(args.next().context("custody_targets_dir required")?);
    let exclusion_path = PathBuf::from(args.next().context("l1_exclusion_path required")?);
    let expected_exclusion_sha = args.next().context("expected_exclusion_sha256 required")?;
    let catalog_path = PathBuf::from(args.next().context("adjudicated_catalog_path required")?);
    let expected_catalog_sha = args.next().context("expected_catalog_sha256 required")?;
    ensure!(args.next().is_none(), "unexpected positional argument");

    generate(
        &dev_manifest_dir,
        &custody_targets_dir,
        &exclusion_path,
        &expected_exclusion_sha,
        &catalog_path,
        &expected_catalog_sha,
        default_seed_u64(),
    )
}

fn generate(
    dev_manifest_dir: &Path,
    custody_targets_dir: &Path,
    exclusion_path: &Path,
    expected_exclusion_sha: &str,
    catalog_path: &Path,
    expected_catalog_sha: &str,
    seed: u64,
) -> Result<()> {
    ensure!(!dev_manifest_dir.exists(), "refusing existing dev_manifest_dir");
    ensure!(!custody_targets_dir.exists(), "refusing existing custody_targets_dir");
    ensure!(
        !custody_targets_dir.starts_with(dev_manifest_dir)
            && !dev_manifest_dir.starts_with(custody_targets_dir),
        "EARLY_TARGET_ACCESS: custody_targets_dir and dev_manifest_dir must be physically disjoint"
    );

    let excl_bytes = fs::read(exclusion_path).context("read L1 exclusion set")?;
    let excl_sha = sha256(&excl_bytes);
    ensure!(excl_sha == expected_exclusion_sha, "FRESHNESS_NOT_EVALUABLE: exclusion SHA mismatch");
    let exclusions: ExclusionSets = serde_json::from_slice(&excl_bytes)?;
    ensure!(
        exclusions.schema == "jev-l1-field-exclusion-domain-hash-sets-v01"
            && exclusions.fields.len() == IDENTITY_FIELDS.len()
            && exclusions.e1_neighborhood_hashes.len() == 2_000,
        "FRESHNESS_NOT_EVALUABLE: exclusion schema/cardinality mismatch"
    );

    let cat_bytes = fs::read(catalog_path).context("read candidate catalog")?;
    let cat_sha = sha256(&cat_bytes);
    ensure!(cat_sha == expected_catalog_sha, "CANDIDATE_IDENTITIES_UNAVAILABLE: catalog SHA mismatch");
    let catalog: CandidateCatalog = serde_json::from_slice(&cat_bytes)?;
    ensure!(
        catalog.schema == "jev-l1-stage-b-candidate-catalog-proposal-v01" && catalog.families.len() == 4,
        "CANDIDATE_IDENTITIES_UNAVAILABLE: catalog schema mismatch"
    );

    let mut external = BTreeMap::<String, BTreeSet<String>>::new();
    for field in IDENTITY_FIELDS {
        let vals = exclusions.fields.get(field).context("missing exclusion field")?;
        ensure!(!vals.is_empty(), "empty exclusion field: {field}");
        external.insert(field.to_owned(), vals.iter().cloned().collect());
    }
    let e1_denylist: BTreeSet<String> = exclusions.e1_neighborhood_hashes.into_iter().collect();

    fs::create_dir_all(dev_manifest_dir)?;
    fs::create_dir_all(custody_targets_dir)?;

    let mut texts_writer = writer(dev_manifest_dir.join("dev-panel-texts-target-free-v01.jsonl"))?;
    let mut cand_writer = writer(dev_manifest_dir.join("candidate-texts-v01.jsonl"))?;
    let mut adm_writer = writer(dev_manifest_dir.join("candidate-admission-receipts-v01.jsonl"))?;
    let mut tgt_writer = writer(custody_targets_dir.join("dev-panel-targets-v01.jsonl"))?;

    // Emit all 24 candidate texts in canonical family order
    for fam in &catalog.families {
        for group in [&fam.high_pole[..], &fam.low_pole[..], &fam.fixed_other_roles[..]] {
            for item in group {
                write_jsonl(
                    &mut cand_writer,
                    &json!({
                        "family_slug": fam.family_slug,
                        "slot_role": item.slot_role,
                        "candidate_semantic_id": item.candidate_semantic_id,
                        "name": item.name,
                        "description": item.description,
                        "text": item.text,
                        "text_sha256": sha256(item.text.as_bytes()),
                    }),
                )?;
            }
        }
    }

    let all_specs = families::all_families();
    let mut admitted = IDENTITY_FIELDS
        .iter()
        .map(|f| ((*f).to_owned(), BTreeSet::<String>::new()))
        .collect::<BTreeMap<_, _>>();

    let mut neighborhood_ids: Vec<String> = Vec::with_capacity(640);
    let mut candidate_semantic_ids_all: Vec<Vec<String>> = Vec::with_capacity(640);
    let mut dev_fit_role_pairs: Vec<serde_json::Value> = Vec::with_capacity(640);
    let mut cell_counts = [[[0usize; 4]; 2]; 4]; // [family][direction][pairing]
    let mut row_index = 0usize;
    let mut rejected = 0usize;

    for (f_idx, slug) in FAMILY_ORDER.iter().enumerate() {
        let spec = all_specs[TRAIN_FAMILY_COUNT..]
            .iter()
            .find(|s| s.slug == *slug)
            .with_context(|| format!("held-out family spec missing: {slug}"))?;
        let cat_fam = catalog
            .families
            .iter()
            .find(|f| f.family_slug == *slug)
            .with_context(|| format!("catalog family missing: {slug}"))?;

        let pairings: [(&CatalogCandidate, &CatalogCandidate); 4] = [
            (&cat_fam.high_pole[0], &cat_fam.low_pole[0]),
            (&cat_fam.high_pole[0], &cat_fam.low_pole[1]),
            (&cat_fam.high_pole[1], &cat_fam.low_pole[0]),
            (&cat_fam.high_pole[1], &cat_fam.low_pole[1]),
        ];

        for candidate_ordinal in 0..CANDIDATE_BUDGET_PER_FAMILY {
            let done = cell_counts[f_idx]
                .iter()
                .all(|dir| dir.iter().all(|&c| c == NEIGHBORHOODS_PER_CELL));
            if done {
                break;
            }
            let dir_idx = (candidate_ordinal / 4) % 2; // 0 = high_to_low, 1 = low_to_high
            let pair_idx = candidate_ordinal % 4;
            if cell_counts[f_idx][dir_idx][pair_idx] == NEIGHBORHOODS_PER_CELL {
                continue;
            }

            let triplet = build_triplet(spec, PARTITION, candidate_ordinal, seed)?;
            let high_to_low = dir_idx == 0;
            let (anchor_idx, fact_idx, old_idx, new_idx, direction) = if high_to_low {
                (0, 1, 0, 1, "high_to_low")
            } else {
                (1, 0, 1, 0, "low_to_high")
            };

            let (high_cand, low_cand) = pairings[pair_idx];
            let cids = vec![
                high_cand.candidate_semantic_id.clone(),
                low_cand.candidate_semantic_id.clone(),
                cat_fam.fixed_other_roles[0].candidate_semantic_id.clone(),
                cat_fam.fixed_other_roles[1].candidate_semantic_id.clone(),
            ];
            ensure!(cids.iter().collect::<BTreeSet<_>>().len() == 4, "duplicate candidate ID in pairing");

            let anchor_target = target(&triplet, anchor_idx)?;
            let fact_target = target(&triplet, fact_idx)?;
            ensure!(winner(&anchor_target) == old_idx && winner(&fact_target) == new_idx, "role target invariant violated");

            let world_id = format!("world:{}", triplet.anchor_id);
            let root_id = format!("l1-dev-root:{}", triplet.anchor_id);

            let anchor_ep = &triplet.exact_episodes[anchor_idx];
            let fact_ep = &triplet.exact_episodes[fact_idx];
            let anchor_text = anchor_ep.renderings[0].text.as_str();
            let fact_text = fact_ep.renderings[0].text.as_str();
            let anchor_hash = sha256(anchor_text.as_bytes());
            let fact_hash = sha256(fact_text.as_bytes());
            ensure!(anchor_hash != fact_hash, "anchor and fact rendered identically");

            let anchor_sel = selector_hash(&triplet.anchor_id, spec.slug, "anchor", &cids);
            let fact_sel = selector_hash(&triplet.anchor_id, spec.slug, "fact", &cids);

            let mut cand_digests = IDENTITY_FIELDS
                .iter()
                .map(|f| ((*f).to_owned(), BTreeSet::<String>::new()))
                .collect::<BTreeMap<_, _>>();
            for (ep_id, r_hash, s_hash) in [
                (anchor_ep.episode_id.as_str(), anchor_hash.as_str(), anchor_sel.as_str()),
                (fact_ep.episode_id.as_str(), fact_hash.as_str(), fact_sel.as_str()),
            ] {
                for (field, val) in [
                    ("world_id", world_id.as_str()),
                    ("root_id", root_id.as_str()),
                    ("episode_id", ep_id),
                    ("full_rendered_input_hash", r_hash),
                    ("selector_input_hash", s_hash),
                ] {
                    cand_digests.get_mut(field).unwrap().insert(domain_digest(field, val));
                }
            }

            let mut collisions = identity_collisions(&external, &admitted, &cand_digests);
            if e1_denylist.contains(&sha256(triplet.anchor_id.as_bytes())) {
                collisions
                    .entry("e1_neighborhood_id".to_owned())
                    .or_default()
                    .insert(sha256(triplet.anchor_id.as_bytes()));
            }
            if !collisions.is_empty() {
                rejected += 1;
                write_jsonl(
                    &mut adm_writer,
                    &json!({
                        "family_slug": spec.slug,
                        "candidate_ordinal": candidate_ordinal,
                        "direction": direction,
                        "pairing_index": pair_idx,
                        "accepted": false,
                        "collisions": collisions.keys().collect::<Vec<_>>(),
                    }),
                )?;
                continue;
            }

            for (field, vals) in cand_digests {
                admitted.get_mut(&field).unwrap().extend(vals);
            }
            cell_counts[f_idx][dir_idx][pair_idx] += 1;
            let n_index = neighborhood_ids.len();
            neighborhood_ids.push(triplet.anchor_id.clone());
            candidate_semantic_ids_all.push(cids.clone());
            dev_fit_role_pairs.push(json!({
                "old_semantic_id": cids[old_idx],
                "new_semantic_id": cids[new_idx],
            }));

            write_jsonl(
                &mut adm_writer,
                &json!({
                    "neighborhood_index": n_index,
                    "neighborhood_id": triplet.anchor_id,
                    "family_slug": spec.slug,
                    "candidate_ordinal": candidate_ordinal,
                    "direction": direction,
                    "pairing_index": pair_idx,
                    "accepted": true,
                }),
            )?;

            for (view, ep_id, r_hash, text) in [
                ("anchor", anchor_ep.episode_id.as_str(), anchor_hash.as_str(), anchor_text),
                ("fact", fact_ep.episode_id.as_str(), fact_hash.as_str(), fact_text),
            ] {
                write_jsonl(
                    &mut texts_writer,
                    &TargetFreeTextRow {
                        row_index,
                        neighborhood_index: n_index,
                        neighborhood_id: &triplet.anchor_id,
                        family_slug: spec.slug,
                        direction,
                        pairing_index: pair_idx,
                        view,
                        episode_id: ep_id,
                        full_rendered_input_hash: r_hash,
                        text,
                    },
                )?;
                row_index += 1;
            }

            write_jsonl(
                &mut tgt_writer,
                &CustodyTargetRow {
                    neighborhood_index: n_index,
                    neighborhood_id: &triplet.anchor_id,
                    family_slug: spec.slug,
                    direction,
                    pairing_index: pair_idx,
                    candidate_semantic_ids: cids.clone(),
                    old_semantic_id: cids[old_idx].clone(),
                    new_semantic_id: cids[new_idx].clone(),
                    anchor_target,
                    fact_target,
                },
            )?;
        }

        ensure!(
            cell_counts[f_idx].iter().all(|d| d.iter().all(|&c| c == NEIGHBORHOODS_PER_CELL)),
            "FRESHNESS_NOT_EVALUABLE: candidate budget exhausted for {slug}"
        );
    }

    texts_writer.flush()?;
    texts_writer.get_ref().sync_all()?;
    cand_writer.flush()?;
    cand_writer.get_ref().sync_all()?;
    adm_writer.flush()?;
    adm_writer.get_ref().sync_all()?;
    tgt_writer.flush()?;
    tgt_writer.get_ref().sync_all()?;

    ensure!(neighborhood_ids.len() == 640 && row_index == 1280, "dev panel cardinality mismatch");

    let inf_path = dev_manifest_dir.join("dev-inference-manifest-v01.json");
    write_json(
        &inf_path,
        &json!({
            "schema": "jev-l1-stage-b-dev-inference-manifest-v01",
            "partition": PARTITION,
            "seed": seed,
            "neighborhood_count": 640,
            "view_count": 1280,
            "neighborhood_ids": neighborhood_ids,
            "candidate_semantic_ids": candidate_semantic_ids_all,
            "dev_fit_role_pairs": dev_fit_role_pairs,
        }),
    )?;

    let inf_sha = sha256(&fs::read(&inf_path)?);
    let texts_sha = sha256(&fs::read(dev_manifest_dir.join("dev-panel-texts-target-free-v01.jsonl"))?);
    let cands_sha = sha256(&fs::read(dev_manifest_dir.join("candidate-texts-v01.jsonl"))?);
    let adm_sha = sha256(&fs::read(dev_manifest_dir.join("candidate-admission-receipts-v01.jsonl"))?);
    let tgts_sha = sha256(&fs::read(custody_targets_dir.join("dev-panel-targets-v01.jsonl"))?);

    write_json(
        &dev_manifest_dir.join("dev-panel-seal-v01.json"),
        &json!({
            "schema": "jev-l1-stage-b-dev-panel-seal-v01",
            "status": "L1_DEV_PANEL_SEALED_TARGET_FREE",
            "partition": PARTITION,
            "seed": seed,
            "targets_present_in_dir": false,
            "neighborhood_count": 640,
            "view_count": 1280,
            "candidate_identities_count": 24,
            "candidate_rejections": rejected,
            "exclusion_set_sha256": excl_sha,
            "catalog_sha256": cat_sha,
            "inference_manifest_sha256": inf_sha,
            "texts_target_free_sha256": texts_sha,
            "candidate_texts_sha256": cands_sha,
            "admission_receipts_sha256": adm_sha,
        }),
    )?;

    write_json(
        &custody_targets_dir.join("dev-targets-seal-v01.json"),
        &json!({
            "schema": "jev-l1-stage-b-custody-targets-seal-v01",
            "status": "CUSTODY_TARGETS_SEALED_SEPARATELY",
            "partition": PARTITION,
            "neighborhood_count": 640,
            "target_join_path": custody_targets_dir.join("dev-panel-targets-v01.jsonl").to_string_lossy(),
            "target_join_sha256": tgts_sha,
            "dev_panel_inference_manifest_sha256": inf_sha,
        }),
    )?;

    Ok(())
}

fn target(triplet: &Triplet, index: usize) -> Result<Vec<f64>> {
    let gold = triplet.exact_episodes[index].gold_targets.first().context("missing choice target")?;
    match &gold.value {
        world::GoldValue::Choice { probabilities, .. } => {
            let mut vals = vec![0.0; 4];
            for p in probabilities {
                vals[p.value as usize] = p.probability;
            }
            ensure!((vals.iter().sum::<f64>() - 1.0).abs() <= 1e-12, "target sum != 1");
            Ok(vals)
        }
        _ => anyhow::bail!("non-choice target"),
    }
}

fn winner(values: &[f64]) -> usize {
    values.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).map(|(i, _)| i).unwrap_or(usize::MAX)
}

fn selector_hash(neighborhood: &str, family: &str, view: &str, candidates: &[String]) -> String {
    let payload = json!({
        "schema": "jev-l1-stage-b-dev-selector-v01",
        "partition": PARTITION,
        "neighborhood_id": neighborhood,
        "family_slug": family,
        "view": view,
        "candidate_order_sha256": sha256(candidates.join("\n").as_bytes())
    });
    sha256(&serde_json::to_vec(&payload).expect("selector serializes"))
}

fn sha256(bytes: &[u8]) -> String {
    let mut d = Sha256::new();
    d.update(bytes);
    let mut s = String::with_capacity(64);
    for b in d.finalize() {
        use std::fmt::Write as _;
        let _ = write!(s, "{b:02x}");
    }
    s
}

fn domain_digest(field: &str, value: &str) -> String {
    sha256(format!("jev-v08q-exclusion-v01:{field}:{value}").as_bytes())
}

fn identity_collisions(
    external: &BTreeMap<String, BTreeSet<String>>,
    admitted: &BTreeMap<String, BTreeSet<String>>,
    candidate: &BTreeMap<String, BTreeSet<String>>,
) -> BTreeMap<String, BTreeSet<String>> {
    let mut out = BTreeMap::<String, BTreeSet<String>>::new();
    for field in IDENTITY_FIELDS {
        for dig in candidate.get(field).unwrap() {
            if external.get(field).unwrap().contains(dig) || admitted.get(field).unwrap().contains(dig) {
                out.entry(field.to_owned()).or_default().insert(dig.clone());
            }
        }
    }
    out
}

fn write_jsonl<T: Serialize>(w: &mut BufWriter<File>, val: &T) -> Result<()> {
    serde_json::to_writer(&mut *w, val)?;
    w.write_all(b"\n")?;
    Ok(())
}

fn write_json(path: &Path, val: &serde_json::Value) -> Result<()> {
    let mut f = OpenOptions::new().write(true).create_new(true).open(path)?;
    serde_json::to_writer_pretty(&mut f, val)?;
    f.write_all(b"\n")?;
    f.sync_all()?;
    Ok(())
}

fn writer(path: PathBuf) -> Result<BufWriter<File>> {
    Ok(BufWriter::with_capacity(1 << 20, OpenOptions::new().write(true).create_new(true).open(path)?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn domain_digest_matches_r3_canonical_prefix() {
        assert_eq!(
            domain_digest("world_id", "w1"),
            sha256(b"jev-v08q-exclusion-v01:world_id:w1")
        );
    }

    #[test]
    fn default_seed_is_deterministic() {
        let s1 = default_seed_u64();
        let s2 = default_seed_u64();
        assert_eq!(s1, s2);
        assert_ne!(s1, 0);
    }
}
