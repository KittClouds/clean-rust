import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / "reports"
RESULTS = ROOT / "results"
REPORTS.mkdir(exist_ok=True)
RESULTS.mkdir(exist_ok=True)

def read_json(path):
    return json.loads(path.read_text(encoding="utf-8"))

def write_json(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")

def run_output(prefix):
    candidates = sorted((ROOT / "resource" / "runs").glob(f"{prefix}*/stdout.log"))
    if not candidates:
        raise FileNotFoundError(prefix)
    return json.loads(candidates[-1].read_text(encoding="utf-8"))

def main():
    parity = read_json(RESULTS / "INDEPENDENT-PARITY-V02.json")
    sparse = read_json(RESULTS / "SPARSE-IDENTITY-PARITY-V01.json")
    ledger = read_json(ROOT / "resource" / "RESOURCE-LEDGER-V01.json")
    usage = [json.loads(line) for line in (ROOT / "resource" / "USAGE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines() if line]
    economics = {name: run_output(f"economics-{name.lower()}-") for name in ("DEV", "SELECT", "STRESS")}

    econ = {
        "schema": "CHIASMA-F01R-COMPLETE-COST-FRONTIER-V01",
        "campaign": "abyss-chiasma-folded-eye-f01-r-v01",
        "qualification": "HOLD",
        "measurement_scope": "warm resident Rust kernel; paired, counterbalanced 24 rounds over 48 frozen cases per population",
        "populations": {},
        "excluded_costs": ["producer receipt admission", "independent checker runtime", "serialization and hashing", "cold or file-backed reads", "authentication", "evidence delivery", "permission and generation validation", "persistent summary construction and invalidation"],
        "resource_usage": {
            "ceiling_cpu_seconds": ledger["cpu_ceiling_seconds"],
            "charged_cpu_seconds_including_opening_debit": ledger["cumulative_cpu_upper_seconds"],
            "remaining_cpu_seconds": ledger["remaining_cpu_seconds"],
            "ceiling_wall_seconds": ledger["wall_ceiling_seconds"],
            "charged_wall_seconds_including_opening_debit": ledger["cumulative_wall_upper_seconds"],
            "remaining_wall_seconds": ledger["remaining_wall_seconds"],
            "max_sampled_process_rss_bytes": max((r.get("peak_rss_bytes", 0) or 0) for r in usage),
            "rss_ceiling_bytes": ledger["aggregate_rss_ceiling_bytes"],
            "max_logical_processors": ledger["max_logical_processors"],
            "target_directory": ledger["target_directory"],
            "g_disposition": ledger["g_drive_disposition"],
            "guarded_runs": len(usage)
        },
        "interpretation": "These are observed kernel timings and logical operation counts. They do not establish complete acquisition or lifecycle savings."
    }
    for name, r in economics.items():
        econ["populations"][name] = {
            "rows": r["rows"], "paired_rounds": r["rounds"], "observations_per_arm": r["observations_per_arm"],
            "direct_update_ns_p50": r["direct_update_ns_p50"], "direct_update_ns_p95": r["direct_update_ns_p95"],
            "incremental_update_ns_p50": r["incremental_update_ns_p50"], "incremental_update_ns_p95": r["incremental_update_ns_p95"],
            "initial_exact_acquisition_ns_p50": r["initial_exact_acquisition_ns_p50"],
            "direct_products_per_update_mean": r["direct_products_per_update_mean"],
            "incremental_products_per_update_mean": r["incremental_products_per_update_mean"],
            "cached_accumulator_bytes": r["cached_accumulator_bytes"],
            "retained_source_bytes_per_row_mean": r["retained_source_bytes_per_row_mean"],
            "relative_p50": round(r["incremental_update_ns_p50"] / r["direct_update_ns_p50"], 4),
            "scope": r["timing_scope"]
        }
    write_json(RESULTS / "COMPLETE-ECONOMIC-FRONTIER-V01.json", econ)

    hypotheses = {
        "schema": "CHIASMA-F01R-HYPOTHESIS-DISPOSITION-V01", "qualification": "HOLD",
        "dispositions": [
            {"id":"TS-H01","disposition":"PARTIALLY_SUPPORTED","evidence":"Native endpoint factorization uses an explicit latent b-anchor and refuses score-only anchors; 58,310 independent integer containment cases and the a:0->1->0 control. Full asynchronous pair transport and anchor lifecycle are not implemented."},
            {"id":"TS-H02","disposition":"SUPPORTED_WITHIN_TESTED_SCOPE","evidence":"576- and 640-bit exact candidates matched an independent Fraction oracle on 144 frozen rows, including dimension 768; 0 exact-score and RN32 mismatches. Sparse edit paths avoid full current-dot evaluation after initial anchor acquisition. Not universal beyond finite f32 inputs/dimension<=768."},
            {"id":"TS-H03","disposition":"PARTIALLY_SUPPORTED","evidence":"Fixed-width native RN32 error and overflow guard passed boundary controls; 6,000 independently checked certified pairs and the known common-translation tie were refused. No persistent field summary, membership invalidation, or full selector integration."},
            {"id":"TS-H04","disposition":"SUPPORTED_WITHIN_TESTED_SCOPE","evidence":"Native active-segment formula and independent brute-force corner enumeration agree on 200 fixtures, m={2,4,8,16,32}, 2 event steps x 2 coordinates, 16 corners each. Exactness is only for independent rectangular event increments."},
            {"id":"TS-H05","disposition":"PARTIALLY_SUPPORTED","evidence":"The candidate checks that the pivot is the weakest winner before using it; a 99.5 outsider against a 99 pivot is refused and a 98 outsider passes. Interval separator graphs and transitive certificates remain unimplemented."},
            {"id":"TS-H06","disposition":"PARTIALLY_SUPPORTED","evidence":"Dropped-channel L1 radius primitive passed 509,710 exact box assignments across 500 scenarios. Dynamic channel lifecycle, policy comparison, repeated condensation and adaptive rebase remain unimplemented."},
            {"id":"TS-H07","disposition":"PARTIALLY_SUPPORTED","evidence":"Contract-keyed interval intersection returns [3,4] for compatible [0,4] and [3,9], and INCONSISTENT for empty intersection. Selection, provenance equivalence, revocation and cost-aware acquisition are not implemented."},
            {"id":"TS-H08","disposition":"BLOCKED","evidence":"No integrated observer joins exact sparse transport, bounded residuals, evidence applicability and mutation receipts."},
            {"id":"TS-H09","disposition":"BLOCKED","evidence":"No shared producer-admission substrate or multi-consumer admission accounting was constructed."},
            {"id":"TS-H10","disposition":"PARTIALLY_SUPPORTED","evidence":"Kernel timing, arithmetic operation counts, initial acquisition, fixed payload and campaign resources are reported. Integrated fallback, acquisition, checker, persistence, authentication and delivery economics are unavailable."}
        ]
    }
    write_json(RESULTS / "HYPOTHESIS-DISPOSITION-V01.json", hypotheses)

    negatives = {
        "schema":"CHIASMA-F01R-NEGATIVE-DATA-LEDGER-V01", "qualification":"HOLD",
        "items":[
            {"id":"ND-01","kind":"OBSERVED_ADVERSE","finding":"DEV warm incremental update p50 was 500 ns versus 300 ns direct; initial exact acquisition p50 300 ns. This comparator has no measured economic advantage there."},
            {"id":"ND-02","kind":"OBSERVED_NONWIN","finding":"SELECT p50 was 900 ns for both arms; incremental p95 1,400 ns versus 1,300 ns direct. No selective economics advantage was established."},
            {"id":"ND-03","kind":"OBSERVED_POTENTIAL_REGIME","finding":"STRESS incremental p50 600 ns versus 700 ns direct and p95 1,100 ns versus 18,600 ns; 0.7 us initial acquisition was measured. Warm kernel only; not an end-to-end or robust lifecycle win."},
            {"id":"ND-04","kind":"OBSERVED_LIMITATION","finding":"Exact RN32 strict-order guard deliberately refuses insufficient margin and overflow-domain cases; refusal is absence of a certificate, not evidence that order changed."},
            {"id":"ND-05","kind":"OBSERVED_INCONSISTENCY_CONTROL","finding":"Compatible interval inputs with empty intersection return INCONSISTENT, never a point estimate."},
            {"id":"ND-06","kind":"FAILED_ATTEMPT_REPAIRED","finding":"Initial pivot test expected 99.5 to lose against 99; the test expectation was wrong. Preserved A001, corrected fixture, reran native tests."},
            {"id":"ND-07","kind":"FAILED_RUNNER_REPAIRED","finding":"V01 runner finalization failed after freeze-population process exited successfully. Journal and output survived; resource debit reconciled; V02 runner passed smoke and subsequent guarded runs."},
            {"id":"ND-08","kind":"FAILED_BUILD_REPAIRED","finding":"A Rust endpoint test initially had an unmatched brace and cargo exited 101. Failed journal/log preserved; syntax corrected and 15 tests passed, followed by expanded arithmetic controls."},
            {"id":"ND-09","kind":"FAILED_RECEIPT_ASSEMBLY_REPAIRED","finding":"The initial build-receipt script assumed every resource journal row had run_id and exited when it reached the opening-debit row. No scientific output was changed; the script now filters for run rows and completed successfully."},
            {"id":"ND-10","kind":"UNAVAILABLE_EVIDENCE","finding":"Historical F01 A001/A002 source and result artifacts were not recovered; no historical replay or historical executable identity is claimed."},
            {"id":"ND-11","kind":"UNRESOLVED_LINEAGE","finding":"Exact BCI03 Sahasraksha and V-A Notebook revisions remain unresolved in this pass; no inheritance claim is made."},
            {"id":"ND-12","kind":"UNAVAILABLE_EVIDENCE","finding":"Living Eye V02 remains unavailable evidence; no recovery or verification claim is made."},
            {"id":"ND-13","kind":"NOT_PERFORMED","finding":"Full H0-H5 integrated A003 precursor, permission revocation, receipt admission, transition-stream integrity, acquisition fallback economics, cold I/O and authentication economics were not run."},
            {"id":"ND-14","kind":"NOT_PERFORMED","finding":"No candidate population reroll occurred. Existing frozen DEV/SELECT/STRESS populations remain the tested populations."}
        ]
    }
    write_json(RESULTS / "NEGATIVE-DATA-LEDGER-V01.json", negatives)

    phases = {
        "schema":"CHIASMA-F01R-PHASE-EXIT-RECEIPTS-V01", "terminal_status":"PARTIAL__A003_INTEGRATED_OBSERVATORY_NOT_COMPLETE", "qualification":"HOLD",
        "phases":[
            {"phase":"A","status":"CLOSED_WITH_SCOPED_DEFERRALS","receipt":"PHASE-A-GATE-RECEIPT-V01.json","basis":"Contracts and populations frozen; A001/A002 historical artifacts unavailable; BCI03 exact pins unresolved."},
            {"phase":"B","status":"PARTIAL","evidence":"cert.rs endpoint_factorized_interval; explicit latent anchor; 58,310 independent integer cases; no full asynchronous pair portfolio."},
            {"phase":"C","status":"PARTIAL","evidence":"fixed.rs exact 576/640-bit product-grid arithmetic, sparse replacement updates, independent parity, identity cost study and expanded limb/cancellation tests; arbitrary-precision performance and EFT arms not measured."},
            {"phase":"D","status":"PARTIAL","evidence":"Native strict_rn32_order_guard primitive, exact subnormal/binade/overflow boundaries, independent pair checks. Persistent field summary and invalidation not implemented."},
            {"phase":"E","status":"PARTIAL","evidence":"Active-segment support native primitive and independent small exhaustive controls; pivot primitive only. General compatible top-k certificate graph absent."},
            {"phase":"F","status":"PARTIAL","evidence":"Dropped-channel allowance and containment checks; no live channel store, policy frontier, rebase or lifecycle."},
            {"phase":"G","status":"PARTIAL","evidence":"Contract-keyed intersection, refusal and inconsistency controls; full historical selection/revocation/recovery absent."},
            {"phase":"H","status":"NOT_RUN","evidence":"Integrated A003 H0-H5 comparison not constructed; do not claim terminal precursor completion."}
        ]
    }
    write_json(RESULTS / "PHASE-EXIT-RECEIPTS-V01.json", phases)

    organs = {
        "schema":"CHIASMA-F01R-COMPUTATIONAL-ORGAN-DISPOSITION-V01", "qualification":"HOLD",
        "organs":[
            {"name":"Fixed576 exact accumulator","disposition":"EVALUATED_NATIVE_CANDIDATE","scope":"Finite binary32 products, dimensions <=768; exact fixed 2^-298 grid; 72 B state."},
            {"name":"Fixed640 exact accumulator","disposition":"EVALUATED_NATIVE_COMPARATOR","scope":"Same grid and tested populations; 80 B state; no measured advantage over 576-bit candidate."},
            {"name":"Sparse signed replacement transport","disposition":"EVALUATED_NATIVE_CANDIDATE","scope":"Exact change formula over sorted validated edit sets; producer evidence admission not included."},
            {"name":"Endpoint factorized interval","disposition":"LIMITED_EXACT_PRIMITIVE","scope":"Requires exact admitted historical latent b-anchor and bounded delta_b."},
            {"name":"Asynchronous multi-observation support","disposition":"EXACT_MATHEMATICAL_PRIMITIVE","scope":"Independent rectangular event-increment domain; native construction and brute-force controls bounded."},
            {"name":"Strict RN32 margin guard","disposition":"LIMITED_EXACT_PRIMITIVE","scope":"Caller supplies sound strict margin and common magnitude envelope; no persistent field summary."},
            {"name":"Weakest-winner pivot","disposition":"LIMITED_EXACT_PRIMITIVE","scope":"Exact scalar total order only; pivot eligibility must be independently established."},
            {"name":"Dropped-channel L1 allowance","disposition":"EXACT_MATHEMATICAL_PRIMITIVE","scope":"Simple box remainder; no dynamic condensation lifecycle."},
            {"name":"Contract-keyed interval portfolio","disposition":"LIMITED_EXACT_PRIMITIVE","scope":"Intersection/empty-intersection/refusal only; caller-supplied interval provenance not independently authenticated."},
            {"name":"Shared mutation producer / receipt admission","disposition":"UNAVAILABLE_CONSTRUCTION","scope":"Not implemented."},
            {"name":"Persistent rounding field summary","disposition":"UNAVAILABLE_CONSTRUCTION","scope":"Not implemented."},
            {"name":"Integrated H0-H5 observer and adaptive rebase","disposition":"UNAVAILABLE_CONSTRUCTION","scope":"Not implemented."}
        ]
    }
    write_json(RESULTS / "COMPUTATIONAL-ORGAN-DISPOSITION-V01.json", organs)

    failures = {
        "schema":"CHIASMA-F01R-FAILURE-REGISTER-V01",
        "preserved_attempts":[
            {"id":"A001","path":"attempts/A001/ATTEMPT-RECEIPT.json","result":"pivot fixture expectation failed; repaired test; predecessor files preserved"},
            {"id":"RUNNER-V01","path":"resource/RUNNER-V01-FAILURE-RECEIPT.json","result":"finalization property error after process exit; V02 runner repaired and used"},
            {"id":"NATIVE-ENDPOINT-SYNTAX","run_glob":"resource/runs/native-sentinel-endpoint-tests-v02-*","result":"cargo exit 101 on syntax error; exact run journal and logs retained; successor repair passed"},
            {"id":"RECEIPT-ASSEMBLER-V01","run_glob":"resource/runs/record-build-and-test-receipts-v01-*","result":"initial report script failed on the opening debit row which has no run_id; code repaired, retry passed, no science output mutated"}
        ],
        "failure_interpretation":"Failures remain in the ledger and are not silently removed from the campaign history."
    }
    write_json(RESULTS / "FAILURE-REGISTER-V01.json", failures)

    (REPORTS / "ARITHMETIC-ROUNDING-PROOF-V01.md").write_text("""# Arithmetic and rounding proof report\n\n## Contract\n\nFinite binary32 values decode exactly as signed integer mantissa times 2^-149. Their products lie on the 2^-298 grid. For dimension at most 768, a complete score has magnitude below 768 * 2^554 < 2^564 grid units. The 576-bit signed candidate therefore has over 11 bits of headroom over this bound; the 640-bit candidate is retained as a comparator. Sparse updates stage all arithmetic before committing, validate sorted unique finite edits, and check signed overflow.\n\nThe consumer starts from one exact acquired score and changes only touched coordinates. The candidate uses two exact products per changed union coordinate. It does not recompute the current full dot in the update routine. Exact replacement and signed-delta identities both matched independent rational arithmetic on all 144 frozen rows; see `results/SPARSE-IDENTITY-PARITY-V01.json`.\n\n## Delivered binary32 guard\n\nLet K be the integer score magnitude in units of 2^-298, and h=floor(log2 K). A conservative nearest-even error bound in grid units is E=2^max(148,h-24), where 2^148 is half a subnormal ULP. The exact overflow midpoint is 2^128-2^103, or 2^426-2^401 grid units. The native guard certifies strict delivered order only when the caller provides a positive real-score margin delta, a common magnitude envelope M below that overflow midpoint, and delta > 2E(M). Otherwise it refuses. This is a sufficient condition, not a necessary one.\n\nNative tests cover subnormal, normal transition, binade representatives, finite overflow boundary, strict threshold behavior and negative signed comparison. The named common-translation tie at 1 and 1+2^-25 is refused. The independent Fraction checker verified 6,000 certified exact-grid pairs with zero ties or reversals. A persistent field summary, eligibility invalidation and identity-tie certificate path were not implemented.\n\n## Verification\n\nThe frozen populations contain 144 rows across DEV, SELECT and STRESS, dimensions up to 768. Independent Python Fraction scores and an independent integer nearest-even rounder produced zero mismatches for both 576-bit and 640-bit outputs and delivered RN32 bits. The native suite also covers max finite operands, minimum subnormals, negative underflow, simultaneous query/item changes, 10,000 alternating maximum-product cancellations, and carry/borrow at every 32-bit limb boundary in both widths.\n\nThis evidence is finite and synthetic; it does not establish correctness for non-binary32 sources or dimensions above 768. Historical A001/A002 scripts and outputs were unavailable, so no historical replay is claimed.\n""", encoding="utf-8")

    (REPORTS / "OSCILLATION-HISTORICAL-ANCHOR-ATLAS-V01.md").write_text("""# Oscillation and historical-anchor atlas\n\nThe endpoint identity is exact only when the latent historical anchor is admitted. `endpoint_factorized_interval` therefore takes `Option<b_anchor>` and returns `RefusedAnchorUnavailable` when the caller has only an exact score anchor. It encloses `(a_t-a_a) M b_a + a_t M (b_t-b_a)` using the supplied interval for `b_t-b_a`; negative sensitivity reverses the endpoint products before forming the enclosure.\n\nOn the oscillation control a:0->1->0, the naive path sum is 2 while the live endpoint allowance is 0 when the admitted historical b-anchor is zero. When that latent anchor is unknown, the native primitive refuses. A bounded exhaustive native check covered 58,310 direct integer endpoint outcomes with zero containment failures.\n\nThis is a limited scalar bilinear primitive. It does not implement the full two-eye asynchronous bound, multiple mixed-regime anchors, branch lineage, or historical permission and revocation. The previous homogeneous max-prefix result remains within its original contract only.\n""", encoding="utf-8")

    (REPORTS / "SUPPORT-TOPK-REPORT-V01.md").write_text("""# Many-eyed support and top-k report\n\nFor admitted linear observations, the native support routine activates each sensitivity only after its anchor and sums absolute active sensitivity times the rectangular event radius. The independent reference enumerated all 16 event-corner assignments for 200 two-step, two-coordinate fixtures, spread across m=2,4,8,16,32. The formula and brute-force maxima matched in every case. Exactness is limited to independent rectangular event increments; additional hidden-world conditioning is outside this result.\n\nThe weakest-winner pivot primitive first establishes that the proposed pivot is actually weakest among supplied winners, then checks each challenger against that pivot under the scalar score/id order. The 99.5 versus 99 trap is refused, while a score-98 challenger is excluded. It does not verify outsider-population completeness, uncertain score intervals, contract compatibility, transitive proof graphs, or eligibility authority.\n\nNo general separator, transitive certificate graph, adaptive acquisition policy, or complete top-k evidence delivery was implemented.\n""", encoding="utf-8")

    (REPORTS / "CONDENSATION-PORTFOLIO-REPORT-V01.md").write_text("""# Condensation and anchor-portfolio report\n\nThe exact dropped-channel primitive charges a private L1 remainder by sum(|w_k|*radius). An independent checker tested 500 seeded scenarios and enumerated 509,710 concrete integer box assignments; no containment violation occurred. This establishes the simple box allowance, not a channel manager. No channel-budget policy, sensitivity-ranked dropping, grouped correlation retention, retirement/reintroduction, repeated condensation, or adaptive rebase experiment ran.\n\nThe anchor portfolio intersects intervals only when all inputs share task, branch, arithmetic, generation, scope and population keys and are marked permitted and current. Compatible [0,4] and [3,9] yield [3,4]; empty intersections yield INCONSISTENT; stale or disallowed entries refuse. These are caller-provided metadata checks, not independently authenticated receipts. Cost-aware anchor selection, revocation recovery, dormant-anchor activation and mixed-branch controls remain open.\n""", encoding="utf-8")

    (REPORTS / "PRODUCER-CONSUMER-ACCOUNTING-V01.md").write_text("""# Producer, consumer and checker accounting\n\n## Measured native comparison\n\nA warm-resident Rust kernel benchmark used 48 frozen rows per population, 24 paired and counterbalanced rounds, and 1,152 observations per arm. The exact direct arm recomputed a current dot; the incremental arm began from an exact anchor, applied sorted sparse edits, and held a 72-byte accumulator. Exact output parity is established separately by the Fraction checker.\n\n| Population | Direct p50 / p95 | Incremental p50 / p95 | Products per update, direct / incremental | Initial exact acquisition p50 |\n|---|---:|---:|---:|---:|\n| DEV | 300 / 1,200 ns | 500 / 1,000 ns | 14 / 9 | 300 ns |\n| SELECT | 900 / 1,300 ns | 900 / 1,400 ns | 20 / 13 | 1,000 ns |\n| STRESS | 700 / 18,600 ns | 600 / 1,100 ns | 202 / 12 | 700 ns |\n\nThe medians are sub-microsecond warm-kernel observations and are sensitive to host scheduling. DEV is slower incrementally; SELECT ties at p50; STRESS shows a promising p50 and p95 result. No general winner or complete break-even claim follows.\n\n## Logical arithmetic identities\n\nOn all 144 rows, independent Fraction arithmetic verified `Q*X-q*x = (Q-q)*x + Q*(X-x)` coordinate-wise and at the score level. Product counts for replacement versus signed-delta forms were: DEV 434 vs 282; SELECT 658 vs 391; STRESS 584 vs 340. These are logical arithmetic counts, not a benchmark of a second native kernel.\n\n## Cost boundary\n\nCharged and measured: initial exact score acquisition, fixed accumulator bytes, source-row bytes, timed warm update kernels, test/checker CPU and RSS, resource ceilings and failure attempts. Not measured: producer admission, shared-source amortization, receipt/provenance checks, serialization, hashing, authentication, cold/file-backed I/O, actual disk traffic, evidence delivery, permission revocation, persistent summary construction/invalidation, recovery and lifecycle mutation.\n\nNo SIMD or external performance crates were added: the candidate is std-only and offline, and the exact integer carry chain is dependent across limbs. No mmap arm ran because this comparison was explicitly warm-resident.\n""", encoding="utf-8")

    (REPORTS / "COMPLETE-ECONOMIC-FRONTIER-V01.md").write_text("""# Complete economics frontier (bounded kernel evidence)\n\nThe JSON companion records all three populations, 24 paired rounds, p50/p95 timings, logical products, 72-byte cached accumulator, source bytes, and initial exact acquisition. The measurements cover warm resident update kernels only.\n\nDEV has no favorable per-update economics; incremental p50 is 200 ns slower. SELECT has equal p50 but a 100 ns worse incremental p95 and a measured 1 us initial acquisition. STRESS has a 100 ns lower incremental p50 and 17.5 us lower observed p95, with 0.7 us initial exact acquisition. Under a simple p50-only arithmetic, a 0.7 us fixed acquisition divided by 0.1 us per-update difference is about seven updates; this is only a conditional kernel estimate, not a validated lifecycle break-even because construction, source reads, checking, mutation, evidence delivery and storage were excluded.\n\nThe final exact resource totals are maintained in `resource/RESOURCE-LEDGER-V01.json`; per-run admissions, measurements, failures and conservative debits are in `resource/USAGE-LEDGER-V01.jsonl`. The largest sampled process RSS in the journal is below 20 MB. RSS samples are observations; the campaign guard applies its 2 GiB job limit. D: was the admitted target because G: was unavailable; no G: writes occurred.\n""", encoding="utf-8")

    (REPORTS / "F02-ENTRY-CONTRACT-PROPOSAL-V01.md").write_text("""# Proposed F02 entry contract\n\nF02 may inherit only these scoped successor results after independent review: (1) exact 576-bit binary32 product-grid score arithmetic for dimensions <=768; (2) exact sparse replacement update with sorted, unique, finite edit sets and explicit overflow refusal; (3) the RN32 sufficient guard `delta > 2E(M)` below the exact overflow midpoint, with caller-owned sound margin and magnitude envelopes; (4) endpoint factorization only when the latent historical anchor is explicitly admitted; (5) exact rectangular asynchronous support over independent event increments; (6) dropped-channel L1 remainder; and (7) contract-keyed interval intersection/refusal.\n\nF02 must not inherit the unavailable historical A001/A002 replay, BCI03/Sahasraksha or V-A pins, Living Eye V02, a persistent selector summary, shared producer admission, channel lifecycle/rebase, general top-k proof graph, authenticated receipts, or integrated H0-H5 economics. No production use is implied.\n\nBefore broad A003 claims, a successor must implement and independently check producer transition receipts; exact identity, branch, generation and authority binding; persistent rounding-summary construction/invalidation; complete multi-anchor asynchronous relational certificates; channel condensation and rebase; revocation and alternative-anchor recovery; and matched H0-H5 observer outcomes including no-op/deny/fallback controls and complete cost boundaries. Frozen confirmation populations must remain distinct from DEV.\n""", encoding="utf-8")

    (REPORTS / "SCIENTIST-HANDOFF-V01.md").write_text("""# Scientist handoff · F01-R Operation Tempered Sight\n\n**Disposition:** `PARTIAL__A003_INTEGRATED_OBSERVATORY_NOT_COMPLETE`  \n**Qualification:** HOLD  \n**Campaign:** `abyss-chiasma-folded-eye-f01-r-v01`\n\n## Result\n\nF01-R established scoped native and independent-reference evidence for exact fixed-width binary32 score continuation, explicit-anchor endpoint factorization, rectangular multi-observation support, a conservative RN32 strict-order primitive, dropped-channel box allowances and contract-keyed interval intersection. DEV/SELECT/STRESS remained frozen before candidate evaluation. Both 576-bit and 640-bit scores matched the independent Fraction oracle on 144 native rows with zero exact-score, delivered-RN32 or identity mismatches.\n\nThe 576-bit body uses 72 bytes per cached score and 640-bit comparator uses 80 bytes. Warm incremental economics are workload-dependent: DEV loses, SELECT ties at p50, STRESS improves in the measured kernel. This is insufficient to claim complete selective-acquisition or lifecycle advantage.\n\n## Critical limits\n\nA001/A002 historical source and result artifacts remain unavailable; no replay is claimed. Exact BCI03/Sahasraksha and V-A pins remain unresolved. Living Eye V02 is unavailable. The campaign did not build producer receipt admission, shared transition-stream checking, a persistent rounding field summary, dynamic channel lifecycle/rebase, complete anchor recovery/revocation, or integrated H0-H5 arms. Therefore this does not meet the full hardened A003 terminal request and is not ready to enter F02 without a separately reviewed completion or scope amendment.\n\n## Review pointers\n\nStart with `results/PHASE-EXIT-RECEIPTS-V01.json`, `results/HYPOTHESIS-DISPOSITION-V01.json`, `results/NEGATIVE-DATA-LEDGER-V01.json`, `results/COMPLETE-ECONOMIC-FRONTIER-V01.json`, and `results/ARTIFACT-SHA256-MANIFEST-V01.json`. Independent implementation evidence is in `scripts/verify_native_v02.py` and `scripts/verify_sparse_identities.py`; native implementation is in `src/fixed.rs` and `src/cert.rs`. Failed attempts are preserved under `attempts/` and `resource/runs/`.\n""", encoding="utf-8")

    print(json.dumps({"written": ["COMPLETE-ECONOMIC-FRONTIER-V01.json","HYPOTHESIS-DISPOSITION-V01.json","NEGATIVE-DATA-LEDGER-V01.json","PHASE-EXIT-RECEIPTS-V01.json","COMPUTATIONAL-ORGAN-DISPOSITION-V01.json","FAILURE-REGISTER-V01.json","ARITHMETIC-ROUNDING-PROOF-V01.md","OSCILLATION-HISTORICAL-ANCHOR-ATLAS-V01.md","SUPPORT-TOPK-REPORT-V01.md","CONDENSATION-PORTFOLIO-REPORT-V01.md","PRODUCER-CONSUMER-ACCOUNTING-V01.md","COMPLETE-ECONOMIC-FRONTIER-V01.md","F02-ENTRY-CONTRACT-PROPOSAL-V01.md","SCIENTIST-HANDOFF-V01.md"]}, sort_keys=True))

if __name__ == "__main__":
    main()
