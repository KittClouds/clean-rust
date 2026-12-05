"""Assemble IA05's developmental closeout from already locked evidence."""
from __future__ import annotations

import hashlib
import json
import shutil
from datetime import date
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
WORK = ROOT / "experiments/kestrel-phase-i-perception-slope-v01/IA05"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01/runs/IA05")
SCORING = HEAVY / "scoring"
OUT_MANIFEST = WORK / "IA05-SHA256-MANIFEST.json"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path: Path, value: dict) -> None:
    path.write_text(json.dumps(value, sort_keys=True, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def copy_verified(source: Path, target: Path) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists():
        if sha(target) != sha(source):
            raise RuntimeError(f"refusing to overwrite nonidentical closeout artifact: {target}")
        return
    shutil.copy2(source, target)
    if sha(source) != sha(target):
        raise RuntimeError(f"copy hash mismatch: {source}")


def f3(value: float) -> str:
    return f"{value:.3f}"


def main() -> None:
    contract_path = WORK / "IA05-EXECUTION-CONTRACT-V01.json"
    contract = read_json(contract_path)
    if contract.get("status") != "FROZEN_BEFORE_IA05_ORACLE_SCORING":
        raise RuntimeError("IA05 execution contract is not frozen")

    # Copy the compact, sealed analyses. Row-level predictions and 36 MB candidate scores remain in heavy custody.
    copies = {
        "IA05-D0-NATIVE-SCORES.json": SCORING / "D0_NATIVE/IA05-D0-NATIVE-FULL-DEV-SCORES.json",
        "IA05-D1-D3-SCORES.json": SCORING / "D1-D3/IA05-D1-D3-SCORES.json",
        "IA05-RECORD-SURVIVAL-ATLAS.json": SCORING / "D1-D3/IA05-RECORD-SURVIVAL-ATLAS.json",
        "IA05-D4-D6-SCORES.json": SCORING / "D4-D6/IA05-D4-D6-SCORES.json",
        "IA05-RECOVERY-REGRESSION-LEDGER.jsonl": SCORING / "D4-D6/IA05-D4-D6-RECOVERY-REGRESSION-LEDGER.jsonl",
        "IA05-EVIDENCE-RANKING-ATLAS.json": SCORING / "EVIDENCE-RANK/IA05-EVIDENCE-RANKING-ATLAS.json",
        "IA05-NATIVE-PARITY-RECEIPT.json": HEAVY / "native-parity/IA05-NATIVE-PARITY-RECEIPT.json",
        "IA05-INSTRUMENT-CONTROLS.json": HEAVY / "controls/IA05-INSTRUMENT-CONTROLS.json",
        "IA05-ORACLE-PREDICTION-MANIFEST.json": HEAVY / "oracle/D1-D3/IA05-ORACLE-PREDICTION-MANIFEST.json",
        "IA05-D4-D6-PREDICTION-MANIFEST.json": HEAVY / "oracle/D4-D6/IA05-D4-D6-PREDICTION-MANIFEST.json",
        "IA05-EVIDENCE-CANDIDATE-MANIFEST.json": HEAVY / "oracle/EVIDENCE-RANK/IA05-EVIDENCE-CANDIDATE-MANIFEST.json",
        "IA05-COMMON-INPUT-EQUIVALENCE.json": HEAVY / "oracle/COMMON-INPUT/IA05-COMMON-INPUT-EQUIVALENCE.json",
        "IA05-ROOT-CLUSTER-BOOTSTRAP-V02.json": SCORING / "IA05-ROOT-CLUSTER-BOOTSTRAP-V02.json"
    }
    for name, source in copies.items():
        if not source.is_file():
            raise FileNotFoundError(source)
        copy_verified(source, WORK / name)

    d0 = read_json(SCORING / "D0_NATIVE/IA05-D0-NATIVE-FULL-DEV-SCORES.json")
    d13 = read_json(SCORING / "D1-D3/IA05-D1-D3-SCORES.json")
    d46 = read_json(SCORING / "D4-D6/IA05-D4-D6-SCORES.json")
    parity = read_json(HEAVY / "native-parity/IA05-NATIVE-PARITY-RECEIPT.json")
    controls = read_json(HEAVY / "controls/IA05-INSTRUMENT-CONTROLS.json")
    oracle_manifest = read_json(HEAVY / "oracle/D1-D3/IA05-ORACLE-PREDICTION-MANIFEST.json")
    d46_manifest = read_json(HEAVY / "oracle/D4-D6/IA05-D4-D6-PREDICTION-MANIFEST.json")
    evidence_manifest = read_json(HEAVY / "oracle/EVIDENCE-RANK/IA05-EVIDENCE-CANDIDATE-MANIFEST.json")
    evidence = read_json(SCORING / "EVIDENCE-RANK/IA05-EVIDENCE-RANKING-ATLAS.json")
    common = read_json(HEAVY / "oracle/COMMON-INPUT/IA05-COMMON-INPUT-EQUIVALENCE.json")
    bootstrap = read_json(SCORING / "IA05-ROOT-CLUSTER-BOOTSTRAP-V02.json")

    if parity.get("all_six_runs_exact") is not True or sum(r.get("exact_row_parity", 0) for r in parity["runs"]) != 384:
        raise RuntimeError("native parity receipt does not establish all six 64-row matches")
    if controls["all_gold_ceiling"].get("complete_document_exact") != 64:
        raise RuntimeError("instrument all-gold assembly ceiling failed")
    if common.get("comparisons") != {"downstream_module_trace_exact": 64, "mention_representation_exact": 64,
            "node_representation_exact": 64, "semantic_records_exact": 64}:
        raise RuntimeError("common-input equivalence failed")
    if oracle_manifest.get("encoder_forward_passes") != 0 or oracle_manifest.get("optimizer_updates") != 0:
        raise RuntimeError("D1-D3 execution exceeded IA05 authority")
    if d46_manifest.get("encoder_forwards") != 0 or d46_manifest.get("optimizer_updates") != 0:
        raise RuntimeError("D4-D6 execution exceeded IA05 authority")
    if evidence_manifest.get("encoder_forwards") != 0 or evidence_manifest.get("optimizer_updates") != 0:
        raise RuntimeError("evidence ranking exceeded IA05 authority")
    if len(d13["record_survival_rows"]) != 640 * 4 * 3:
        raise RuntimeError("record survival row count differs from locked 3-seed/rung panel")
    if len(d46["transition_ledger"]) != 64 * len(d46["conditions"]):
        raise RuntimeError("D4-D6 transition ledger count differs from its panel")

    registry = {
        "schema": "kestrel.ia05.oracle-intervention-registry.v1", "development_only": True,
        "parent_contract_sha256": sha(contract_path),
        "population_units": {"full_dev_documents": 640, "source_roots": 160, "families": 8,
            "distinct_gold_mentions": 3620, "gold_records_per_seed": 1200,
            "continuity_documents": 64, "continuity_roots": 16, "continuity_gold_mentions": 360,
            "continuity_gold_records": 120, "model_seeds": [101, 202, 303]},
        "rungs": [
            {"id": "D0", "name": "native", "population": "640 DEV documents; P2 and IA04 V2; three matched seeds",
             "gold_upstream_supplied": [], "native_end_to_end_credit": True},
            {"id": "D1", "name": "gold boundaries", "population": "640 DEV documents; P2 parent; three seeds",
             "gold_upstream_supplied": ["mention boundaries"], "retained_learned": ["typing", "identity", "predicate", "roles", "fields", "attribution", "evidence"]},
            {"id": "D2", "name": "gold typed mentions", "population": "640 DEV documents; P2 parent; three seeds",
             "gold_upstream_supplied": ["mention boundaries", "entity types"], "retained_learned": ["identity", "predicate", "roles", "fields", "attribution", "evidence"]},
            {"id": "D3", "name": "gold resolved entity partition", "population": "640 DEV documents; P2 parent; three seeds",
             "gold_upstream_supplied": ["mention boundaries", "entity types", "resolved entity partition"],
             "retained_learned": ["unresolved-reference decision", "predicate", "roles", "fields", "attribution", "evidence"]},
            {"id": "D3U", "name": "gold unresolved candidate sets", "population": "640 DEV documents; P2 parent; three seeds",
             "gold_upstream_supplied": ["D3 inputs", "candidate clusters for unresolved references"],
             "retained_learned": ["predicate", "roles", "fields", "attribution", "evidence"]},
            {"id": "D4", "name": "gold unordered record anchor", "population": "64 documents; 16 continuity roots; seed 101",
             "gold_upstream_supplied": ["unordered resolved participant-node set", "predicate/record anchor"],
             "retained_learned": ["record kind", "multiplicity where not forced", "roles", "fields", "attribution", "evidence"],
             "compound_oracle": True, "forced_below_native_threshold": 43, "unmapped_unresolved": 4},
            {"id": "D5", "name": "gold roles", "population": "same 64-document continuity subset; seed 101",
             "gold_upstream_supplied": ["compatible record-anchor roles"], "one_to_one_matching": True},
            {"id": "D6", "name": "single-field substitution variants", "population": "same 64-document continuity subset; seed 101",
             "gold_upstream_supplied": ["one of polarity, modality, temporal state, temporal scope, attribution, evidence on D5"],
             "one_to_one_matching": True, "cumulative_base": "D4 anchors plus D5 roles; record-F1 change is not attributable to the single field alone"},
            {"id": "E-RANK", "name": "conditional evidence candidate ranking", "population": "64 documents; 16 roots; seed 101",
             "gold_upstream_supplied": ["unordered D4 record anchor and predicate/slot alignment"],
             "gold_evidence_coordinates_used_for_scoring": False, "candidate_rows": 184769}
        ],
        "scoring_boundary": "All oracle rungs are diagnostic; only D0 is native capability evidence. No qualification or deployment authority is conferred."
    }
    write_json(WORK / "IA05-ORACLE-INTERVENTION-REGISTRY.json", registry)

    hist = {
        "schema": "kestrel.ia05.parent-identity-receipt.v1", "verified_on": "2026-12-03",
        "verification_kind": "local recomputation compared with supplied trusted parent identities",
        "identities": [
            {"artifact": "IA04-RESULTS-AND-COMPARISON-V03.json", "expected_sha256": "6e23ced5a3c264ff67f413f71f22be58be9ad72eef2825b48bed22ea8ce2035c",
             "actual_sha256": sha(ROOT / "experiments/kestrel-phase-i-perception-slope-v01/IA04/IA04-RESULTS-AND-COMPARISON-V03.json"), "status": "matched"},
            {"artifact": "IA04-CANDIDATE-SELECTION-ATLAS-V02.json", "expected_sha256": "ba9086e2be2d20e450403f56f906d5eb8dcd33fd23a2c56a2365b2cc09c0ad88",
            "actual_sha256": sha(ROOT / "experiments/kestrel-phase-i-perception-slope-v01/IA04/IA04-CANDIDATE-SELECTION-ATLAS-V02.json"), "status": "matched"},
            {"artifact": "IA02-IA04-SHA256-MANIFEST-V04.json", "expected_sha256": "5f80b86e30766e1952c6465e1fe9397e087617e09e198cd905e3e694c70c74c4",
            "actual_sha256": sha(ROOT / "experiments/kestrel-phase-i-perception-slope-v01/IA02-IA04-SHA256-MANIFEST-V04.json"), "status": "matched"},
            {"artifact": "Phase A feature cache", "expected_sha256": "719cb7e4a76deecb6eff2044eb2f50ec1edbbbfa05a49ff813aa04e7beb409d8",
             "actual_sha256": sha(ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13/pilot/features/pretrained/features.f32.npy"), "status": "matched"}
        ],
        "encoder_revision": "f821af159246ab4ac84669d42533281366bc55ab",
        "limitations": ["Hash agreement verifies bytes against the supplied trusted identities; it does not independently replay every parent manifest entry or checkpoint."]
    }
    if any(x["status"] != "matched" or x["expected_sha256"] != x["actual_sha256"] for x in hist["identities"]):
        raise RuntimeError("a parent artifact did not match its trusted identity")
    write_json(WORK / "IA05-HISTORICAL-IDENTITY-RECEIPT.json", hist)

    # Detailed component reports are intentionally bounded and keep diagnostics distinct from native performance.
    binding = """# IA05 binding and predicate anatomy

## Population and native starting point

The primary panel contains 640 DEV documents from 160 counterfactual roots and eight families, with 3,620 distinct gold mentions and 1,200 gold semantic records per seed evaluation. Seeds 101, 202, and 303 are repeated views of those same roots, not independent samples.

On native IA04 V2, directed-relation F1 by seed was 0.083, 0.083, and 0.087; event F1 was 0.013, 0.019, and 0.023; complete-record F1 was 0.0059, 0.0066, and 0.0045. Symmetric and reciprocal relation recovery remained zero. Complete-document exactness was 0/640, 6/640, and 2/640; complete-root exactness was zero in all three seeds. The boundary-verifier gain in mentions did not remove downstream loss.

## Controlled upstream ladder

With gold boundaries (D1), exact boundary F1 was 1.0, but predicted type accuracy remained 94.6–95.0%. Exact complete-record F1 was 0.039–0.065, with 1,147–4,323 false record emissions across seeds. Supplying gold types (D2) changed every mention type to correct, yet D1 and D2 produced byte-equivalent semantic-record lists for all 640 documents in each seed. The decoder's node representation and relation heads do not consume mention type in this path; improving type alone therefore did not repair records.

Supplying the gold resolved entity partition (D3/D3U) was the largest upstream change. Across seeds, directed-relation F1 rose to 0.638–0.709 and event F1 to 0.697–0.761. Complete-record F1 rose to 0.082, 0.173, and 0.180; exact documents were 21, 58, and 59 of 640. False record emissions nevertheless remained 852, 821, and 966. D3 and D3U record payloads were identical in 1,917 of 1,920 comparisons; D3U's unresolved candidate sets changed only three documents in seed 202. This indicates little measured use of those sets in the current record decoder, not that unresolved identity is generally irrelevant.

Root-cluster bootstrap intervals use 5,000 paired draws and are reported per seed. The D0→D3U complete-record F1 changes were +0.079 [0.060, 0.098], +0.169 [0.133, 0.208], and +0.180 [0.144, 0.218]. These are developmental intervals on repeatedly inspected DEV, not qualification intervals. Exact-root intervals are coarse because the rates are near zero.

## Candidate and role mechanism

The source map shows relation candidates are combinations of one to four entity nodes in a deterministic order, not all operand permutations. Predicate scores are thresholded at 0.5; one or two records are then expanded and capped. Each tuple member receives an independent role argmax conditioned on tuple slot. The decoder does not enforce distinct roles, so structurally incompatible role assignments can survive. This makes identity quality, candidate tuple availability, predicate admission, and role binding separate failure seams.

On the small 64-document continuity panel, D4 supplied unordered resolved-participant sets and predicate anchors for 116/120 gold records; 43 valid anchors were below the native threshold and forced through, and four unresolved records could not be mapped. Because D4 is a compound anchor oracle, it is not an isolated predicate test. D5 substituted roles for compatible records and raised role accuracy from 235/256 (91.8%) to 256/256 by construction. Record F1 remained 0.140 with 119 false emissions, so correct roles do not solve record existence, fields, evidence, or overgeneration.

The all-gold instrument ceiling produced exact documents on 64/64 continuity cases. Deliberate merge, split, wrong-role, extra-mention, and wrong-evidence perturbations reduced the expected metrics; identity renaming and no-op hooks preserved them. These controls validate scoring sensitivity and deterministic assembly, not model ability.

## Family boundaries

Native IA04 mention F1 was strongest in B3 (about 0.79–0.81) and weakest in B4 (about 0.31–0.40). B4 coreference B³ F1 was only about 0.38–0.50, while B2 was generally stronger. With D3U, B2/B3 often recovered relation/event structure; B4 remained variable, while B5 and B8 frequently had near-zero complete-record F1 despite some strong directed-relation scores. A universal single bottleneck is not supported.
"""
    (WORK / "IA05-BINDING-ANATOMY.md").write_text(binding, encoding="utf-8")

    attribution = """# IA05 attribution and evidence anatomy

## Attribution and fields

The D4–D6 panel contains 64 documents, 16 roots, 120 gold records, and four unresolved-participant records. Only 116 records have fully resolved participant anchors. D4 is compound: it supplies unordered participant-node sets and predicate anchors; 43 anchors below the native predicate threshold are forced through, and four unresolved anchors are unmapped.

Among the D4 anchored outputs, field accuracy was 94/120 (78.3%) for attribution entity, 108/120 (90.0%) for attribution/source kind, 110/120 (91.7%) for directionality, 106/120 (88.3%) for polarity, 111/120 (92.5%) for modality, 95/120 (79.2%) for temporal state, and 112/120 (93.3%) for temporal scope. Role accuracy was 235/256 (91.8%). D5 gold role substitution makes role accuracy 256/256. These are conditional scores under supplied record anchors, not native rates over all gold obligations.

Each D6 field file starts from D5, then substitutes one field for compatible one-to-one anchors. D6 attribution produced 30 correct records, 107 false emissions, and 90 misses; D6 evidence produced 55 correct records, 82 false emissions, and 65 misses. D6 polarity produced 20/120 correct records; modality, temporal-state, and temporal-scope variants each produced 18/120. Since D6 inherits both D4 anchors and D5 roles, record-F1 changes cannot be credited to the substituted field alone. Field accuracies after substitution are 120/120 for the substituted field by construction.

## Evidence candidate ranking

The frozen decoder did not retain complete evidence ranks, so an additional, separately locked conditional ranking probe used the 64-document continuity subset, seed 101, and D4-style record anchoring. Gold evidence coordinates were withheld from candidate scoring. It enumerated 184,769 candidate spans for 116/120 anchorable records; all accepted exact or normalized evidence alternatives were present, and no slot overflow occurred. There were 136 gold span obligations and 116 accepted alternatives.

At least one accepted alternative appeared in the top 1 / 3 / 5 / 10 for 42 / 67 / 78 / 93 of 116 records. The frozen decoder's native top-count set was accepted for 41/116; predicted evidence count matched a gold alternative on 114/116. Thus candidate coverage was complete in this conditional probe, while ranking and association remain limiting. This does not isolate evidence ranking under native record selection: record anchoring is supplied, and the evidence panel is small and previously inspected.

## Interpretation

Attribution resolution and evidence ranking are plausible specialized development routes. The current evidence supports candidate availability more strongly than reliable record-to-evidence selection. Four unresolved participants remain a small but explicit population; the historical continuity subset must not be treated as representative of all unresolved cases.
"""
    (WORK / "IA05-ATTRIBUTION-ANATOMY.md").write_text(attribution, encoding="utf-8")

    consumption = """# IA05 computational-consumption consistency

## Source-grounded interfaces

The source map and stored/consumed/exported ledger trace the path from cached token states through span scoring, candidate admission, identity clustering, tuple enumeration, predicate admission, multiplicity, role and field heads, attribution pointer, evidence rank, and record assembly.

- Mention confidence and entity-type outputs are stored/exported but are not consumed by `decode_records` in the tested decoder path.
- Mention and entity representations, candidate ordering, tuple positions, predicate score, role-slot index, and node order are consumed.
- Candidate caps can remove candidates before downstream processing. Tuple candidates are combinations in node order; directed orientation is left to role heads.
- Role predictions are independent per tuple member and have no global uniqueness constraint.
- Evidence candidates are scored per record and top-count evidence is selected; the output confidence remains the predicate score alone.
- The record confidence is not calibrated as complete-record correctness. On native DEV, mention Brier scores were 0.135–0.183 for P2 and 0.140–0.155 for IA04, while record-confidence Brier scores were 0.743–0.796 and ECE 0.844–0.879.

## Controlled consumption evidence

P2 and IA04 V2 share the same seed-matched parent checkpoint; the added IA04 verifier changes mention admission only. On 64 common-input documents, all shared parent tensors matched. Gold mention representations, entity-node representations and order, per-call hashes/shapes for downstream neural modules, and assembled semantic records matched exactly 64/64. This establishes downstream equivalence under the supplied common input, not equivalence of native predictions or general performance.

D1/D2 changed the mention-type fields but their semantic-record payloads were exactly identical on 640/640 documents for each seed, consistent with the type field not being consumed by the downstream decoder. D3/D3U changed record payloads on only 3/1,920 rows; unresolved candidate sets have little demonstrated downstream effect under these inputs. The full all-gold ceiling assembled exact outputs on 64/64, so no assembly defect was observed with complete valid input fields.

## What remains unresolved

The tests do not establish whether a neural record operator should consume types or unresolved sets; they establish the current code path's behavior. They also do not fully separate predicate acquisition from candidate enumeration, record multiplicity, and caps, because the available D4 anchor seam combines predicate and unordered operands. Field acquisition and final record matching interact; cumulative oracle improvements are not additive causal contributions.
"""
    (WORK / "IA05-CONSUMPTION-CONSISTENCY-REPORT.md").write_text(consumption, encoding="utf-8")

    dev_route = """# IA05 developmental route decision

**Disposition:** Continue with a focused Route I identity/addressing investigation, with Route E evidence selection as the next complementary route. Do not start either route automatically from this report.

## Why Route I is first

On all 640 DEV documents, supplying gold mention boundaries and then gold types left record payloads unchanged, while supplying the correct entity partition raised directed relation and event F1 substantially and increased complete-record F1 across all seeds. The common-input parity test shows P2 and IA04 share their downstream behavior once the same upstream content is supplied. The primary unresolved loss is therefore concentrated at native identity/addressing and candidate formation, before later field decisions.

The next smallest informative comparison should freeze native mention candidates and compare the current pairwise-union identity interface against a controlled identity candidate-set/partition interface on root-disjoint TRAIN-side validation and calibration roots, stratified by family and same-type entity competition. Keep decoder weights and record scoring fixed; include merge/split and unresolved-reference controls; report candidate availability, partition metrics, downstream records, false emissions, and root-level paired deltas. It should not train directly on DEV targets. Any new fit requires its own scoped authorization; IA05's remaining 500 updates remain untouched.

## Route E follow-up

Conditional evidence candidates were fully enumerated for 116/116 anchored records, yet the accepted alternative reached the top 1 for only 42/116, and the native top-count set was accepted for 41/116. After D4 and D5, substituting evidence improved exact record recovery to 55/120 but left 82 false emissions and 65 misses. A small evidence ranker is justified after record identity and anchor semantics are stabilized; it must preserve record-instance association and compare against the current selector on the same root-disjoint development split.

## Routes not selected first

- Route P: mention performance is imperfect and B1/B4 are weaker, but D1/D2 show that mention boundaries/types alone do not explain the downstream gap.
- Route R/B: predicate and role machinery is useful when gold identities/anchors are supplied, but the available D4 seam is compound; further predicate-versus-tuple localization should follow the identity comparison.
- Route C: the all-gold assembly ceiling and exact common-input parity found no current deterministic assembly defect.
- Route L: this expedition used cached features only; no evidence here demonstrates inaccessible information in the frozen representations.

All findings remain developmental on repeatedly inspected DEV. No optimizer updates, new encoder forwards, qualification, or production promotion are authorized.
"""
    (WORK / "IA05-DEVELOPMENTAL-ROUTE-DECISION.md").write_text(dev_route, encoding="utf-8")

    d1d3_times = {seed: row["elapsed_seconds"] for seed, row in oracle_manifest["systems"].items()}
    resource = {"schema": "kestrel.ia05.resource-report.v1", "date": str(date(2026, 12, 3)),
        "development_only": True, "device": "RTX 3080; deterministic FP32; TF32 disabled",
        "encoder_revision": "f821af159246ab4ac84669d42533281366bc55ab", "encoder_forward_passes": 0,
        "optimizer_updates": 0, "backbone_updates": 0,
        "cached_feature_identity": oracle_manifest["feature_cache_sha256"],
        "native_parity": {"six_runs": 6, "documents_per_run": 64, "median_ms": [r["latency_ms_median"] for r in parity["runs"]],
            "p95_ms": [r["latency_ms_p95"] for r in parity["runs"]],
            "peak_cuda_bytes_max": max(r["peak_cuda_memory_bytes"] for r in parity["runs"])},
        "D1_D3_full_DEV": {"documents_per_rung_seed": 640, "seeds": d1d3_times,
            "total_wall_seconds": round(sum(d1d3_times.values()), 3),
            "peak_cuda_bytes_by_seed": {seed: row["peak_cuda_memory_bytes"] for seed, row in oracle_manifest["systems"].items()}},
        "D4_D6_continuity_subset": {"documents": d46_manifest["documents"], "roots": d46_manifest["roots"],
            "elapsed_seconds": d46_manifest["elapsed_seconds"], "peak_cuda_bytes": d46_manifest["peak_cuda_memory_bytes"]},
        "evidence_rank_probe": {"documents": evidence_manifest["population"]["documents"],
            "roots": evidence_manifest["population"]["roots"], "candidate_rows": evidence_manifest["counters"]["candidate_rows"],
            "elapsed_seconds": evidence_manifest["elapsed_seconds"], "peak_cuda_bytes": evidence_manifest["peak_cuda_memory_bytes"]},
        "common_input_equivalence": common["runtime"],
        "bootstrap": {"root_resamples": bootstrap["replicates"], "comparisons": len(bootstrap["comparisons"])},
        "not_measured_or_separately_logged": ["CPU time", "host RAM peak for all scripts", "end-to-end production latency"],
        "interpretation": "These are analysis/inference costs only; no training or encoder execution occurred."
    }
    write_json(WORK / "IA05-RESOURCE-REPORT.json", resource)

    handoff = """# KESTREL IA05 Scientist Handoff

**Expedition:** IA05-SEMANTIC-COMPUTATIONAL-ANATOMY-V01  
**Date:** 2026-12-03  
**Status:** Developmental closeout; no qualification or promotion

## Finding

IA05 materially localizes losses between the perception subsystem and complete semantic records. Native mention perception and coreference are substantially stronger than records, while the current downstream machinery can use relational information once entity identity and candidate anchors are supplied. The strongest tested full-population intervention was gold entity partitioning; the strongest small-subset evidence intervention was gold evidence on top of gold anchors and roles. Neither constitutes native capability.

## Native results

The full DEV set is 640 documents / 160 roots / eight families / 3,620 distinct mentions / 1,200 gold records per seed. The same panel was repeated for seeds 101, 202, and 303.

| System | Seed | Mention F1 | Coref B³ | Directed | Event | Complete-record F1 | Exact docs |
|---|---:|---:|---:|---:|---:|---:|---:|
| P2 | 101 | 0.606 | 0.907 | 0.034 | 0.005 | 0.0034 | 0/640 |
| P2 | 202 | 0.553 | 0.850 | 0.043 | 0.014 | 0.0037 | 3/640 |
| P2 | 303 | 0.534 | 0.850 | 0.076 | 0.000 | 0.0000 | 0/640 |
| IA04 V2 | 101 | 0.614 | 0.903 | 0.083 | 0.013 | 0.0059 | 0/640 |
| IA04 V2 | 202 | 0.597 | 0.891 | 0.083 | 0.019 | 0.0066 | 6/640 |
| IA04 V2 | 303 | 0.604 | 0.904 | 0.087 | 0.023 | 0.0045 | 2/640 |

Both systems had zero symmetric or reciprocal relation recovery. IA04's mention-boundary improvement did not produce complete roots; exact roots were 0/160 for every seed. The record-confidence head is not calibrated for full-record correctness: record Brier scores were 0.74–0.80 and ECE 0.84–0.88.

## Where the computation breaks

Source inspection traces deterministic span construction, admission and caps; pairwise identity decisions and union-find; ordered node-combination candidates; predicate thresholding and record caps; independent per-slot role argmax; independent record-field heads; attribution pointer; top-count evidence ranking; and final assembly. Mention confidence and entity-type output are not consumed in the current record decoder. Tuple role slots depend on node order, and no global constraint requires distinct participant roles.

Native reproduction matched all six locked P2/IA04 predictions exactly on the 64-document, 16-root continuity subset. Scorer controls passed: all-gold inputs yielded exact documents 64/64, identity renaming and no-op controls were invariant, and deliberate merge/split/role/evidence perturbations changed the expected metrics.

On all 640 DEV documents, gold boundaries (D1) produced perfect boundaries but left learned type accuracy at 94.6–95.0%; gold types (D2) did not change semantic-record payloads on any of the 1,920 D1/D2 document-seed pairs. D1/D2 complete-record F1 remained 0.039–0.065, with up to 4,323 false emissions. Gold resolved identity (D3/D3U) raised directed F1 to 0.638–0.709, event F1 to 0.697–0.761, and record F1 to 0.082–0.180, yet still emitted 821–966 false records per seed and reached only 21–59 exact documents of 640. Correct identity/addressing is the primary broad developmental lever; it is not sufficient by itself.

The common-input comparison then held upstream inputs fixed: P2 and IA04 V2 had bit-identical shared parent tensors and exact mention representations, entity-node representations/order, downstream module-output traces, and assembled records on 64/64 documents. This localizes their native differences to the mention-selection interface on this panel, not their downstream record machinery.

On the smaller continuity panel, D4 supplied unordered record anchors for 116/120 gold records; 43 anchors were below the native predicate threshold and four unresolved cases were unmappable. D5 gold roles made role accuracy 256/256, but complete-record F1 was 0.140 with 119 false emissions. D6 variants inherited D4+D5, so their record changes cannot be attributed to the single field alone. Gold evidence on that cumulative base yielded 55 correct records, 82 false emissions, 65 misses, and 15/64 exact documents.

The conditional evidence-ranking probe enumerated 184,769 candidates and contained an accepted alternative for all 116/116 anchorable records. The native top-count set was acceptable for only 41/116; an accepted alternative was in the top-1 for 42/116 and top-10 for 93/116. This indicates ranking/association difficulty under supplied anchors, not missing evidence candidates in that probe.

## Mechanisms, negatives, and architecture alternatives

- **Recovered:** IA04 V2's boundary verifier improved the retained perception candidate relative to P2 in its prior three-seed development comparison; native IA05 confirms exact parity and better mention F1 on two/three seeds, with higher relation/event F1 but still tiny complete-record recovery.
- **Identity lever:** Gold partitioning caused the largest full-DEV oracle change. This is a diagnostic upper bound, not evidence the native system can acquire the partition.
- **Type non-consumption:** Gold types did not change the existing record output. If type should condition predicates in future, that would be a new computational mechanism, not a threshold repair.
- **Evidence opportunity:** Candidate coverage is strong when record anchors are supplied; learned rank/association is weak. Keep this separate from native record selection.
- **Negative:** Symmetric/reciprocal native relations stayed at zero; strict counterfactual-root completeness stayed near zero; full gold upstream still did not remove false emissions.
- **Assembly:** Complete valid inputs assembled correctly on the instrument control. No deterministic assembly defect was found.

## Route and qualification

Prioritize a focused identity/addressing comparison on root-disjoint TRAIN-side validation/calibration, holding mention candidates and downstream record weights fixed. Stratify by family and same-type competition; preserve merge/split and unresolved controls; score downstream records and false emissions. Do not train on DEV targets. Follow with a small evidence ranker only after record anchors and instance association are stabilized. The current data do not justify a new encoder forward, backbone change, or using the remaining 500 updates without a new scoped decision.

The proposed versioned candidate interface is in `IA05-SEMANTIC-PERCEPTION-CANDIDATE-INTERFACE-V01.json`; it keeps occurrence IDs and UTF-8 offsets distinct from entity identities, separates raw existence and conditional-type scores, records admission policy, and retains competing boundary/link hypotheses. Scores are explicitly not probabilities unless calibrated.

All results are developmental on previously inspected DEV. QUAL/protected evaluation, training, new encoder forwards, promotion, and production are out of scope. A proposed metadata-only evidence registration is being completed through the authorized Worker route under run key `research:run:kestrel-phase-i-perception-slope-v01:ia05-semantic-computational-anatomy-closeout-20261203:a001`; registration does not verify, promote, or authorize these results.
"""
    (WORK / "IA05-SCIENTIST-HANDOFF.md").write_text(handoff, encoding="utf-8")

    # Full local inventory; each heavy artifact has an absolute path, size, and content hash.
    local_files = sorted(p for p in WORK.rglob("*") if p.is_file() and p != OUT_MANIFEST)
    manifest = {"schema": "kestrel.ia05.sha256-manifest.v1", "date": "2026-12-03",
        "status": "developmental_evidence_manifest", "self_hash_excluded": True,
        "local_artifacts": [{"path": str(p.relative_to(ROOT)), "bytes": p.stat().st_size, "sha256": sha(p)} for p in local_files],
        "heavy_artifacts": []}
    heavy_sources = [HEAVY / "scoring/D0_NATIVE/IA05-D0-NATIVE-FULL-DEV-SCORES.json",
        HEAVY / "scoring/D1-D3/IA05-D1-D3-SCORES.json", HEAVY / "scoring/D1-D3/IA05-RECORD-SURVIVAL-ATLAS.json",
        HEAVY / "oracle/D1-D3/IA05-ORACLE-PREDICTION-MANIFEST.json", HEAVY / "oracle/D4-D6/IA05-D4-D6-PREDICTION-MANIFEST.json",
        HEAVY / "oracle/EVIDENCE-RANK/IA05-EVIDENCE-CANDIDATE-MANIFEST.json",
        HEAVY / "oracle/EVIDENCE-RANK/IA05-EVIDENCE-CANDIDATE-SCORES.jsonl",
        HEAVY / "oracle/COMMON-INPUT/IA05-COMMON-INPUT-EQUIVALENCE.json",
        HEAVY / "scoring/IA05-ROOT-CLUSTER-BOOTSTRAP-V02.json"]
    for path in heavy_sources:
        manifest["heavy_artifacts"].append({"path": str(path), "bytes": path.stat().st_size, "sha256": sha(path),
            "retention": "primary output remains in the dedicated heavy-artifact directory"})
    write_json(OUT_MANIFEST, manifest)
    print(json.dumps({"workspace": str(WORK), "local_file_count": len(local_files),
        "manifest_sha256": sha(OUT_MANIFEST), "d0_seed_count": 6,
        "d1_d3_prediction_rows": len(d13["record_survival_rows"]),
        "d4_d6_rows": len(d46["transition_ledger"]), "evidence_records": evidence["overall"]["anchored_gold_records"],
        "common_input_exact": common["comparisons"], "bootstrap_comparisons": len(bootstrap["comparisons"])}, sort_keys=True))


if __name__ == "__main__":
    main()
