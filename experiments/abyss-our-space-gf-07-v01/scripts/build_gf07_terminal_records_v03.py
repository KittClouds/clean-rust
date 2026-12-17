#!/usr/bin/env python3
"""Assemble GF-07's bounded audit, organ-bank, and handoff records."""
from __future__ import annotations

import hashlib
import json
import pathlib
import shutil

ROOT = pathlib.Path(__file__).resolve().parents[1]
REPORTS = ROOT / "reports"
RESULTS = ROOT / "results"
GF06 = ROOT.parent / "abyss-our-space-gf-06-v01"
GF04 = ROOT.parent / "abyss-our-space-gf-04-v01"


def read_json(path: pathlib.Path):
    return json.loads(path.read_bytes())


def write_json(name: str, value) -> None:
    (RESULTS / name).write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8", newline="\n")


def write_md(name: str, text: str) -> None:
    (REPORTS / name).write_text(text.strip() + "\n", encoding="utf-8", newline="\n")


def sha(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    REPORTS.mkdir(exist_ok=True)
    RESULTS.mkdir(exist_ok=True)
    pins_path = ROOT / "SOURCE-PINS-GF07-V01.json"
    shutil.copyfile(pins_path, RESULTS / "GF07-SOURCE-PINS-V01.json")
    pins = read_json(pins_path)
    census = read_json(RESULTS / "GF07-CAMPAIGN-CENSUS-V01.json")
    custody = read_json(RESULTS / "GF07-ARTIFACT-CUSTODY-MATRIX-V01.json")
    gf04 = read_json(RESULTS / "GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V02.json")
    gf06 = read_json(RESULTS / "GF07-GF06-NATIVE-REPLAY-VERIFICATION-V01.json")
    math_replay = read_json(RESULTS / "GF07-RECOVERED-MATH-REPLAY-RECEIPT-V02.json")
    fresh = read_json(RESULTS / "GF07-FRESH-GF06-CONTROL-RECEIPT-V06.json")
    manifest_check = read_json(RESULTS / "GF07-GF06-SOURCE-MANIFEST-VERIFICATION-V01.json")

    doc = """# GF-07 GF-04 documentary audit · V01

## Reconciled contract and evidence

GF-04's frozen V03 evidence contract binds source identity, generation, units, query, arithmetic, permitted distance path, full population coverage, deterministic tie handling and delivered evidence. The historical synthetic review reports 28 fixtures (n through 16,384, d through 64), 56 top-10 sets, 168 block certificates, 135,274,496 interval-containment checks and zero reported invalid deliveries. Its original economics identify direct exact scan as the winner on the frozen workload.

The historical V02 verifier covered raw scores and bitplane blocks but did not execute compatible live bound intersections. V03 added 151,424 intersections with source/generation/unit/score-contract equality checks. This audit therefore treats V03 as the operative receipt and records V02's narrower coverage; it does not broaden the claim.

## Corrected execution lineage

- `replay_gf04_verifier.py` V01 failed before starting the verifier because its relative import path omitted `experiments`; the captured stderr is preserved.
- `replay_gf04_verifier_v02.py` imported the original verifier unchanged, copied 28 input fixtures byte-for-byte (15,701,504 bytes of bitplanes), and redirected outputs to the isolated GF-07 results directory.
- The replayed receipt SHA-256 equals the historical receipt: `9d78cb6422642f8772eba18e84bdab0c035be7d32f9099f97d75eb7d9729db2b`.
- Replay: 151,424 objects/compatible intersections, 56 top-k queries, 168 block certificates, 135,274,496 interval checks, zero mismatches and zero invalid/mismatched evidence deliveries. Elapsed verifier time was 46.895 s; process-tree peak was about 196.5 MB.

## Disposition

The V03 synthetic receipt is reproduced exactly. The verifier uses separate NumPy int64 score calculation, Python arbitrary-precision bound/ranking checks and an independent packed-bit decoder. The upstream producers remain shared artifacts under audit; this replay does not establish upstream encoder independence, physical I/O savings, cold-cache performance, archive completeness or production qualification. Qualification remains HOLD.
"""
    write_md("GF07-GF04-DOCUMENTARY-AUDIT-V01.md", doc)

    pred = """# GF-07 predecessor reconciliation · V01

| Lineage | What survives this audit | What remains outside the audited claim |
|---|---|---|
| GF-00/01 | Historical handoff reports 22 passing Rust tests; BFS/closure parity on 1,424 pairs; 5 exact-number oracle checks; GF-00 census of 60 objects and 530 typed relations. GF-01 run identity and metadata-only registration/readback are retained. | No fresh replay of the whole GF-01 suite; real ORRÆNIX archive census incomplete; malformed/interrupted fixture load untested at that time. |
| GF-02 | Exact current supplemental review and local Structural Atlas were reconciled; H-II ledger retains scoped topology, fragmentation, forest sensitivity, witness and lifecycle economics. | The exact revision string requested by the GF-07 owner pin was rejected by R02. The visible current revision is supplemental only; no silent substitution. No full native replay. |
| GF-03 | Scientist review, geometric atlas, 27-fixture summary, metric/landmark/ordinal/curvature controls and the 108-vs-81 denominator distinction are preserved. | H-III statements were not canonically enumerated in the pinned mathematical amendment; 81 independent comparisons do not cover all 108 native outputs. No full native replay or matched universal curvature economics. |
| GF-04 | V03 documentary reconciliation closed the live-intersection gap. Unchanged independent verifier replay reproduced its complete historical receipt byte-for-byte with zero reported mismatches. | Synthetic scope only; upstream producers, actual physical I/O, cold cache, arbitrary input encoders and archive access remain unqualified. |
| GF-05 | Corrected `a005` lineage, 80 tests, 288 edits, 7,962,624 reachability/distance decisions, 2,304 witnesses and 144 rankings remain as historical evidence. | Reserve exhaustion/refill, physical I/O, OS/power crash, complete GC, real ACL/TOCTOU and production disclosure were not established. No full native replay. |
| GF-05R | 48 configurations, 12 races and 6 interrupted stages provide bounded finite/process evidence; M=34 has 13 boundary raises/0 refills on its stress trace; M=10 refills 22 times. | Not arbitrary schedules, OS crash/power loss, full reclamation, or production ACL/disclosure safety. No full native replay. |
| GF-06 | All 1,172 manifest entries (280,309,358 bytes) hash-match; release binary replays all 90 receipts with identical full consumer outputs; original independent Python verifier reports zero mismatches; recovered original math controls replay canonically 4/4; fresh GF-07 controls independently verify 6/6 strategy outputs. | No concurrency/durability/archive/production qualification. Common-factor timing is not stable across historical and fresh same-host evidence. No full Dynamic Eye. |

## Integrity and custody

The bounded local census covers 3,688 files / 3,394,938,144 bytes across seven local workspaces, GF-00/01 through GF-06 including GF-05R. GF-07 rehashed all 3,688 entries, found no missing path or census-size change, and compared all 1,172 GF-06 entries with zero source-manifest mismatches. For the other predecessor files, this current hashing proves local byte identity at audit time, not identity to an unrecorded historical baseline.

The recovered GF-06 ZIP container was not supplied; all eight contained control files and their recovery manifest were individually supplied and digest-verified. Earlier GF-02/03/04/05 scratch originals remain unavailable to this engineering workspace; bounded R02 searches were partial and do not prove nonexistence.
"""
    write_md("GF07-PREDECESSOR-RECONCILIATION-V01.md", pred)

    plan = """# GF-07 independent verification plan · V01

## Evidence classes

1. **Document review and exact source pinning:** 44 exact requested/current Notebook records were full interval-read; one GF-02 owner-requested revision was rejected and remains unresolved; a different visible current revision is supplemental. The GF-06 publication index and all 17 indexed records were inspected and full-read.
2. **Artifact integrity:** local campaign census hashes 3,688 files; all 1,172 GF-06 frozen manifest entries match. Eight recovered original GF-06 controls match supplied hashes.
3. **Historical replay:** unchanged GF-04 V03 Python verifier, unchanged GF-06 release binary and copied original GF-06 Python verifier; compare outputs/receipts with frozen historical artifacts.
4. **Fresh audit control:** two newly generated 14-node / 12-edge DEV DAG populations with distinct source IDs, seeds, generation and fixture SHA; exercise direct exact, shared acquisition, factor admission and fail-closed factor fallback. Independently recompute each consumer's typed/visible BFS, i128 integer scores, score/ID total order, shortest witness and query digest in Python.

Historical replay is regression evidence, not fresh generalization. Fresh GF-06 controls are tiny synthetic checks, not a new scale claim.

## Coverage matrix

| Family | Direct audit action | Independent comparator | Result / limit |
|---|---|---|---|
| GF-01 reference | Pin/source inspection and historical handoff reconciliation | Existing closure/Python oracle report | 1,424 pairs and 5 number checks reported; no full replay. |
| GF-02 structural | Source/review/atlas inspection; hypothesis and resource boundary audit | Historical independent receipts in the review | No new native replay; exact owner revision unavailable. |
| GF-03 geometric | Source/review/atlas inspection; denominator and contract reconciliation | Historical Python checks and narrower top-k independent comparisons | 81 independently compared; not all 108 native results. |
| GF-04 progressive | Replay original V03 verifier unchanged on exact copied inputs | NumPy int64 + arbitrary-int Python + packed decoder | Receipt exact; zero mismatches, 151,424 live intersections. |
| GF-05/05R mutable | Review, source manifests and failure/repair lineage | Historical scientist reviews and bounded race/refill receipts | No full replay; OS crash and arbitrary scheduling absent. |
| GF-06 cooperative | Hash audit; release replay all 90 receipts; new two-fixture Rust API control | Existing Python verifier plus newly authored independent Python BFS/scoring/witness oracle | Zero mismatches; no production authority or lifecycle claim. |

## Independence boundaries

The fresh Python oracle does not invoke Rust candidate logic. It shares the declared binary schema and frozen fixture facts only. The historical GF-04 verifier is independent of its upstream producers but reuses the same frozen input artifacts. The historical GF-06 verifier independently recomputes semantics but reads the exact generated fixture set. Rust dependencies, compiler, host and input format are not independent replications. No claim is made for independent hardware, archive census, or Scientist 1 review.

## Stop rules and falsifiers

Any output mismatch, wrong identity/generation, invalid witness, unauthorized candidate, false exact score, accepted invalid certificate, stale reuse, or partial accepted delivery stops the affected organ and preserves its attempt. A resource refusal remains refusal, never an inferred negative scientific result. No sealed data or production source is accessed.
"""
    write_md("GF07-INDEPENDENT-VERIFICATION-PLAN-V01.md", plan)

    independence = """# GF-07 reference-independence audit · V01

| Candidate/evidence | Independent element | Shared element / limitation | Strength |
|---|---|---|---|
| GF-01 Rust BFS | Reported Python closure and exact-number oracle | Same historical fixtures and source contract; replay not repeated here | Historical cross-implementation report only. |
| GF-02 structures | Historical reference/parity receipts summarized by Scientist review | Underlying fixture generation and policy contracts shared; review revision requested by owner is unavailable | Documentary reconciliation; no GF-07 native reexecution. |
| GF-03 geometry | Python mathematical controls; 81 separately compared top-k results | Same frozen populations and numerical contracts; only 81 of 108 native outputs independently compared | Narrow historical independent evidence. |
| GF-04 V03 | NumPy int64 scores, Python arbitrary-precision inequalities and separate packed-bit decode | Same original fixture/bitplane bytes; shared upstream generated representations | Full verifier replay, exact receipt equality; not independent source generation. |
| GF-06 90 receipts | Frozen independent Python BFS/score/ranking/witness/digest verifier rerun | Same historical frozen binary files and schema; compiler/runtime remain shared | Exact output parity of all 90 receipts. |
| GF-06 fresh controls | New Python oracle independently computes graph reachability, score, order, witness and query digest | It consumes the same newly frozen raw fixture file by declared format, not Rust's parsed objects | 6/6 outputs matched for 2 synthetic generations and 3 strategies. |

## Claims excluded

No common-mode proof is claimed for the GF-06 parser because the reference reads its binary fixture independently but uses the same field schema. No hardware/compiler diversity, formal proof, source-code mutation testing, archive-wide source enumeration, production authorization test, or independent Scientist 1 review is complete. Therefore the audit banks contracts and bounded organs at their evidence strength, not as universally qualified mechanisms.
"""
    write_md("GF07-REFERENCE-INDEPENDENCE-AUDIT-V01.md", independence)

    reconciliation = {
        "schema": "gf07.replay-and-fresh-controls.v1", "campaign": "abyss-our-space-gf-07-v01",
        "historical_replays": [
            {"id":"GF04-V03", "original_verifier_sha256":"26ace0aad00b17affce64d0d7562e8ca528ce7f52785acf491b063723b938da4",
             "receipt_sha256_expected":"9d78cb6422642f8772eba18e84bdab0c035be7d32f9099f97d75eb7d9729db2b",
             "receipt_sha256_replayed":"9d78cb6422642f8772eba18e84bdab0c035be7d32f9099f97d75eb7d9729db2b",
             "fixtures":28,"bitplane_files":28,"bitplane_bytes":15701504,"compatible_intersections":151424,
             "interval_checks":135274496,"invalid_or_mismatched_deliveries":0,"elapsed_seconds":46.895122,
             "status":"PASS_EXACT_HISTORICAL_RECEIPT"},
            {"id":"GF06-NATIVE-V01", "fixture_files":13,"copied_fixture_bytes":6700832,
             "native_receipts":90,"all_full_consumer_outputs_equal_historical":True,"python_verifier_mismatches":0,
             "manifest_entries_checked":1172,"manifest_bytes_checked":280309358,"manifest_mismatches":0,
             "status":"PASS_HISTORICAL_REPLAY"},
            {"id":"GF06-MATHEMATICAL-CONTROLS", "scripts_replayed":4,"canonical_results_equal":4,
             "raw_json_hash_equal":False,"raw_difference":"LF source versus Windows CRLF replay output",
             "zip_container_received":False,"status":"PASS_CANONICAL_REPLAY"}
        ],
        "fresh_controls": [{"receipt":"results/GF07-FRESH-GF06-CONTROL-RECEIPT-V06.json",
                            "seed_base_hex":fresh["seed_base_hex"],"fixtures":fresh["fixture_count"],
                            "strategies_verified":fresh["native_strategies_verified"],
                            "independent_outputs_verified":fresh["independent_outputs_verified"],
                            "mismatches":fresh["mismatches"],"status":fresh["status"],
                            "fixture_sha256":["1a98b0e4bd9ed9531b0b1c4ecf3f5b6081b03349c042a7a29c6cffdacb873a4b0",
                                               "c632f4514f62db1cd668cf417875c757e3c67c1bb536a222b90a30c91da7c905"]}],
        "failed_attempts": [
            {"attempt":"GF04 verifier V01","failure":"wrong relative source path; verifier not started","preserved":"results/GF07-GF04-VERIFIER-REPLAY-STDERR-V01.txt"},
            {"attempt":"recovered math byte comparison V01","failure":"raw output hash mismatch due newline convention","resolution":"V02 canonical JSON comparison; 4/4 equal"},
            {"attempt":"fresh GF06 generator V01","failure":"fixture writer passed query array as scalar to struct.pack; before candidate run"},
            {"attempt":"fresh GF06 harness V02","failure":"IndexEntry lacked Serialize; compile stopped"},
            {"attempt":"fresh GF06 harness V03","failure":"temporary argument borrow; compile stopped"},
            {"attempt":"fresh GF06 cyclic fixture V04","failure":"GF06 loader refused cycle under its explicit DAG fixture contract"}
        ],
        "measurement_boundary":"Replays verify correctness and receipt identity. Timings in the native economic study are instrumented sequential stage sums, not CPU, wall or physical I/O. Fresh controls are not timing benchmarks.",
        "source_pins_sha256":sha(RESULTS/"GF07-SOURCE-PINS-V01.json"),
        "gf06_manifest_status":manifest_check["status"],
        "gf04_receipt_content_matches_historical":gf04["receipt_content_matches_historical"]
    }
    write_json("GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V01.json", reconciliation)

    cost_by_role = {}
    for role, strategies in gf06["cost_frontier"]["by_role"].items():
        cost_by_role[role] = {}
        for strategy, cost in strategies.items():
            cost_by_role[role][strategy] = {
                "trial_count":cost["trial_count"],
                "stage_sum_ns_median_p90":cost["instrumented_sequential_stage_duration_ns"],
                "stage_components_ns_median_p90":cost["stage_time_ns_median_p90"],
                "logical_acquisitions_median":cost["logical_acquisitions_per_trial_median"],
                "logical_source_bytes_median":cost["logical_source_bytes_per_trial_median"],
                "sha_verified_bytes_median":cost["sha_verified_bytes_per_trial_median"],
                "coordinate_products_median":cost["coordinate_products_per_trial_median"],
                "evidence_bytes_median":cost["evidence_bytes_per_trial_median"],
                "retained_source_bytes_max":cost["retained_source_bytes_per_trial_max"],
                "retained_result_bytes_median":cost["retained_result_bytes_per_trial_median"],
                "mapped_bytes_run_max":cost["mapped_bytes_per_run_max"],
                "modeled_peak_bytes_run_max":cost["modeled_peak_bytes_per_run_max"],
                "physical_io_bytes":cost["physical_io_bytes"],"cpu_time":cost["cpu_time"],
                "cold_cache":cost["cold_cache"],"process_memory":cost["process_tree_memory"]}
    build_economics = {
        "cargo_test_command":"cargo test --offline --locked --workspace; CARGO_BUILD_JOBS=1; CARGO_TARGET_DIR=D:\\abyss-gf07-target-20261212\\gf06",
        "tests_passed":39,"test_build_elapsed_seconds":78.889,"test_process_tree_peak_bytes":546189312,
        "test_target_bytes":337952553,"release_build_elapsed_seconds":73.65,
        "release_process_tree_peak_bytes":621502464,"release_incremental_target_bytes":183265021,
        "target_cumulative_bytes":521217574,"target_drive":"D:","G_drive_used":False,
        "G_drive_observed_free_bytes_before_campaign":245760,"G_drive_owner":"another campaign",
        "hard_os_process_memory_cap":False,"resource_observations":"process-tree peaks are observations; Rust program guard is not an OS cap"
    }
    costs = {"schema":"gf07.complete-cost-reconciliation.v1","campaign":"abyss-our-space-gf-07-v01",
             "native_roles":cost_by_role,"build_and_resource":build_economics,
             "historical_comparison":"GF06 old result: common-factor had 3/5 paired timing wins. GF07 same-host replay: 0/5 common-factor stage-sum wins against shared exact scan in the reported paired set; preserve both without averaging.",
             "fresh_small_control":"Two fixtures, six exact outputs. Runtime includes 2.48 s incremental build+run and is too small/contaminated to use as a benchmark.",
             "missing_measurements":["physical device I/O","CPU time","OS cold cache","full-process memory during historical GF06 study","cross-campaign matched host timing","complete archive acquisition/retention cost"],
             "economic_conclusion":"Shared immutable acquisition removes repeated logical reads under exact same-snapshot consumer reuse. Full exact shared scoring is the conservative integrated reference. Common-factor arithmetic reduces coordinate products in larger fixtures but adds modeled live memory and has no stable time advantage. GF04 progressive/geometry costs remain adverse on its frozen comparison. No universal organ winner."}
    write_json("GF07-COMPLETE-COST-RECONCILIATION-V01.json", costs)

    trials = gf06["matched_trial_vectors"]
    matched = {"schema":"gf07.matched-benchmark-receipts.v1","campaign":"abyss-our-space-gf-07-v01",
               "input_identity":"GF06 frozen manifest and exact DEV/SELECT/STRESS source snapshots; no candidate inputs changed",
               "trial_semantics":gf06["timing_scope"],"trials":trials,
               "same_host_replay_claim":"All 90 receipt bodies preserved full consumer parity. Five repeated trial vectors are recorded verbatim; timing is fixed-order instrumented sequential Instant sums, not wall/CPU/I/O.",
               "historical_claim":"Original five-span result reported 3/5 common-factor stage-sum wins. Current replay reported 0/5. These distinct observations are not pooled.",
               "fresh_control_receipt":"results/GF07-FRESH-GF06-CONTROL-RECEIPT-V06.json",
               "fresh_control_interpretation":"Correctness only; no performance inference from two 14-object cases."}
    write_json("GF07-MATCHED-BENCHMARK-RECEIPTS-V01.json", matched)

    neg = """# GF-07 negative-data ledger · V01

## Preserved adverse, refused and unresolved results

| ID | Finding | Classification | Reuse condition |
|---|---|---|---|
| N01 | The accessible ORRÆNIX views do not provide a complete real archive census. | Missing coverage, not negative science. | No claim about unseen nodes, relations, permissions or workloads. |
| N02 | GF-02 exact owner revision cannot be opened in R02; a different current revision was full-read as supplemental. | Unavailable exact identity. | Do not silently substitute the supplemental revision. |
| N03 | GF-03 has 108 native top-k outputs but 81 independently compared outputs. | Denominator discrepancy. | Independent evidence covers only its 81 comparison subset. |
| N04 | GF-04 progressive exactness survives bounded replay, while exact scan is faster on its frozen workload. | Validity with adverse economics. | Preserve exact contracts and don't infer physical I/O. |
| N05 | GF-02 fragmentation maximum alone did not predict total interval representation cost; chain encoding reverses on stars. | Counterexample. | Include whole storage, topology and admission/refusal costs. |
| N06 | GF-02 mutation/portfolio evidence is incomplete; full rebuild is measured more often than incremental invalidation. | Unresolved. | No arbitrary-mutation admission. |
| N07 | GF-05 frontier exhaustion/capacity/refill and retention overlap remained incomplete; M=10 refill count is adverse. | Limited mutable support. | Charge refill and future reacquisition; exact scan fallback. |
| N08 | GF-05R process interruption/race tests do not establish OS/power-loss durability, arbitrary schedules or production reclamation. | Scope boundary. | Keep publication/reclamation at process-scoped evidence. |
| N09 | GF-06 common-factor historical speed wins do not repeat on GF-07 same-host replay (3/5 then 0/5). | Unstable economic result. | Keep full exact shared scan as conservative reference. |
| N10 | The fresh GF06 common-factor failure arm refuses because consumer shared-query coordinates differ and uses exact fallback. | Correct refusal, not failure. | Do not use common-factor path outside exact query precondition. |
| N11 | A first fresh audit fixture included cycles; GF06 loader refused `cycle in declared DAG`. | Contract refusal. | The GF06 cooperative organ remains DAG-only; cycle refusal is expected, not a general graph result. |
| N12 | Four GF07 fresh-control harness attempts stopped before accepted execution (packing, serialization, borrow, and DAG precondition). | Preserved engineering attempts. | Accepted V06 receipt is a separate correction lineage; no earlier attempt counts as test evidence. |
| N13 | Original GF06 recovered scripts have canonical JSON parity, but raw output hashes differ because of LF/CRLF. | Byte-format difference. | Canonical equality is the valid comparison; do not claim byte-identical results files. |
| N14 | Expected ZIP container and earlier Dive II–V original scratch instruments are absent from the bounded workspace/search. | Unavailable; not proven nonexistent. | Do not label reconstructed controls as originals. |
| N15 | No permanent Library registration writer was exposed by the current R02 tools. | Registration capability unavailable. | Shared Notebook records may be published and read back; never call them a Library run. |
| N16 | No hard OS memory limit, physical I/O bytes, cold-cache controls or complete archive acquisition cost were measured. | Resource/economic uncertainty. | Retain process peaks as observations and arithmetic guards as program-level only. |

## Semantic distinctions retained

Reachability is not evidence or entailment. Authorized typed path composition is not unrestricted connectivity. DAG encodings do not cover general cyclic graphs. Nonnegative path weights can form pseudometrics; strict metrics require separation. Fixed-universe mutation and append-only growth do not imply arbitrary mutation support. Missing evidence is not a negative result. Qualification remains HOLD.
"""
    write_md("GF07-NEGATIVE-DATA-LEDGER-V01.md", neg)

    organs = [
        {"id":"REF-TASK-CONTRACT","family":"authority/reference","state":"native","disposition":"REFERENCE","supports":"Typed task admission, identity/generation binding and fail-closed contracts.","evidence":"GF06 contracts; 39 tests; 90 exact replay receipts; two fresh controls.","limits":"Synthetic actor/scope model; no production ACL claim."},
        {"id":"REF-CSR-EXACT","family":"structural/reference","state":"native","disposition":"REFERENCE","supports":"Directed typed CSR traversal, non-empty path reachability and deterministic shortest witnesses.","evidence":"GF01 history; GF02/06 reviews; GF06 90-receipt Python parity; fresh Python BFS parity.","limits":"GF06 binary task contract declares DAG populations; general structural module has its own scope."},
        {"id":"REF-EXACT-I128-SCORE-RANK","family":"numeric/reference","state":"native","disposition":"REFERENCE","supports":"Checked exact integer dot score; score-desc/object-id-asc total ordering.","evidence":"GF06 Python verifier and fresh Python oracle, zero mismatches.","limits":"Integer vector/query bounds and finite schema."},
        {"id":"A1-STRUCTURAL-ENCODINGS","family":"structural","state":"native scoped candidates","disposition":"SCOPED_CANDIDATE","supports":"Interval/tree/forest/chain ancestry in declared DAG/topology regimes.","evidence":"GF02 Structural Atlas and H-II ledger.","limits":"Fragmentation/forest sensitive; cycle exclusion; per-regime memory admission."},
        {"id":"A2-LANDMARK-BOUNDS","family":"geometric","state":"native scoped candidate","disposition":"SCOPED_CANDIDATE","supports":"Certified landmark pruning where metric and coverage contracts match.","evidence":"GF03 Scientist review/atlas; 81 independent top-k comparisons.","limits":"108 native result denominator exceeds 81 independent comparisons; economics open."},
        {"id":"A3-CURVED-KERNELS","family":"geometric","state":"native comparator","disposition":"COMPARATOR","supports":"Selected Euclidean/spherical/hyperbolic distance formulas.","evidence":"GF03 historical controls.","limits":"No matched end-to-end universal winner; precision and scale contracts required."},
        {"id":"A4-PROGRESSIVE-CERTIFICATES","family":"progressive","state":"native primitives","disposition":"SCOPED_CANDIDATE_WITH_ADVERSE_ECONOMICS","supports":"Conservative intervals, block/bitplane bounds, compatible intersection and exact fallback.","evidence":"GF04 V03 exact receipt replay; 151424 intersections; zero invalid delivery.","limits":"Direct scan won measured frozen workload; no upstream arbitrary encoder/physical I/O claim."},
        {"id":"A5-EXACT-SCAN-FALLBACK","family":"numeric/reference","state":"native","disposition":"REFERENCE","supports":"Complete exact scan/rank when selective certificates are unavailable or too costly.","evidence":"GF04/GF06 historical reviews and GF06 fresh exact parity.","limits":"Cost scales with complete candidate population."},
        {"id":"A6-AFFECTED-REGION-REPAIR","family":"mutable","state":"native scoped candidate","disposition":"SCOPED_CANDIDATE","supports":"Fixed-universe, complete ordered graph deltas where dependencies permit local recomputation.","evidence":"GF05 scientist review, 288 edits and historical parity receipts.","limits":"No arbitrary mutation or universal selector; exact rebuild fallback."},
        {"id":"A7-RISING-BOUNDARY-FRONTIER","family":"mutable ranking","state":"native finite candidate","disposition":"SCOPED_CANDIDATE","supports":"Finite anchored ranking reserve under tested action traces and fixed identity rules.","evidence":"GF05R 48 configs; M=34 13 raises/0 refills; M=10 22 refills.","limits":"No arbitrary scheduling, complete retention, OS durability or production disclosure guarantee."},
        {"id":"A8-PERSISTENT-PAGE-SHARING","family":"mutable storage","state":"native scoped candidate","disposition":"SCOPED_CANDIDATE","supports":"Page sharing for declared snapshot/page contracts.","evidence":"GF05/05R reviews and bounded cost cells.","limits":"Physical I/O/cold cache/allocator effects absent; page size reversals."},
        {"id":"A9-PROCESS-PUBLICATION","family":"lifecycle","state":"native process-scoped evidence","disposition":"PROCESS_SCOPED","supports":"Publication/restore checks in tested process schedules.","evidence":"GF05R 12 races and 6 interrupted stages.","limits":"Not power-loss/OS durability, historical reader GC, arbitrary scheduling, ACL/TOCTOU."},
        {"id":"A10-SHARED-IMMUTABLE-ACQUISITION","family":"cooperative","state":"native","disposition":"SCOPED_SYNTHETIC_REFERENCE","supports":"One source acquisition reused by separate authorized consumers of the same immutable snapshot.","evidence":"GF06 90 receipts; fresh controls show 4 to 1 acquisitions per snapshot and exact parity.","limits":"Synthetic authorization; physical I/O not measured; invalidate on identity/dependency change."},
        {"id":"A11-COMMON-FACTOR-SCORING","family":"cooperative numeric","state":"native evaluated","disposition":"EVALUATED_CANDIDATE","supports":"Exact q=q0+r decomposition when shared first 24 coordinates match.","evidence":"GF06 receipts and fresh admitted/refused controls; 44.54% fewer coordinate products in historical workload.","limits":"No stable runtime advantage; extra modeled peak; exact full scoring fallback required."},
        {"id":"MATH-AUTHORITY-QUOTIENT","family":"mathematical","state":"finite controls","disposition":"MATHEMATICAL_INHERITANCE","supports":"Forced equivalence class consistency with conflict constraints.","evidence":"GF06 exhaustive finite controls.","limits":"No production privacy/ACL qualification."},
        {"id":"MATH-SHARED-RESIDUAL","family":"mathematical","state":"finite controls","disposition":"MATHEMATICAL_INHERITANCE","supports":"Residual cancellation only under identical dependency identity and units.","evidence":"GF06 same residual exact bound 0 vs independent marginal bound 30; distinct identity refused.","limits":"No general partial sharing compiler."},
        {"id":"MATH-SEAM-TRANSPORT","family":"mathematical/computational","state":"partial finite controls","disposition":"INCOMPLETE_INVESTIGATION","supports":"Finite-field seam/transport primitives.","evidence":"GF06 kernel, polarization, tensor and one seam controls.","limits":"Full transport rank/intersection and composition laws unresolved."},
        {"id":"DYNAMIC-EYE","family":"orchestration","state":"not implemented here","disposition":"SEPARATE_RESEARCH_TERRITORY","supports":"Potential task-specific selection/stopping/reuse contracts only.","evidence":"Pinned Dynamic Eye I/II mathematics plus capability mapping.","limits":"No full Eye execution, adaptive selector or autonomous compiler."}
    ]
    unbanked = [
        ("POLYNOMIAL-ANCESTRY","structural","Mathematical/comparator evidence only; not a separately qualified organ."),
        ("FOREST-CROSS-EDGE-REACHABILITY","structural","Scoped GF02 atlas candidate; no GF07 native replay."),
        ("SPARSE-WEIGHTED-INCIDENCE","structural","GF02 comparison evidence; no GF07 native replay."),
        ("CHAIN-SUFFIX","structural","Narrow-chain regime only; topology-sensitive and not a universal body."),
        ("TIGHTPATHSURVIVAL","structural/mutable","Owner inventory name not located as a native implementation in inspected source set; not admitted."),
        ("WITNESS-SENSITIVE-INVALIDATION","mutable","Dependency distinctions are recorded; general lifecycle implementation not admitted."),
        ("METRIC-FEASIBILITY-AND-UPPER-CLOSURE","geometric","Bounded GF03 controls; no universal metric admission."),
        ("METRIC-CONTRADICTION-CERTIFICATES","geometric","Bounded mathematical controls; no general native certification organ banked."),
        ("ORDINAL-FEASIBILITY","geometric","Bounded feasibility experiments; minimum dimension/general margins unresolved."),
        ("CHART-COMPATIBILITY-SHORTCUT-GUARD","geometric","Synthetic chart/shortcut checks; not real atlas authority."),
        ("SEPARATOR-BOUNDS","geometric","Scoped certificate mathematics; no general economic winner."),
        ("ARBITRARY-DECODER-RESIDUAL","progressive","GF04 bounded residual contracts; upstream arbitrary decoder error remains unqualified."),
        ("COORDINATE-BLOCK-ACQUISITION","progressive","Valid bounded certificates; direct scan won measured frozen workload."),
        ("BITPLANE-ACQUISITION","progressive","Exact V03 replay; adverse measured execution economics retained."),
        ("FULL-POPULATION-TOPK-CERTIFIER","progressive","Bounded coverage receipts; nonzero STRESS queries often refined every box."),
        ("EXACT-REFINEMENT","progressive","Primitive retained as a fallback step, not a standalone selector."),
        ("ANCHORED-DIRTY-COUNT-RESERVE","mutable ranking","Finite fixed-universe evidence; arbitrary future updates not admitted."),
        ("ANCHORED-RANK-FRONTIER","mutable ranking","Historical finite evidence only; prefer exact fallback outside tested contract."),
        ("DELETION-HORIZON-LEMMA","mutable ranking","Mathematical source pinned; no general native guarantee."),
        ("BRANCH-SENSITIVE-BODY-KEY","mutable storage","Identity concept is pinned; no separate qualified body banked."),
        ("UNCOMMITTED-PAYLOAD-RECLAMATION","mutable lifecycle","GF05R bounded handling only; complete historical-reader reclamation unresolved."),
        ("CONSUMER-WITNESS-DEPENDENCY-TRACKING","mutable/cooperative","GF06 exact witness delivery exists; general mutation dependency tracker not admitted."),
        ("JOINT-TASK-BASIS","cooperative math","Task-relative sufficiency mathematics; no general native compiler."),
        ("SIDE-INFORMATION-COMPILER","cooperative math","Finite controls only; not a general compiler implementation."),
        ("CHROMATIC-MESSAGE-BODY","cooperative math","Finite-world controls only; no general workload/authority guarantee."),
        ("MUTABLE-CONFLICT-LEDGER","cooperative math","Conflict support checked against finite reconstruction; no incremental optimizer."),
        ("CONSUMER-SUFFICIENCY-LEDGER","cooperative math","Finite mathematical evidence; no production sufficiency guarantee."),
        ("INFORMATION-CUT-COMPILER","cooperative math","Finite rank/cut control; no broad native compiler."),
        ("COOPERATIVE-ROUTE-COMPILER","cooperative math","Modeled symbol transfer only; not physical network latency."),
        ("DISTINCTION-PLACEMENT-COMPILER","cooperative math","Finite placement/cost model only."),
        ("CONTRACTION-PARETO-COMPILER","cooperative math","Exact bounded planner controls; no general native Pareto claim."),
        ("EQUIVARIANT-CHANNEL-COMPILER","cooperative math","Unresolved in GF06 review; not implemented/qualified by GF07."),
        ("JET-CONSTRAINED-DECODER","cooperative math","Feasibility remains unresolved; no implementation banked."),
        ("DISTINGUISHED-FACTOR-COMPILER","cooperative math","No separately qualified native organ identified."),
        ("FINITE-WORLD-AUTHORITY-QUOTIENT","cooperative math","Finite deterministic controls; not production privacy/ACL evidence.")
    ]
    for organ_id, family, limit in unbanked:
        organs.append({"id":organ_id,"family":family,"state":"MATHEMATICAL_OR_BOUNDED_EVIDENCE_ONLY",
                       "disposition":"NOT_ADMITTED_AS_NATIVE_ORGAN","supports":"See predecessor science record for the bounded mathematical question; no general operational capability is declared.",
                       "evidence":"Exact source pins, campaign manifests, and relevant GF02-GF06 hypothesis/review/negative-data records.",
                       "limits":limit})
    write_json("GF07-ORGAN-REGISTRY-V01.json", {"schema":"gf07.organ-registry.v1","qualification":"HOLD","organs":organs})

    write_md("GF07-ORGAN-CONTRACTS-V01.md", """# GF-07 organ contracts · V01

Every banked organ is identified by source and dependency digest, exposed operation, input/output generation and scope, correctness evidence, arithmetic/units, lifecycle contract, resource refusal, exact fallback, and disposition. A capability declaration selects an admissible contract; it never grants permission to acquire or disclose.

## Reference organ

`REF-CSR-EXACT` consumes a validated immutable population snapshot. Traversal is directed, relation-mask filtered, visibility filtered, generation-bound and non-empty-path. The root is excluded from returned candidates even if a cycle reaches it. Witnesses contain source edge ID, relation and endpoint IDs. `REF-EXACT-I128-SCORE-RANK` uses exact signed integer dot products and total order: descending score, then ascending stable object ID. On mismatch, malformed input, arithmetic refusal, incompatible generation or missing authority, fail closed; retain exact complete scan as fallback where available.

## Structural and geometric candidates

`A1-STRUCTURAL-ENCODINGS` admits only its declared DAG/topology, universe and typed-policy contracts. Interval/forest/chain memory depends on fragmentation, endpoints and selected forest; chain bodies are narrow-regime candidates. `A2-LANDMARK-BOUNDS` requires identical metric identity, units, generation and complete coverage before certified pruning; ties refine exactly. `A3-CURVED-KERNELS` binds curvature, scale, units, precision and finite arithmetic. No approximate value may be delivered as exact.

## Progressive candidates

`A4-PROGRESSIVE-CERTIFICATES` binds source, codec, residual bounds, arithmetic, population coverage and ranking key; unresolved overlap refines or falls back to `A5-EXACT-SCAN-FALLBACK`. The score's intended target must be exact mathematical, declared rounded, or specified finite-arithmetic score. Fewer bits read is not an economic benefit unless source, decoding, repeated arithmetic, verification and evidence delivery are all charged.

## Mutable candidates

`A6-AFFECTED-REGION-REPAIR` requires fixed stable IDs, supported delta vocabulary, complete ordered changes and exact dependency invalidation. `A7-RISING-BOUNDARY-FRONTIER` requires its finite tested action/capacity contract, total-key anchor and complete refill/refusal. `A8-PERSISTENT-PAGE-SHARING` requires page/source/generation identity. `A9-PROCESS-PUBLICATION` is limited to observed process schedules. All return exact rebuild or explicit refusal outside their contract; no process-level sample implies power-loss durability or reclamation safety.

## Cooperative candidates

`A10-SHARED-IMMUTABLE-ACQUISITION` can share one immutable payload only when exact source identity and generation match and each consumer independently satisfies its own permission/scope/evidence contract. `A11-COMMON-FACTOR-SCORING` requires elementwise shared-query identity in coordinates 0..23 and exact local residual scoring in 24..31; any failure uses complete exact scoring. `MATH-SHARED-RESIDUAL` can cancel only the same residual identity and units. Compatibility is not permission.
""")

    source_files = [
        (GF06,"crates/abyss-coop-core/src/engine.rs"),(GF06,"crates/abyss-coop-core/src/population.rs"),
        (GF06,"crates/abyss-structural/src/csr.rs"),(GF06,"crates/abyss-reference/src/graph.rs"),
        (GF06,"crates/abyss-coop-lab/src/main.rs"),(GF06,"contracts/GF06-COOPERATIVE-AUTHORITY-CONTRACT-V01.md"),
        (GF06,"contracts/GF06-INDEPENDENT-REFERENCE-CONTRACT-V02.md"),(GF06,"scripts/verify_integrated.py"),
        (GF04,"scripts/verify_gf04_outputs.py"),(ROOT,"scripts/run_fresh_gf06_control_v06.py"),
        (ROOT,"sources/fresh-gf06-control-v06/src/main.rs"),(ROOT,"results/GF07-FRESH-GF06-CONTROL-RECEIPT-V06.json"),
        (ROOT,"results/gf07-fresh-gf06-control-v01/data/fixtures/fresh-g0.bin"),
        (ROOT,"results/gf07-fresh-gf06-control-v01/data/fixtures/fresh-g1.bin"),
        (ROOT,"results/gf07-fresh-gf06-control-v01/data/fixtures/POPULATION-INDEX-GF07-FRESH-V01.jsonl"),
        (ROOT,"reports/GF07-GF04-DOCUMENTARY-AUDIT-V01.md"),(ROOT,"reports/GF07-CANONICAL-HYPOTHESIS-LEDGER-V01.md")
    ]
    org_source = []
    for base, relative in source_files:
        path = base / relative
        org_source.append({"path":str(path),"relative_to_gf07":str(path.relative_to(ROOT)) if path.is_relative_to(ROOT) else None,
                           "bytes":path.stat().st_size,"sha256":sha(path),
                           "custody":"LOCALLY_VERIFIED","role":"implementation, contract, verifier or fresh audit source"})
    write_json("GF07-ORGAN-SOURCE-MANIFEST-V01.json", {
        "schema":"gf07.organ-source-manifest.v1","gf06_source_manifest_sha256":manifest_check["manifest_sha256"],
        "gf06_checked_files":manifest_check["checked_exact"],"gf06_checked_bytes":manifest_check["verified_total_bytes"],
        "files":org_source,"limits":"GF07 pins exact Notebook sources in GF07-SOURCE-PINS-V01.json. Predecessor source files not listed here remain covered by their campaign manifests/custody matrix; no file is copied into a duplicate organ package."})

    math_bank = """# GF-07 mathematical inheritance bank · V01

Mathematical results remain separate from native performance and admission.

| Package | Inherited idea | Conditions / unresolved work |
|---|---|---|
| Task-relative sufficiency | Information is sufficient only relative to a declared family of tasks and demanded outputs. | Prove fibers preserve each task output; no universal sufficient code is assumed. |
| Joint kernels | The joint task map's kernel characterizes distinctions jointly invisible to all declared consumers. | Fixed task/source contracts; doesn't grant cross-consumer access. |
| Receipt-relative continuation | A receipt preserves what future continuation can infer only when continuation class and binding are explicit. | GF06 receipt evidence is finite; arbitrary continuation not established. |
| Shared residual dependencies | Error cancellation is justified only for the exact same residual variable/identity and compatible units. | Equal marginal bounds do not imply shared dependency. |
| Cooperative obstruction | Conflict constraints can make a common message/forced quotient infeasible. | Finite worlds only; no general compiler theorem. |
| Authority-constrained common messages | A mathematically common representation can be prohibited by consumer-specific authority. | Synthetic authority quotient; production privacy/ACL remains untested. |
| Structured packet decoding | Structured packets can support task outputs without reconstructing every source variable. | GF06 finite controls; output-specific contract needed. |
| Communication diversity | Consumer overlap and residual diversity affect the cost of shared communication. | Logical symbol/byte counts are not network latency. |
| Information cuts | Cuts bound which distinctions/messages must cross a partition. | Proof and model conditions must be carried with any implementation. |
| Contraction/execution Pareto | A cheaper representation may add decode, setup, or execution work; compare Pareto-frontier costs. | GF06 planner caps and logical work are not native runtime/memory. |
| Dynamic Eye inheritance | Structural, geometric, progressive and shared organs may supply exact certificates or stopping bounds. | No full Eye, selector, or adaptive orchestration executed in GF07. |

Exact derivations and controls are pinned in the source register and the GF06 publication index. GF06 mathematical controls were recovered individually; the missing ZIP container and earlier Dive II–V scratch originals remain unavailable.
"""
    write_md("GF07-MATHEMATICAL-INHERITANCE-BANK-V01.md", math_bank)

    neg_bank = """# GF-07 negative organ bank · V01

| Counterexample organ | Mechanism it falsifies | Banked control |
|---|---|---|
| Fragmentation/total-bytes | Maximum interval-run count alone predicts best storage | GF02 H-II-02 paired family: max runs 137/11; medians 41,888/40,880 bytes. |
| Star vs chain | Narrow-chain representation is universally smaller | GF02 star medians: chain 4,198,400 vs interval 81,920 bytes; three chain refusals. |
| Query energy vs direct scan | Fewer acquired coordinates guarantees faster query | GF04 exact scan 0.337 ms vs query-energy loop median 1.768 ms on measured workload. |
| Isotropic population | Progressive bounds always eliminate work | GF04 all nonzero STRESS queries refined all 64 boxes. |
| Query mismatch | Common factor can be used for arbitrary consumers | Fresh GF07 generation 1 refused factor and exactly fell back. |
| Distinct residual identity | Equal marginals permit cancellation | GF06 control refused identity mismatch; same residual was 0 vs marginal 30. |
| Cyclic input | GF06 DAG-specific loader silently accepts general graph | Fresh cycle fixture was rejected with `cycle in declared DAG`. |
| Capacity/refill | Anchored reserve remains complete under all updates | GF05R M=10 caused 22 refills; arbitrary future reacquisition remains open. |
| Selector proxy | Lower edit count necessarily reduces decision regret | GF05 selector had partial predictor improvement but material held-out error/regret. |
| Timing instability | Common-factor arithmetic has a stable speed advantage | GF06 historical 3/5 vs GF07 replay 0/5 stage-sum wins. |

Keep each control's source, seed/population, refusal semantics and exact arithmetic with the referenced receipts. These are falsification instruments, not negative findings about unobserved real populations.
"""
    write_md("GF07-NEGATIVE-ORGAN-BANK-V01.md", neg_bank)

    capability = {"schema":"gf07.capability-registry.v1","qualification":"HOLD","principle":"Capability describes an operation contract; it does not authorize source acquisition or disclosure.",
                  "capabilities":[{"organ_id":o["id"],"operation":o["supports"],"state":o["state"],"disposition":o["disposition"],
                                    "input_scope":o["limits"],"exact_fallback":"REF-CSR-EXACT / A5-EXACT-SCAN-FALLBACK or explicit refuse, as operation permits",
                                    "resource_contract":"bounded by cited predecessor contract; GF07 did not elevate program guards into OS caps",
                                    "evidence_refs":o["evidence"],"permission":"must be separately granted by source/consumer contract"} for o in organs]}
    write_json("GF07-CAPABILITY-REGISTRY-V01.json", capability)

    compatibility = """# GF-07 organ compatibility matrix · V01

Legend: **D** demonstrated under the cited shared contract; **M** mathematical compatibility only; **I** incompatible until a verified adapter/contract exists; **U** unknown or not executed.

| Composition | Status | Required binding |
|---|---|---|
| Typed structural filter → exact integer scoring | D | Same immutable source/generation; filter yields complete authorized candidate set; score contract and object IDs preserved. |
| Structural reachability → evidence/entailment | I | Reachability alone is not proof/evidence; a policy-valid witness and authority contract are required. |
| Landmark bounds → same-metric top-k | M/D within cited GF03 families | Same metric ID, units, generation, candidate domain, tie contract and full coverage; otherwise refine/refuse. |
| Curved-distance bound → unrelated similarity score | I | Different score semantics and units. |
| Compatible GF04 interval intersections → exact decision | D within V03 synthetic contract | Same source, generation, units, score and arithmetic; GF07 exact replay. |
| Progressive interval → mutable ranking after arbitrary update | U | Fresh certificate or exact recomputation required; no arbitrary mutation binding. |
| RisingBoundaryFrontier → complete ranking | D only for finite tested traces | Anchor, total key, capacity/refill and exact population identity must hold. |
| Shared immutable acquisition → per-consumer exact scoring | D within synthetic GF06 authorization | One snapshot digest/generation, separately filtered authority and evidence per consumer. |
| Common-factor scoring → shared acquisition | D if exact 24-coordinate factor equality | Query/dependency identities and exact residual scoring; otherwise full exact fallback. |
| Shared residual cancellation → distinct residual IDs | I | Must be same dependency identity and units. |
| Process publication → power-loss durable state | I/U | No OS/power-loss test; require a separate durability contract and evidence. |
| Capability registry → autonomous selection/permission | I | Registry is descriptive; neither selector nor permission grant is implemented. |

No composition is inferred from value equality alone. Incompatible generations, scopes, units, metrics or authorities fail closed. Reachability/evidence, DAG/cyclic, strict/pseudo metric, append-only/arbitrary mutation and missing/negative-result distinctions remain explicit.
"""
    write_md("GF07-ORGAN-COMPATIBILITY-MATRIX-V01.md", compatibility)

    architecture = """# GF-07 architectural requirement crosswalk · V01

| Frozen responsibility | Surviving computation | Status |
|---|---|---|
| Canonical authority | Typed contracts, source/snapshot IDs, generation and consumer scopes | Synthetic finite evidence only; production permissions open. |
| Typed task admission | Fail-closed task/source/score contract and exact fallback | Demonstrated in GF06 bounded tests/replay. |
| Structural bodies | CSR exact reference plus scoped interval/forest/chain candidates | Some topology-specific winners; no universal compressed body. |
| Geometric bodies | Metric/landmark/curved interval instruments | Bounded certificates; complete comparative economics remain open. |
| Progressive bodies | Compatible interval and population certificates | V03 replay exact; direct scan faster on frozen benchmark. |
| Mutable bodies | Affected-region, reserve, persistent-page and publication candidates | Fixed contracts and process-scoped evidence; arbitrary lifecycle guarantees open. |
| Cooperative bodies | Shared immutable acquisition; exact consumer-local scoring | Current terminal integrated synthetic reference. |
| Execution selection | Capability and compatibility registry | Descriptive only; no learned/adaptive selector admitted. |
| Exact fallback | CSR traversal and full exact score/rank | Retained reference. |
| Lifecycle | Selected mutation/rebuild and process publication | Power loss, arbitrary concurrency, full reclamation and production disclosure open. |
| Organ reuse | Source manifest, contracts, hashes and receipts | Local evidence + shared R02 working publication; permanent Library writer unavailable. |
| Real archive | Future census contract | Incomplete and read-only; no new protected access. |

## Terminal pipeline

Bind the authorized immutable snapshot once; apply each consumer's exact typed/visibility filter; compute exact checked integer scores, stable total-key top-k and source-ID witnesses; bind each result to that consumer and generation. Any scope, identity, factor, arithmetic, certificate or completeness failure falls back to full exact scan where available or explicit refusal. Common-factor reuse is optional and must not weaken the shared-scan reference. This is a synthetic reference pipeline, not production integration.
"""
    write_md("GF07-ARCHITECTURAL-REQUIREMENT-CROSSWALK-V01.md", architecture)

    eye = """# GF-07 Dynamic Eye inheritance map · V01

GF-07 supplies contract/evidence candidates that may later inform, but do not implement, the Dynamic Eye.

| Future responsibility | Potentially reusable organ | Boundary |
|---|---|---|
| Selective observation | A10 shared acquisition; A2 landmarks; A4 progressive blocks | Must bind permitted source domain and full candidate coverage. |
| Certified stopping | Exact interval intersections and conservative population coverage | Stop only when the requested exact contract is proved; otherwise refine/fallback. |
| Constructive acquisition | Landmark, block and shared-source acquisition contracts | GF07 doesn't choose an acquisition policy. |
| Task-specific representation selection | Capability/compatibility registry; full cost categories | Registry is descriptive, not a selector. |
| Common computation | Shared immutable snapshot and exact shared residual identities | Separate consumer scopes remain mandatory. |
| Static plan reuse | Source/generation/task identity bindings and invalidation receipts | No cross-generation reuse from value equality. |
| Continued sufficiency | Task-relative sufficiency, joint-kernel and receipt-relative inheritance math | Not a proof of sufficiency for an undeclared future task. |
| Economic refusal | Cost frontiers, ceilings and explicit fallback/refusal | No extrapolation from small fixtures; no production cost claim. |

Dynamic Eye I/II are pinned mathematical predecessors. Full Eye, adaptive orchestration, autonomous compiler, semantic encoder, and new Eye research execution are out of scope.
"""
    write_md("GF07-DYNAMIC-EYE-INHERITANCE-MAP-V01.md", eye)

    obligations = """# GF-07 outstanding obligations · V01

| ID | Obligation | State / required next evidence |
|---|---|---|
| O01 | Complete real ORRÆNIX requirements/archive census | Open; obtain separately authorized complete source/view list, typed-relation census, graph topology, source/generation availability, real task/evidence obligations, mutation distribution, disclosure and retention constraints. |
| O02 | GF02 exact owner-pinned scientist-review revision | R02 returned `INVALID_ARGUMENT`; exact revision unresolved. Do not substitute current supplemental revision. |
| O03 | GF02/03/04/05 original scratch instruments | Unavailable in bounded engineering workspace; earlier bounded archive searches were partial. Preserve separate reconstructed controls and seek exact originals only through authorized source paths. |
| O04 | Permanent Library run registration | No permanent Library registration writer exposed in current R02 capabilities/tools. Shared Notebook working publication/readback is available and must remain labeled as such. |
| O05 | Production permission/disclosure safety | Open; synthetic finite authority does not establish real ACL/TOCTOU behavior. Requires separate source grant and review. |
| O06 | Mutable-body arbitrary lifecycle | Open: all schedules, capacity/refill, historical reader retention, OS crash/power failure, complete reclamation and branch-root durability. No production integration. |
| O07 | Complete economics | Physical I/O, CPU time, cold-cache, full-run process memory, archive acquisition and retention overlap are unavailable. |
| O08 | Geometry/progressive generality | No universal metric/curvature or progressive advantage; scale, precision, upstream arithmetic and real workload remain to be admitted. |
| O09 | Independent review | Scientist 1 final review and separate qualification/admission decision remain pending; HOLD stays in force. |
| O10 | Dynamic Eye / GF-08 successors | Separate research authority required. Do not run as part of terminal audit. |

Execution complete means audit artifacts and exact shared Notebook readback, not scientific qualification or production admission.
"""
    write_md("GF07-OUTSTANDING-OBLIGATIONS-V01.md", obligations)

    archive = """# GF-07 future archive census contract · V01

This is a read-only admission specification. It does not request or perform archive traversal.

Before a future census, require a separate explicit source grant, named scope, principal, generation and rate/resource ceiling. Record completeness metadata and a bounded snapshot identity before enumerating.

For every authorized view, collect: stable object identity and source provenance; typed directed relation identity/type/endpoints; edge authority and composition policy; visibility and disclosure scope; graph component/cycle/DAG topology; snapshot/generation and mutation history; numerical representation, units, precision and metric/score contract; task/query distribution and exact required outputs; witnesses/evidence obligations; mutation frequency and permitted edit vocabulary; retention/reader lifetime; bytes, build/acquisition/verification/evidence costs; and explicit coverage gaps/refusals.

Use separate values for `ABSENT_IN_COMPLETE_VIEW`, `NOT_OBSERVED`, `NOT_AUTHORIZED`, `UNAVAILABLE`, and `CENSUS_INCOMPLETE`. Never turn missing data into a zero count or negative finding. Cross-check per-view counts against source manifests and independently recomputed identity/hash samples. Do not combine generations or infer entailment from connectivity.

GF07 has no access to protected real populations and established no complete archive census. Any real-data execution, semantic encoder call, holdout access, production integration or numerical qualification requires separate authorization.
"""
    write_md("GF07-ARCHIVE-CENSUS-FUTURE-CONTRACT-V01.md", archive)

    exit_receipt = {"schema":"gf07.seven-camp-exit.v1","campaign":"abyss-our-space-gf-07-v01",
                    "execution_authority":"GO","scientific_qualification":"HOLD",
                    "camps":[
                        {"id":"VII-00 The Archive","status":"COMPLETE","evidence":["source pins","3,688-file census","3,688-file current hash matrix","recovery receipts"]},
                        {"id":"VII-01 The Ledger","status":"COMPLETE","evidence":["hypothesis ledger","provenance errata","GF04 audit","predecessor reconciliation","negative data"]},
                        {"id":"VII-02 The Witness","status":"COMPLETE_BOUNDED","evidence":["GF04 V03 exact replay","GF06 90-receipt replay","6 fresh independent output checks","reference-independence audit"]},
                        {"id":"VII-03 The Balance","status":"COMPLETE_WITH_UNAVAILABLE_MEASUREMENTS","evidence":["complete measured categories and omissions","matched trial vectors","resource observations"]},
                        {"id":"VII-04 The Organ Bank","status":"COMPLETE_SCOPED","evidence":["organ registry","source manifest","contracts","math bank","negative organ bank","capability and compatibility registries"]},
                        {"id":"VII-05 The Architectural Reckoning","status":"COMPLETE_WITH_OPEN_ARCHIVE_REQUIREMENTS","evidence":["architecture crosswalk","Dynamic Eye map","future census contract","obligations"]},
                        {"id":"VII-06 The Inheritance","status":"READY_FOR_R02_WORKING_PUBLICATION","evidence":["terminal atlas","scientist handoff","28-item deliverable crosswalk"],"remaining":"Publish required primary materials through R02, verify exact revisions/readbacks, then seal final receipt."}
                    ],
                    "stop_condition":"After VII-06 exact readback, deliver to Scientist 1 and stop. No GF-08, full Dynamic Eye, production integration or real archive qualification.",
                    "library_run":"Not claimed; current R02 tool surface exposes shared Notebook publication but no permanent Library registration writer."}
    write_json("GF07-SEVEN-CAMP-EXIT-RECEIPT-V01.json", exit_receipt)

    atlas = """# ABYSS · OUR SPACE · terminal scientific atlas · GF-07 V01

**Owner authority:** execution GO through VII-06. **Qualification:** HOLD. **Stop:** deliver to Scientist 1; no successor expedition.

## What survived

The exact requirements-first reference architecture survives as a *portfolio*, not one universal geometry. Exact typed CSR traversal, generation-bound exact integer scoring, deterministic ranking, witnesses and exact fallback form the terminal synthetic reference. Structural interval/forest/chain candidates remain topology and endpoint-sensitive. Landmark and curved bodies retain valid scoped mathematics with unresolved comparative economics. GF-04 progressive bounds and live compatible intersections replay exactly, but the direct scan won the frozen economic comparison. Mutable repair/reserve/page/publication mechanisms remain fixed-contract or process-scoped candidates. GF-06 shared immutable acquisition is the clearest cooperative computational result; common-factor score decomposition remains exact under its 24-coordinate precondition, but timing is unstable and exact scoring fallback is mandatory.

## Audit evidence

- Local predecessor inventory: 3,688 files / 3,394,938,144 bytes; every listed file was rehashed, with no missing entry or size change. The 1,172 GF-06 source-manifest files (280,309,358 bytes) all match.
- 44 exact/current R02 Notebook source revisions were full-read; one Owner-exact GF02 review revision was rejected by R02 and is preserved as unavailable; the accessible current version is supplemental, never a substitution. GF06 terminal index plus 17 records were full-read.
- GF04 V03 independent receipt replay: exact historical receipt hash; 28 fixtures, 151,424 compatible intersections, 135,274,496 interval checks, zero mismatches/delivery failures.
- GF06 release replay: all 90 receipts and complete consumer outputs equal their historical controls; independent verifier zero mismatches. Four recovered original mathematical scripts replay to canonical JSON parity. Two fresh 14-node audit fixtures pass six independent Rust/Python comparisons including exact query failure fallback.

## Conditions and limits

Reachability does not establish evidence/entailment. Authorized typed composition is not unrestricted connectivity. GF06's loader requires DAG fixtures; general cyclic graph coverage is separate. Nonnegative weights may yield pseudometrics. Append-only/fixed-universe mutation is not arbitrary mutation. Missing coverage is not a negative scientific result. The complete real archive census, production permission/disclosure, OS/power-loss continuity, complete reclamation, physical I/O and cold-cache economics remain open. No hard process memory limit was imposed. G: belonged to another campaign and was not used; builds went to D:.

## Terminal disposition

Retain the exact reference organs; admit scoped candidate organs only under their declared contracts; archive adverse selectors and economic results; preserve mathematical inheritance independent of native wins. Shared exact acquisition and per-consumer exact scoring are the current conservative integrated synthetic reference. No representation is scientifically qualified for production. Full cost and source contracts are in the companion audit records. R02 shared Notebook working publication/readback is the available registration form; permanent Library registration is not claimed because no writer is exposed. Scientist 1 review remains pending.
"""
    write_md("ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01.md", atlas)

    handoff = """# Scientist handoff · ABYSS GF-07 · V01

## Decision

The owner authorized execution through VII-06. The audit reaches a bounded terminal disposition; scientific qualification remains **HOLD**. Please return this package to Scientist 1 for independent review, then stop. GF-08, full Dynamic Eye, production integration and real-archive qualification are not authorized by this handoff.

## Headline result

The computation deserves a portfolio of exact/scoped organs rather than a universal geometry. Keep the exact typed structural and numerical references. The GF04 independent V03 verifier receipt is byte-for-byte reproduced. GF06's 90 native receipts reproduce full outputs; 1,172 manifest hashes match. Four later recovered original GF06 mathematical scripts reproduce canonical results, while their ZIP container and earlier Dive II–V scratch controls remain unavailable. Fresh tiny GF06 controls pass all six direct/shared/common strategy outputs against an independently implemented Python BFS, exact score, ranking and witness oracle. Common-factor scoring is exact under a narrow factor contract, but the historical 3/5 timing wins became 0/5 in the same-host replay; shared exact scan remains the conservative integrated baseline.

## Evidence boundary

These are local synthetic audits and historical replays. The accessible real archive census is incomplete. Owner-exact GF02 review identity is unresolved in R02, and the current revision used in supplementary context differs. GF03 independent top-k evidence covers 81 of 108 native results. Mutable continuity is finite/process-scoped, not crash- or power-loss-safe. Physical I/O, CPU, cold cache and complete archive lifecycle costs remain unavailable. No scientific or production qualification follows from execution completion.

## Read-first materials

1. `ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01.md`
2. `GF07-CANONICAL-HYPOTHESIS-LEDGER-V01.md`
3. `GF07-PREDECESSOR-RECONCILIATION-V01.md`
4. `GF07-GF04-DOCUMENTARY-AUDIT-V01.md`
5. `GF07-ORGAN-REGISTRY-V01.json`, contracts, source manifest and compatibility matrix
6. `GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V01.json`, cost reconciliation and negative-data ledger
7. `GF07-OUTSTANDING-OBLIGATIONS-V01.md` and exact R02 readback receipt

The 28-item deliverable crosswalk maps every mandatory Owner artifact to its local path and SHA-256. Shared R02 Notebook publication revisions/readbacks are recorded separately. They are working scientific records, not a permanent Library run. Kammi V3 is not used.

## Required Scientist 1 review

Review source-pinning exception E02, the canonicality gap in GF03, all predecessor scientific HOLD boundaries, organ applicability and the actual primary R02 readbacks. Decide separately whether any organ merits later admission. Until then, retain HOLD and the archive/production/lifecycle obligations.
"""
    write_md("SCIENTIST-HANDOFF-GF07-V01.md", handoff)

    # Build full crosswalk after all named records above exist.
    mandatory = [
        ("GF07-SOURCE-PINS-V01","results/GF07-SOURCE-PINS-V01.json"),
        ("GF07-CAMPAIGN-CENSUS-V01","results/GF07-CAMPAIGN-CENSUS-V01.json"),
        ("GF07-ARTIFACT-CUSTODY-MATRIX-V01","results/GF07-ARTIFACT-CUSTODY-MATRIX-V01.json"),
        ("GF07-HISTORICAL-RECOVERY-RECEIPTS-V01","results/GF07-HISTORICAL-RECOVERY-RECEIPTS-V01.json"),
        ("GF07-PROVENANCE-ERRATA-AND-LINEAGE-V01","reports/GF07-PROVENANCE-ERRATA-AND-LINEAGE-V01.md"),
        ("GF07-CANONICAL-HYPOTHESIS-LEDGER-V01","reports/GF07-CANONICAL-HYPOTHESIS-LEDGER-V01.md"),
        ("GF07-GF04-DOCUMENTARY-AUDIT-V01","reports/GF07-GF04-DOCUMENTARY-AUDIT-V01.md"),
        ("GF07-PREDECESSOR-RECONCILIATION-V01","reports/GF07-PREDECESSOR-RECONCILIATION-V01.md"),
        ("GF07-INDEPENDENT-VERIFICATION-PLAN-V01","reports/GF07-INDEPENDENT-VERIFICATION-PLAN-V01.md"),
        ("GF07-REFERENCE-INDEPENDENCE-AUDIT-V01","reports/GF07-REFERENCE-INDEPENDENCE-AUDIT-V01.md"),
        ("GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V01","results/GF07-REPLAY-AND-FRESH-CONTROL-RECEIPTS-V01.json"),
        ("GF07-COMPLETE-COST-RECONCILIATION-V01","results/GF07-COMPLETE-COST-RECONCILIATION-V01.json"),
        ("GF07-MATCHED-BENCHMARK-RECEIPTS-V01","results/GF07-MATCHED-BENCHMARK-RECEIPTS-V01.json"),
        ("GF07-NEGATIVE-DATA-LEDGER-V01","reports/GF07-NEGATIVE-DATA-LEDGER-V01.md"),
        ("GF07-ORGAN-REGISTRY-V01","results/GF07-ORGAN-REGISTRY-V01.json"),
        ("GF07-ORGAN-SOURCE-MANIFEST-V01","results/GF07-ORGAN-SOURCE-MANIFEST-V01.json"),
        ("GF07-ORGAN-CONTRACTS-V01","reports/GF07-ORGAN-CONTRACTS-V01.md"),
        ("GF07-MATHEMATICAL-INHERITANCE-BANK-V01","reports/GF07-MATHEMATICAL-INHERITANCE-BANK-V01.md"),
        ("GF07-NEGATIVE-ORGAN-BANK-V01","reports/GF07-NEGATIVE-ORGAN-BANK-V01.md"),
        ("GF07-CAPABILITY-REGISTRY-V01","results/GF07-CAPABILITY-REGISTRY-V01.json"),
        ("GF07-ORGAN-COMPATIBILITY-MATRIX-V01","reports/GF07-ORGAN-COMPATIBILITY-MATRIX-V01.md"),
        ("GF07-ARCHITECTURAL-REQUIREMENT-CROSSWALK-V01","reports/GF07-ARCHITECTURAL-REQUIREMENT-CROSSWALK-V01.md"),
        ("GF07-DYNAMIC-EYE-INHERITANCE-MAP-V01","reports/GF07-DYNAMIC-EYE-INHERITANCE-MAP-V01.md"),
        ("GF07-OUTSTANDING-OBLIGATIONS-V01","reports/GF07-OUTSTANDING-OBLIGATIONS-V01.md"),
        ("GF07-ARCHIVE-CENSUS-FUTURE-CONTRACT-V01","reports/GF07-ARCHIVE-CENSUS-FUTURE-CONTRACT-V01.md"),
        ("GF07-SEVEN-CAMP-EXIT-RECEIPT-V01","results/GF07-SEVEN-CAMP-EXIT-RECEIPT-V01.json"),
        ("ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01","reports/ABYSS-OUR-SPACE-TERMINAL-ATLAS-V01.md"),
        ("SCIENTIST-HANDOFF-GF07-V01","reports/SCIENTIST-HANDOFF-GF07-V01.md")
    ]
    crosswalk = {"schema":"gf07.deliverable-crosswalk.v1","mandatory_deliverables":len(mandatory),
                 "items":[{"id":name,"path":path,"bytes":(ROOT/path).stat().st_size,
                           "sha256":sha(ROOT/path),"state":"PRESENT_LOCAL"} for name,path in mandatory],
                 "registration_note":"Shared R02 Notebook working publication and exact readback are VII-06 evidence; permanent Library registration remains unavailable unless a native R02 writer is exposed."}
    write_json("GF07-DELIVERABLE-CROSSWALK-V01.json", crosswalk)
    print(json.dumps({"mandatory_deliverables":len(mandatory),"all_present":all((ROOT/p).is_file() for _,p in mandatory),
                      "organ_count":len(organs),"source_pin_count":len(pins["records"]),
                      "custody_entries":custody["entries"],"census_campaigns":len(census["campaigns"])},separators=(",",":")))


if __name__ == "__main__":
    main()
