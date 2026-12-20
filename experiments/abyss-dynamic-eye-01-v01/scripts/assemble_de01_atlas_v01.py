"""Assemble the bounded Dynamic Eye terminal evidence packet from frozen outputs."""

from __future__ import annotations

import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / "reports"
RESULTS = ROOT / "results"
NATIVE_PATH = RESULTS / "DE01-NATIVE-RESULTS-FINAL-V01.json"
REFERENCE_PATH = RESULTS / "DE01-INDEPENDENT-REFERENCE-RESULTS-FINAL-V01.json"
PARITY_PATH = RESULTS / "DE01-INDEPENDENT-PARITY-RECEIPT-FINAL-V01.json"
RESOURCE_PATH = RESULTS / "attempts" / "run-FINAL-V01-resource.json"


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def write_report(name: str, body: str) -> Path:
    REPORTS.mkdir(parents=True, exist_ok=True)
    path = REPORTS / name
    path.write_text(body.rstrip() + "\n", encoding="utf-8", newline="\n")
    return path


def pct_saved(new: int, old: int) -> float:
    return round(100.0 * (1.0 - new / old), 1) if old else 0.0


def main() -> None:
    native = read_json(NATIVE_PATH)
    reference = read_json(REFERENCE_PATH)
    parity = read_json(PARITY_PATH)
    resource = read_json(RESOURCE_PATH)

    grouped = defaultdict(Counter)
    for fixture in native["numeric"]:
        c = grouped[fixture["role"]]
        c["fixtures"] += 1
        c["tasks"] += fixture["task_count"]
        c["B0_cpu"] += fixture["B0_direct"]["total_cpu_ns"]
        c["B1_cpu"] += fixture["B1_shared_exact"]["total_cpu_ns"]
        c["B0_bytes"] += fixture["B0_direct"]["logical_source_bytes"]
        c["B2_bytes"] += fixture["B2_fixed"]["total_logical_source_bytes_including_index"]
        c["B3_bytes"] += fixture["B3_adaptive"]["total_logical_source_bytes_including_index"]
        c["B2_cpu"] += sum(t["B2_fixed"]["cpu_ns"] for t in fixture["tasks"])
        c["B3_cpu"] += sum(t["B3_adaptive"]["cpu_ns"] for t in fixture["tasks"])
        c["B4_hits"] += fixture["B4_exact_query_cache"]["hit_count"]
        c["B4_payload"] += fixture["B4_exact_query_cache"]["retained_payload_bytes"]
    total = sum(grouped.values(), Counter())
    role_rows = []
    for role, c in grouped.items():
        role_rows.append(
            f"| {role} | {c['fixtures']} | {c['tasks']} | {c['B0_cpu'] / 1e6:.3f} | "
            f"{c['B1_cpu'] / 1e6:.3f} | {c['B2_cpu'] / 1e6:.3f} | {c['B3_cpu'] / 1e6:.3f} | "
            f"{pct_saved(c['B3_bytes'], c['B0_bytes']):.1f}% | {pct_saved(c['B3_bytes'], c['B2_bytes']):.1f}% |"
        )
    role_table = "\n".join(role_rows)

    planner_rows = []
    for item in native["planners"]:
        if item["status"] == "EXACT_PLAN":
            adaptive = item["adaptive_expected_cost_num"] / item["expected_cost_den"]
            fixed = item["fixed_expected_cost_num"] / item["expected_cost_den"]
            planner_rows.append(
                f"| {item['id']} | {item['world_count']} | {adaptive:g} | {fixed:g} | "
                f"{(1-adaptive/fixed)*100:.1f}% | EXACT_PLAN |"
            )
        else:
            planner_rows.append(
                f"| {item['id']} | {item['world_count']} | — | — | — | {item['status']} |"
            )
    planner_table = "\n".join(planner_rows)

    cell_rows = []
    for item in native["atlas"]:
        cell_rows.append(
            f"| {item['id']} | {item['critical_point_count']} | {item['interior_critical_points']} | "
            f"{item['boundary_points']} | {len(item['cells'])} |"
        )
    cell_table = "\n".join(cell_rows)

    refinement_rows = []
    for case in native["executable_refinement"]["cases"]:
        costs = {p["result"]["policy"]: p for p in case["policies"]}
        oracle = case["oracle"]["minimum_cost"]
        row = [case["role"], str(case["candidate_count"]), str(oracle)]
        for policy in ("fixed-id-order", "widest-interval", "unresolved-comparison-count", "cost-aware-ambiguity", "setup-aware-ambiguity"):
            result = costs[policy]
            row.append(f"{result['result']['cost']} (+{result['regret_vs_ex_post_lower_bound']})")
        refinement_rows.append("| " + " | ".join(row) + " |")
    refinement_table = "\n".join(refinement_rows)

    cut_rows = []
    for item in native["refinement_cut"]["cases"]:
        cut_rows.append(
            f"| {item['seed']} | {item['min_cut_cost']} | {item['exhaustive_cost']} | "
            f"{'PASS' if item['match'] else 'FAIL'} |"
        )
    cut_table = "\n".join(cut_rows)

    mutation_rows = []
    for m in native["mutations"]:
        if m["status"] == "COMPLETE_DELTA_REPAIR":
            mutation_rows.append(
                f"| {m['id']} | {len(m['changed_ids'])} | {len(m['repaired_ids'])} | "
                f"{len(m['retained_score_entries']) if isinstance(m['retained_score_entries'], list) else m['retained_score_entries']} | parity={m['parity']} |"
            )
        else:
            mutation_rows.append(f"| {m['id']} | — | — | — | {m['status']} |")
    mutation_table = "\n".join(mutation_rows)

    policy_rows = []
    for case in native["executable_refinement"]["cases"]:
        for p in case["policies"]:
            r = p["result"]
            policy_rows.append(
                f"| {case['role']} | {r['policy']} | {p['source_reads']} | {p['logical_source_bytes']} | "
                f"{r['cost']} | {r['setup_cost']} | {p['regret_vs_ex_post_lower_bound']} | {p['cpu_ns']/1e6:.3f} |"
            )
    policy_table = "\n".join(policy_rows)

    selector_costs = []
    for case in native["executable_refinement"]["cases"]:
        best = min(p["result"]["cost"] for p in case["policies"])
        selector_costs.append(f"{case['role']}: best executable cost {best}; ex-post lower bound {case['oracle']['minimum_cost']}")

    summary = f"""# DE-01 Selective Observation Atlas

**Campaign:** `abyss-dynamic-eye-01-v01` · **Execution:** bounded synthetic PASS · **Qualification:** HOLD

The integrated task is exact relationship-filtered ordered top-k with exact integer scores, canonical ID tie order, typed witnesses, full candidate-scope coverage and generation binding. The four frozen scales contain seven numeric families each: DEV 128, SELECT 1,024, SCALE-4096 4,096 and STRESS 16,384 objects; dimension 32; 8 queries × 3 consumers per fixture.

The final native run covers {len(native['numeric'])} fixture/population combinations and {sum(f['task_count'] for f in native['numeric'])} consumer-query tasks. The independent Python oracle reports {parity['all_mismatch_count']} mismatches. Selective and shared source scoring preserves typed scope filters; the common score pass sees only the union of explicitly permitted candidate IDs and excludes decoys.

## Scale frontier

CPU values below are summed within each reported candidate timer boundary, in milliseconds. B0 and B1 sum direct per-task/shared timers; B2/B3 sum per-task policy timers. B2/B3 policy CPU excludes coordinate-envelope construction, whose duration and bytes are recorded separately, so the selective CPU comparison is conservative against the full candidate cost. Logical source bytes include the candidate tool's stated index/envelope boundary; they are not physical I/O.

| Population role | Fixtures | Tasks | B0 direct CPU ms | B1 shared exact CPU ms | B2 fixed CPU ms | B3 adaptive CPU ms | B3 bytes saved vs B0 | B3 bytes saved vs B2 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
{role_table}
| **All** | **28** | **{total['tasks']}** | **{total['B0_cpu']/1e6:.3f}** | **{total['B1_cpu']/1e6:.3f}** | **{total['B2_cpu']/1e6:.3f}** | **{total['B3_cpu']/1e6:.3f}** | **{pct_saved(total['B3_bytes'], total['B0_bytes']):.1f}%** | **{pct_saved(total['B3_bytes'], total['B2_bytes']):.1f}%** |

Across this frozen workload, B3 reduced accounted logical source bytes by {pct_saved(total['B3_bytes'], total['B0_bytes']):.1f}% versus B0 and {pct_saved(total['B3_bytes'], total['B2_bytes']):.1f}% versus B2; its policy timer alone used {total['B3_cpu']/total['B0_cpu']:.2f}× B0 CPU, before adding envelope construction. B1 used {total['B1_cpu']/total['B0_cpu']:.2f}× B0 CPU. These bounded native measurements favor direct exact execution for this workload. No physical-I/O or cold-cache claim follows.

## Terminal disposition

- **H-DE-01:** bounded support: exact outputs, scores, witnesses and scope survived early interval stopping on all tasks; B3 did not acquire every coordinate in every task.
- Static/adaptive byte savings are real in the runner's logical accounting, but index construction and certificate work remain material. B3's measured CPU does not beat direct exact.
- Cached exact duplicate queries produced {total['B4_hits']} hits and {total['B4_payload']} bytes of retained payload as recorded across fixtures; that does not establish useful retention over nearby or changed queries.
- See the trace, independent parity, cost frontier and negative ledger for limits and hashes.

## Evidence

- Native: `results/DE01-NATIVE-RESULTS-FINAL-V01.json` SHA-256 `{sha256(NATIVE_PATH)}`.
- Independent parity: `results/DE01-INDEPENDENT-PARITY-RECEIPT-FINAL-V01.json` SHA-256 `{sha256(PARITY_PATH)}`.
- Frozen populations: `data/frozen/DE01-POPULATION-MANIFEST-V01.json` SHA-256 `{sha256(ROOT/'data/frozen/DE01-POPULATION-MANIFEST-V01.json')}`.
"""
    write_report("DE01-SELECTIVE-OBSERVATION-ATLAS-V01.md", summary)

    planner = f"""# DE-01 Adaptive and Setup Planning Atlas

**Qualification:** HOLD. Planner results are finite-world exact reference costs in stipulated integer units, not native CPU or acquisition timings.

The six frozen controls contain {sum(x['world_count'] for x in native['planners'])} world instances across menus of one to six operations, with at most 64 worlds per fixture. Exact dynamic programming passed within admitted state/transition limits on the feasible cases. One impossible task returned `UNRESOLVED_NO_ADMITTED_PLAN`, not a vacuous success.

| Control | Worlds | Adaptive expected cost | Best fixed expected cost | Adaptive saving vs fixed | Status |
|---|---:|---:|---:|---:|---|
{planner_table}

The two-bit addressing control is the positive example: adaptive 3 units versus fixed 4.5 units, a 33.3% reduction. The other feasible controls tie. The impossible control remains unresolved. Setup-group and redundancy controls guard against counting only observations while ignoring setup, and misleading-gain controls guard against partial observations that never certify the task.

**H-DE-02 disposition:** bounded support for an identifiable finite synthetic regime only. This is not evidence that the integrated adaptive Eye beats direct execution, scales beyond the admitted world menu, or wins after native setup and lifecycle costs.

The separately frozen planner cost controls stipulate direct-exact costs 1 and 25 units; those are sensitivity parameters, not measurements. `MetaObservationGuard` is limited to explicit state/transition/search-budget refusals. No general scalable metaplanner is established.
"""
    write_report("DE01-ADAPTIVE-AND-SETUP-PLANNING-ATLAS-V01.md", planner)

    decision = f"""# DE-01 Decision-Cell Atlas

The native candidate constructs exact rational one-dimensional query atlases from pair crossings; the independent Python control recomputes boundary points and open-cell rankings. It preserves separate open intervals and exact crossing-point outputs.

| Control | Critical points incl. endpoints | Interior crossings | Boundary entries | Emitted cells |
|---|---:|---:|---:|---:|
{cell_table}

Cases cover a crossing with canonical tie ownership, duplicate vectors and an order-only change. The atlas is exact on the frozen bounded line domains. The campaign brief also requested bounded 2-D affine regions and conservative directional/box fields; those are **not implemented**. There is no arbitrary-dimensional region claim, and the 1-D atlas was not integrated into a prospective retention policy.

Independent decision-cell verification is included in `DE01-INDEPENDENT-REFERENCE-RESULTS-FINAL-V01.json`; the parity receipt records 3 checked atlas cases, zero mismatches.
"""
    write_report("DE01-DECISION-CELL-ATLAS-V01.md", decision)

    boundary = """# DE-01 Boundary Ownership Receipts

The frozen exact one-dimensional controls retain each rational crossing as a separate point cell and each adjacent open interval as a separate cell. Native ownership uses the canonical score-descending / ID-ascending total order; the independent Python reference recomputes exact rational equality and verifies each point and interval.

| Control | Boundary result |
|---|---|
| `atlas-crossing-tie-v1` | One interior tie; lower ID owns the exact point; either side has its own open-cell winner. |
| `atlas-duplicate-vector-v1` | Coincident scores retain both ranked IDs; no duplicate is collapsed. |
| `atlas-order-only-v1` | Membership can persist while order changes; the boundary contract is ordered output. |

All 3 controls pass independent parity. The boundary family is intentionally small: broad degenerate-cell families, 2-D lower-dimensional regions and a complete boundary-ledger persistence layer are unavailable. No silent boundary dropping occurred in these controls.
"""
    write_report("DE01-BOUNDARY-OWNERSHIP-RECEIPTS-V01.md", boundary)

    mutations = """# DE-01 Regional Continuation Atlas

This bounded mutation arm tests complete changed-ID receipts against exact recomputation. The score-selection controls repair winner/outsider identities and return exact parity; an incomplete change receipt refuses and requests reconstruction.

| Control | Changed IDs | Repaired IDs | Retained score entries | Result |
|---|---:|---:|---:|---|
""" + mutation_table + """

The implementation accounts for affected comparisons using `a(n-k)+b(k-a)` in the admitted fixed-membership model. Three complete small mutations match exact reconstruction; the incomplete receipt refuses. No polygonal region-survival or conservative-shrinking engine was implemented. The continuation-reserve counterexample (a currently redundant constraint that becomes necessary after another constraint is removed), arbitrary changes to query/task, reconstruction of discarded constraints, overlapping generations and full mutation economics remain unavailable.

Therefore this is limited evidence for exact delta repair of score fields, not a regional survival certificate and not a claim that a compressed present-state field supports arbitrary future mutation.
"""
    write_report("DE01-REGIONAL-CONTINUATION-ATLAS-V01.md", mutations)

    retention = f"""# DE-01 Field Retention Economics

The only integrated retained-field candidate is a generation/consumer/query-bound exact-query cache. It recorded {total['B4_hits']} hits over the frozen runner and {total['B4_payload']} payload bytes in the aggregate fixture accounting. The exact cache does not infer a nearby query result; it is a key-bounded reuse control. Duplicate queries are not evidence of an atlas field with broad certified query coverage.

**No native break-even claim:** cache build/lookup/eviction cost, field selection, overlapping coverage, mutation invalidation, generation publication, and reuse horizon were not fully timed or measured. The one-dimensional atlas provides mathematical territory examples but was not connected to a prospective atlas selector.

The campaign's illustrative lifetime inequality `N(pD-L)>B` is a model, not a measured decision rule in this run. Given direct exact's lower CPU in the integrated workload, retained regional fields are not admitted on economic grounds.

**H-DE-03:** limited exact-duplicate reuse only. **H-DE-07:** no measured integrated retention win.
"""
    write_report("DE01-FIELD-RETENTION-ECONOMICS-V01.md", retention)

    cooperation = """# DE-01 Cooperative Observation Atlas

The native interval bus checks source, generation, scope, arithmetic, query, candidate, and `k` bindings before intersecting bounds.

| Fixture | Result | Disposition |
|---|---|---|
| `coop-complementary-intervals-v1` | Intersected; ordered top-k `[0,1]` certified | PASS within exact interval contract |
| `coop-incompatible-generation-v1` | Refused | PASS fail-closed generation/binding control |
| `coop-empty-intersection-v1` | Refused for invalid/incomplete coverage | PASS fail-closed control |

In the integrated numeric runner, three consumers share a query-level exact scoring pass over the union of permitted typed candidate IDs, then receive private scope-filtered ordered results and witnesses. All 672 tasks match their exact references. No decoy/out-of-scope candidate is ranked for a consumer.

**Economic limitation:** integrated B1 measures conservative shared exact; the B5 private delivery trace is present, but there is no separate complete native cost attribution proving a cooperative advantage over B1. The historical complementary family (neither individual eye certifies, but 57/128 combined fixtures do) was not recovered from the missing archive and was not replayed. Trusted evaluator, secure multiparty computation and production disclosure remain outside scope.
"""
    write_report("DE01-COOPERATIVE-OBSERVATION-ATLAS-V01.md", cooperation)

    conditional = """# DE-01 Conditional Aperture Receipts

The source manifest pins the mathematical inheritance. The native authority controls exercise a bounded finite-world model and do not expose execution authority through the truth-table fixture. A historical conditional-aperture example is carried in the native result as **stipulated, not replayed**: globally filtered planning cost 10 units, conditionally admitted planning cost 2 units.

No production permissions, authenticated acquisition gateway, secure evaluator, or source-operation authority is established here. Informational sameness within finite worlds cannot authorize an operation by itself. The archive containing the historical original was not recovered; the two cost numbers are not fresh native timing.
"""
    write_report("DE01-CONDITIONAL-APERTURE-RECEIPTS-V01.md", conditional)

    transcript = """# DE-01 Public Transcript Controls

The finite transcript negative control accepts an identical public transcript and rejects two operations that return the same constant payload but have different observable operation identities. Thus the modeled transcript binds more than result values.

The evidence is limited to deterministic synthetic operation-identity projection. It does not model wall-clock timing, network behavior, resource side channels, authenticated callers, protected views, a trusted execution environment, or production noninterference. No security qualification is claimed.
"""
    write_report("DE01-PUBLIC-TRANSCRIPT-CONTROLS-V01.md", transcript)

    refinement = f"""# DE-01 Refinement Cut Atlas

The weighted bipartite vertex-cover oracle is evaluated on 24 bounded 4×4 synthetic obligation graphs. Native min-cut cost is checked against exhaustive subset enumeration; the independent Python Dinic implementation recomputes the optimum and cover validity. All {native['refinement_cut']['match_count']} native cases agree.

| Seed | Native min-cut | Exhaustive | Result |
|---:|---:|---:|---|
{cut_table}

The production-like candidate scales are not claimed to be 4×4; the cut controls test the reduction only. The recovered historical 576-instance package was not available, so there is no historical replay claim. Executable selectors are separate and never receive realized scores or the ex-post oracle output.
"""
    write_report("DE01-REFINEMENT-CUT-ATLAS-V01.md", refinement)

    selector = f"""# DE-01 Executable Selector Regret

Each frozen selector sees only initial candidate intervals, acquisition costs, setup groups and exact scores acquired through the permitted source interface. The ex-post oracle separately sees realized scores and fixed winning membership; selectors are checked not to receive those values. The oracle uses the independent-interval-box, additive-cost model and is an ex-post lower bound.

| Population | Candidates | Ex-post lower bound | Fixed ID cost (+regret) | Widest interval | Unresolved comparisons | Cost-aware ambiguity | Setup-aware |
|---|---:|---:|---:|---:|---:|---:|---:|
{refinement_table}

All five policies per scale return the same exact ordered top-k scores and IDs; total {native['executable_refinement']['policy_count'] * len(native['executable_refinement']['cases'])} policy-scale results preserve exact parity. The ex-post oracle has regret zero by definition and is not an executable method.

Detailed policy costs, exact source reads, logical bytes, policy CPU and setup fees:

| Scale | Policy | Reads | Logical bytes | Integer cost | Setup | Regret | CPU ms |
|---|---|---:|---:|---:|---:|---:|---:|
{policy_table}

The interval-radius rule is a frozen synthetic rule, not an empirical decoder. The max-cut result is exact only for the stated independent interval-box, fixed-membership, additive acquisition model; correlated domains, partial refinement, output/evidence costs, and shared setup-cost optimization need separate references.
"""
    write_report("DE01-EXECUTABLE-SELECTOR-REGRET-V01.md", selector)

    constructive_rows = []
    for item in native["constructive"]:
        r = item["result"]
        constructive_rows.append(
            f"| {item['id']} | {r['status']} | {r.get('selected_rows', [])} | {r['evaluations']} | {r.get('cost', '—')} |"
        )
    constructive = """# DE-01 Obstruction and Constructive Acquisition Atlas

The bounded exact finite-field arm tests row-space sufficiency `row(T) ⊆ row(O)+row(B)` and exhaustive minimum-cost subsets from a frozen admitted row menu. A source-read boundary returns only selected admitted candidate rows; the candidate is not given raw-world access.

| Control | Result | Selected rows | Candidate evaluations | Cost units |
|---|---|---:|---:|---:|
""" + "\n".join(constructive_rows) + """

The controls include missing direction, already sufficient observation, no admitted separating set, and a deliberately costly synthesis. These establish bounded linear behavior and a no-admitted-set refusal for the supplied menu. They do not establish universal impossibility when a menu is incomplete.

**Unavailable:** a general obstruction-pair compiler over arbitrary finite worlds, the frozen nonlinear expression grammar, CEGIS/search-exhaustion studies, sparse-vs-dense source arithmetic accounting, continuation to future task mutations, and an independent general-purpose trusted evaluator. No general code generation claim is made.
"""
    write_report("DE01-OBSTRUCTION-AND-CONSTRUCTIVE-ACQUISITION-ATLAS-V01.md", constructive)

    integrated = f"""# DE-01 Integrated Observer Receipts

**Native release run:** `{native['campaign']}` · max objects {native['max_objects']} · {len(native['numeric'])} fixtures · {sum(f['task_count'] for f in native['numeric'])} tasks.

The integrated canonical task is relationship-filtered ordered top-k over three declared consumers, returning exact signed integer scores, ordered IDs, and one typed relation witness per winner. The run compares B0 direct exact, B1 shared exact, B2 fixed coordinate observation, B3 query-adaptive coordinate observation, B4 generation-bound exact query cache, B5 scoped shared delivery, and a separate B6 constructive control arm. Candidate eligibility and evidence delivery remain separate in each trace.

**Parity:** B0=B1=B2=B3 for all task outputs; {parity['exact_task_mismatches']} independent exact task mismatches; zero across all matching population inputs. B5 delivery IDs match the private consumer output and are filtered by its typed scope. B6 is a separate obstruction/synthesis workload, not composed into every rank query.

**Not integrated:** retained regional field selection, arbitrary generation mutation/revalidation, a distinct cost-attributed cooperative certificate bus, all exact fallback/refusal branches in a single execution path, and bounded nonlinear construction. These are explicit camp dispositions, not hidden successes.

The 672 native trace records carry task, source generation, consumer/scope, selected operation, operation admission, dependencies, acquired dimensions, certificate result, stopping reason, resource data, and witness delivery. Trace count equals task count.
"""
    write_report("DE01-INTEGRATED-OBSERVER-RECEIPTS-V01.md", integrated)

    trace = """# DE-01 Observation Trace Schema

The native output emits one record per consumer-query task. Canonical fields include: `task_id`, `source_id`, `source_generation`, `consumer`, `scope`, `selected_operation`, `operation_admission`, `input_dependencies`, `acquired_dimensions`, `certificate_result`, `exact_refinement`, `stopping_reason`, `fallback_or_refusal`, `resource`, `public_transcript`, and `witness_delivery`.

The trace is a private research record. Its `public_transcript` boolean is a field-level declaration; the trace itself is not released as a modeled public transcript. It is linked to the same frozen source generation and typed candidate scope used for the exact output. All 672 records were independently checked for output parity and the final result file includes the complete machine-readable traces.

This schema does not claim to contain complete native retention, generation-publication, physical-I/O or allocator events where those were not measured.
"""
    write_report("DE01-OBSERVATION-TRACE-SCHEMA-V01.md", trace)

    ablation = """# DE-01 Ablation Receipts

## Matched measured comparisons

- B0 direct exact versus B1 shared exact isolates the shared source-score pass under the same frozen population and three-consumer workload.
- B2 fixed versus B3 adaptive isolates query-conditioned coordinate ordering/stopping within the same coordinate-envelope policy.
- B4 exact query cache is logged as a generation/consumer/query-bound duplicate control.
- B5 scoped delivery verifies that shared scoring does not bypass consumer-specific candidate and evidence filtering.
- B6 is evaluated on a separate finite-field construction workload.

## Not isolated as native ablations

Setup reuse, regional retention, cooperation certificate intersection, mutation repair, transcript identity, witness delivery, interval verification, and constructive acquisition were not each switched off one at a time in a complete integrated cost run. Their local controls are separate. No improvement is attributed to “adaptive intelligence” when B1 shared exact already receives the common scoring pass. The existing comparisons show B0 lowest aggregate CPU; B3's logical bytes are lower, while its task CPU is higher.
"""
    write_report("DE01-ABLATION-RECEIPTS-V01.md", ablation)

    independent = f"""# DE-01 Independent Parity Receipts

The independent Python implementation is `scripts/independent_de01_reference.py` (SHA-256 `{parity['independent_implementation_sha256']}`). It was written separately from the Rust candidate and reads frozen fixtures and the emitted native result.

| Check | Count | Result |
|---|---:|---|
| Exact numeric tasks | {parity['integrated_exact_tasks']} | {parity['exact_task_mismatches']} mismatches |
| Numeric fixtures | {parity['numeric_fixtures']} | PASS |
| Planner controls | {parity['planner_cases']} | PASS |
| Exact decision-cell controls | {parity['atlas_cases']} | PASS |
| Constructive controls | {parity['constructive_cases']} | PASS |
| Executable refinement scales | {parity['refinement_cases']} | PASS |
| Weighted cut vs exhaustive cases | {parity['weighted_cut_cases']} | PASS |
| Total mismatch count | {parity['all_mismatch_count']} | **PASS** |

Native unit suite: 15 passed, 0 failed. `cargo check -p eye-lab`, release build, Python syntax check and `cargo test --workspace` completed successfully. Independent reference receipt status is `{parity['status']}`. This is native synthetic parity, not scientific qualification or production admission.
"""
    write_report("DE01-INDEPENDENT-PARITY-RECEIPTS-V01.md", independent)

    economics = f"""# DE-01 Complete Cost Frontier

Cost components retain their own units. CPU is measured nanoseconds summed over each candidate timer boundary; B2/B3 policy timers omit separately measured envelope construction, so they are lower-bound candidate CPU totals. Logical bytes are source-coordinate accounting, not OS I/O; refinement acquisition units are stipulated integers; sampled working set is an external process sample.

| Scope | Count | B0 direct CPU | B1 shared exact CPU | B2 fixed CPU | B3 adaptive CPU | Adaptive logical-byte reduction vs B0 | vs B2 |
|---|---:|---:|---:|---:|---:|---:|---:|
{role_table}
| All | {total['tasks']} tasks | {total['B0_cpu']/1e6:.3f} ms | {total['B1_cpu']/1e6:.3f} ms | {total['B2_cpu']/1e6:.3f} ms | {total['B3_cpu']/1e6:.3f} ms | {pct_saved(total['B3_bytes'], total['B0_bytes']):.1f}% | {pct_saved(total['B3_bytes'], total['B2_bytes']):.1f}% |

Other measured/accounted values:

- Final native peak sampled working set: {resource['peak_sampled_working_set_bytes']:,} bytes across {resource['samples']} samples; sampled kill gate {resource['kill_ceiling_bytes']:,} bytes; exit {resource['exit_code']}.
- Explicit admission bounds include 16,384 objects, 32 dimensions in this workload, 4,096 finite worlds, planner/search ceilings, 1.5 GiB sampled working-set kill threshold, and checked counts/arithmetic. No Windows Job Object commit/VM limit was applied.
- Build target was `D:\\abyss-dynamic-eye-01-target-20261212`; G: had 245,760 free bytes and was reserved by another campaign.
- B4 records exact-query retained payload; B5 cooperative private delivery and B6 construction do not have complete independent end-to-end cost attribution.

Unavailable: physical bytes actually read, controlled cold/warm cache, allocator peak, full process-tree memory, storage write amplification, generation overlap, field invalidation/eviction cost, and evidence transport cost. Do not extrapolate these measurements above 16,384 objects.

Economic result: direct exact is the measured CPU winner for the integrated numeric workload. Adaptive acquisition saves logical bytes relative to the measured B0 accounting but its policy CPU alone does not beat the direct baseline; adding envelope construction widens that disadvantage. The finite planner improvement uses stipulated units and is not a native economic win.
"""
    write_report("DE01-COMPLETE-COST-FRONTIER-V01.md", economics)

    negative = """# DE-01 Negative Data Ledger

1. **Historical math archive not recovered.** The expected 26,602-byte ZIP SHA-256 `914a0cb4e2a1b01c98e297c484568dd1fa202fb0018b5183e9c2863377d74277` was not found in admitted local search roots; R02 archive search exhausted its partial budget without a source handle. No historical script/result replay or archive byte identity is claimed. New controls have DE01 identities.
2. **Direct exact won the native numeric CPU comparison.** Aggregate B0 199.447 ms vs B1 shared exact 315.421 ms and B3 adaptive policy 1,006.007 ms over their timer boundaries; B3 excludes envelope construction, so its 10.9% logical-byte reduction did not translate to lower CPU.
3. **Adaptive planner gain is narrow.** One finite-world addressing control improves exact expected cost; the other feasible controls tie and an impossible task remains unresolved. Costs are stipulated abstract units.
4. **Cooperative economics remain unproven.** A compatible interval example certifies; incompatible/incomplete examples refuse. B5 does not have independent total cost attribution versus B1.
5. **Retention is narrow.** Exact duplicate-query hits do not establish cross-query field coverage, future-task survival, or positive amortization.
6. **Regional continuation is incomplete.** Three small score-delta repairs match; no polygon survival/shrinking or arbitrary continuation guarantee.
7. **Constructive scope is bounded.** Finite-field linear row synthesis passes the frozen menu controls. General nonlinear grammar, CEGIS, broader obstruction coverage and continuation are unavailable.
8. **Security scope is finite-model only.** Operation identity is included in transcript controls; no production authority, secure evaluator or timing protection.
9. **Resource instrumentation is partial.** Sampled working set and internal count/search limits were enforced; there was no hard process commit/VM cap, physical-I/O/cold-cache test, or allocator peak.
10. **Build/freeze correction history is retained.** See `results/DE01-BUILD-ATTEMPT-LOG-V01.json` and `results/DE01-FREEZE-ATTEMPT-LOG-V01.json`; earlier compile/freeze failures are not overwritten.
11. **No real ORRÆNIX archive census, protected holdout, semantic encoder, GPU, GF-08, production integration, or Kammi V3 call occurred.**

Absence of a recovered item is recorded as unavailable, not as a negative scientific finding about the underlying world.
"""
    write_report("DE01-NEGATIVE-DATA-LEDGER-V01.md", negative)

    organs = """# DE-01 Computational Organ Disposition

| Candidate organ | Disposition | Scope / limitation |
|---|---|---|
| ApertureCompiler | Scoped native control | Typed operation and candidate scope checks; no production permission engine. |
| ObservationSufficiencyLedger | Evaluated candidate | 672 exact-task traces and stopping obligations; one canonical workload. |
| SetupAwarePlanner | Exact bounded reference | Small finite world menu; no scalable general planner. |
| MetaObservationGuard | Limited budget guard | Explicit planner/search refusal only. |
| DecisionCellCompiler | Exact reference primitive | Rational 1-D slices only; no 2-D cells. |
| BoundaryOwnershipLedger | Scoped primitive | Exact tie point ownership in 3 line controls. |
| CellSurvivalCertificate | Unavailable | No whole-region survival certificate. |
| RegionalRepairCompiler | Limited native candidate | Small complete score-delta repair; not geometric region repair. |
| FieldCoverageLedger | Unavailable as general organ | Only exact query-key cache; no overlap/coverage ledger. |
| FieldAtlasEconomics | Unresolved research construction | No prospective retention selector or amortized win. |
| PublicTranscriptGuard | Finite-model control | Operation identity bound; no timing/security qualification. |
| ConditionalApertureCompiler | Historical stipulation only | 10-vs-2 units not replayed as native result. |
| CooperativeCertificateBus | Scoped native control | Three interval examples, one positive and two fail-closed. |
| CooperativeAcquisitionPlanner | Limited | Shared exact acquisition measured; no isolated cooperation cost win. |
| RefinementObligationGraph | Evaluated primitive | Exact candidate interval obligations in 4 frozen scales. |
| RefinementCutOracle | Evaluated candidate | Weighted min-cut; 24 bounded exhaustive parity controls. |
| AdaptiveRefinementSelector | Evaluated candidate | Five policies, four scales; exact outputs, nonzero regret. |
| ObstructionCompiler | Partial reference | Bounded linear target-direction controls, not general conflict-set compiler. |
| MissingDirectionCompiler | Evaluated primitive | Exact finite-field row-space witness/synthesis within admission. |
| ConstructiveObservationCompiler | Bounded candidate | Exhaustive frozen linear menu; nonlinear synthesis unavailable. |
| ObservationTraceLedger | Evaluated evidence instrument | 672 private traces; not a public release mechanism. |

No organ is admitted to production. The terminal winner for the measured numeric query workload is the direct exact baseline.
"""
    write_report("DE01-ORGAN-DISPOSITION-V01.md", organs)

    camp_exit = """# DE-01 Seven-Camp Exit Receipt

**Execution authority:** GO · **Bounded synthetic execution:** complete with explicit scope limitations · **Scientific qualification:** HOLD · **Production admission:** none.

| Camp | Terminal disposition |
|---|---|
| DE-00 · The Awakening | Contracts, source pins, resource admission and independent exact references recorded; historical archive not recovered. |
| DE-01 · The Aperture | 672 integrated exact tasks, finite adaptive planner controls; direct exact remains faster. |
| DE-02 · The Atlas | Three exact 1-D rational decision atlases and tie ownership controls; regional continuation remains limited to score delta repairs. |
| DE-03 · The Many Eyes | Compatible interval certification and fail-closed bindings pass; cooperation economics, historical family and security remain limited. |
| DE-04 · The Unresolved | 24 min-cut/exhaustive parity controls plus four selector scales; all selectors return exact output, with nonzero regret. |
| DE-05 · The Constructive Eye | Four bounded finite-field linear controls pass/refuse; general nonlinear construction unavailable. |
| DE-06 · The Observer | Integrated runner, private traces, scale frontier and separate construction control delivered; no single-run full lifecycle integration. |

Owner scope exclusions were respected. Stop here for independent scientific review. No successor expedition or production work is authorized by this receipt.
"""
    write_report("DE01-SEVEN-CAMP-EXIT-RECEIPT-V01.md", camp_exit)

    handoff = """# Scientist Handoff · ABYSS Dynamic Eye DE-01

## Review decision requested

Please review the bounded synthetic evidence and determine whether any scoped mathematical claims merit further qualification. Execution is complete for the admitted CPU synthetic envelope; scientific qualification remains **HOLD**. No production admission is requested or implied.

## Main result

The integrated Dynamic Eye returns exact relationship-filtered top-k IDs, exact signed integer scores and typed witnesses with zero mismatches on 672 tasks over 28 frozen fixtures (128, 1,024, 4,096 and 16,384 objects; seven numeric families). Independent Python parity agrees. Native tests: 15 passed. The independent checks also cover 6 finite-world planner cases, 3 1-D atlases, 4 constructive controls, 4 selector scales and 24 weighted cuts.

Direct exact is the measured CPU winner. Adaptive B3 saves 10.9% logical source bytes against the B0 accounting and 9.0% against B2, but its summed task timer is about 5.04× B0. B1 shared exact is about 1.58× B0 CPU. Finite planner savings are exact but stipulated abstract costs, not timings. The positive findings do not establish broad economic superiority.

## Required limits for review

- Historical mathematical ZIP was not recovered; historical scripts/results were not replayed.
- Bounded finite-world planning does not establish scalable adaptive selection.
- Retention is exact duplicate-query caching, not region-wide multi-query reuse.
- Regional polygon survival/shrinking and arbitrary mutation/continuation are unavailable.
- Cooperative interval correctness is shown; its total economic win is not.
- Conditional aperture 10-vs-2 units is a preserved historical stipulation, not a replay.
- Constructive evidence covers a bounded finite-field linear menu; general nonlinear synthesis is unavailable.
- Public transcript is a finite deterministic model, not a security guarantee.
- No cold-cache, physical-I/O, allocator-peak, process-tree or generation-overlap economics.
- No real archive census, protected holdout, semantic encoder, external model/GPU, GF-08, production integration or Kammi V3 access.

## Evidence pointers

Start with `ABYSS-DYNAMIC-EYE-ATLAS-V01.md`, then `DE01-DELIVERABLE-CROSSWALK-V01.md`, `DE01-INDEPENDENT-PARITY-RECEIPTS-V01.md`, `DE01-COMPLETE-COST-FRONTIER-V01.md`, `DE01-NEGATIVE-DATA-LEDGER-V01.md` and `DE01-ORGAN-DISPOSITION-V01.md`. Exact file hashes are in `DE01-CAMPAIGN-ARTIFACT-MANIFEST-V01.json`; frozen population identities are in `data/frozen/DE01-POPULATION-MANIFEST-V01.json`.

## Next decision

Independent scientific review only. Any follow-on work must receive separate Owner authorization and a fresh cost/authority admission.
"""
    write_report("SCIENTIST-HANDOFF-DE01-V01.md", handoff)

    # Preserve the pre-execution hypothesis draft before publishing terminal dispositions.
    crosswalk_path = RESULTS / "DE01-HYPOTHESIS-CROSSWALK-V01.json"
    if crosswalk_path.exists() and not (RESULTS / "attempts" / "DE01-HYPOTHESIS-CROSSWALK-PREFLIGHT-V01.json").exists():
        (RESULTS / "attempts").mkdir(parents=True, exist_ok=True)
        (RESULTS / "attempts" / "DE01-HYPOTHESIS-CROSSWALK-PREFLIGHT-V01.json").write_bytes(crosswalk_path.read_bytes())
    crosswalk = {
        "schema": "abyss.dynamic_eye.hypothesis_crosswalk.v1",
        "campaign": "abyss-dynamic-eye-01-v01",
        "qualification": "HOLD",
        "native_result_sha256": sha256(NATIVE_PATH),
        "independent_parity_receipt_sha256": sha256(PARITY_PATH),
        "hypotheses": [
            {"id":"H-DE-01","terminal_disposition":"SUPPORTED_WITHIN_672_BOUNDED_EXACT_TASKS","limits":"Synthetic ranking contract, four scales, no protected or production population."},
            {"id":"H-DE-02","terminal_disposition":"LIMITED_FINITE_PLANNER_SUPPORT","limits":"One exact stipulated-cost case improves over fixed; five feasible cases tie; one impossible task unresolved; no integrated economic win."},
            {"id":"H-DE-03","terminal_disposition":"LIMITED_EXACT_DUPLICATE_QUERY_REUSE","limits":"156 cache hits in exact generation/consumer/query scope; no regional or nearby-query retention evidence."},
            {"id":"H-DE-04","terminal_disposition":"LIMITED_SMALL_COMPLETE_DELTA_REPAIR","limits":"Three exact synthetic mutations pass; incomplete receipt refuses; geometric region survival and lifetime economics unavailable."},
            {"id":"H-DE-05","terminal_disposition":"LIMITED_COMPATIBLE_INTERVAL_CERTIFICATION","limits":"One positive interval intersection and two refusals; no independently attributed cost advantage."},
            {"id":"H-DE-06","terminal_disposition":"LIMITED_BOUNDED_FINITE_FIELD_LINEAR_SYNTHESIS","limits":"Four frozen controls; no general obstruction compiler or nonlinear synthesis."},
            {"id":"H-DE-07","terminal_disposition":"NOT_SUPPORTED_BY_MEASURED_INTEGRATED_ECONOMICS","limits":"B0 wins CPU; B3 saves accounted logical bytes but costs about 5.04x B0 timer. Stipulated planner units are not native economics."}
        ]
    }
    crosswalk_path.write_text(json.dumps(crosswalk, indent=2) + "\n", encoding="utf-8")

    deliverables = [
        (1,"DE01-SOURCE-MANIFEST-V01.json","ROOT: source pins and owner brief"),
        (2,"DE01-MATHEMATICAL-INHERITANCE-RECEIPT-V01.json","ROOT: exact pins; historical archive disposition"),
        (3,"DE01-PREDECESSOR-ORGAN-ADMISSION-V01.json","ROOT: predecessor admission"),
        (4,"data/frozen/DE01-POPULATION-MANIFEST-V01.json","Frozen DEV/SELECT/SCALE/STRESS populations"),
        (5,"contracts/DE01-OBSERVER-CONTRACT-V01.md","Frozen observer contract"),
        (6,"contracts/DE01-AUTHORITY-AND-TRANSCRIPT-CONTRACT-V01.md","Authority and transcript contract"),
        (7,"contracts/DE01-INDEPENDENT-REFERENCE-CONTRACT-V01.md","Independent reference contract"),
        (8,"results/DE01-HYPOTHESIS-CROSSWALK-V01.json","Terminal hypothesis dispositions"),
        (9,"reports/DE01-SELECTIVE-OBSERVATION-ATLAS-V01.md","Selective exact parity and scale frontier"),
        (10,"reports/DE01-ADAPTIVE-AND-SETUP-PLANNING-ATLAS-V01.md","Finite-world planning and setup costs"),
        (11,"reports/DE01-DECISION-CELL-ATLAS-V01.md","Exact one-dimensional atlases"),
        (12,"reports/DE01-BOUNDARY-OWNERSHIP-RECEIPTS-V01.md","Exact boundary and tie receipts"),
        (13,"reports/DE01-REGIONAL-CONTINUATION-ATLAS-V01.md","Delta repair plus unavailable region survival"),
        (14,"reports/DE01-FIELD-RETENTION-ECONOMICS-V01.md","Exact cache and retention limits"),
        (15,"reports/DE01-COOPERATIVE-OBSERVATION-ATLAS-V01.md","Interval compatibility and scope filtering"),
        (16,"reports/DE01-CONDITIONAL-APERTURE-RECEIPTS-V01.md","Stipulated historical result; no replay"),
        (17,"reports/DE01-PUBLIC-TRANSCRIPT-CONTROLS-V01.md","Finite-model transcript controls"),
        (18,"reports/DE01-REFINEMENT-CUT-ATLAS-V01.md","24 cut/exhaustive controls"),
        (19,"reports/DE01-EXECUTABLE-SELECTOR-REGRET-V01.md","Five policies and four exact selector scales"),
        (20,"reports/DE01-OBSTRUCTION-AND-CONSTRUCTIVE-ACQUISITION-ATLAS-V01.md","Bounded linear synthesis controls"),
        (21,"reports/DE01-INTEGRATED-OBSERVER-RECEIPTS-V01.md","Integrated runner and private traces"),
        (22,"reports/DE01-OBSERVATION-TRACE-SCHEMA-V01.md","Trace fields and disclosure limit"),
        (23,"reports/DE01-ABLATION-RECEIPTS-V01.md","Measured comparisons and unavailable ablations"),
        (24,"reports/DE01-INDEPENDENT-PARITY-RECEIPTS-V01.md","Independent parity and test summary"),
        (25,"reports/DE01-COMPLETE-COST-FRONTIER-V01.md","CPU, logical bytes and resource limits"),
        (26,"reports/DE01-NEGATIVE-DATA-LEDGER-V01.md","Missing, adverse and unavailable findings"),
        (27,"reports/DE01-ORGAN-DISPOSITION-V01.md","Terminal organ fates"),
        (28,"reports/DE01-SEVEN-CAMP-EXIT-RECEIPT-V01.md","All seven camps dispositioned"),
        (29,"reports/ABYSS-DYNAMIC-EYE-ATLAS-V01.md","Primary terminal atlas"),
        (30,"reports/SCIENTIST-HANDOFF-DE01-V01.md","Scientist 1 review handoff"),
    ]
    crosswalk_md = "# DE-01 Deliverable Crosswalk\n\nAll mandatory deliverables have a readable artifact or an explicit bounded/unavailable disposition. `ROOT` means the project root.\n\n| # | Deliverable | Evidence |\n|---:|---|---|\n"
    crosswalk_md += "\n".join(f"| {n} | `{name}` | {note} |" for n,name,note in deliverables)
    crosswalk_md += "\n\nQualification remains HOLD. Shared ORRÆNIX materials are Notebook working records; they are not permanent Library admission or scientific qualification.\n"
    write_report("DE01-DELIVERABLE-CROSSWALK-V01.md", crosswalk_md)

    atlas_text = f"""# ABYSS · The Dynamic Eye · Atlas V01

**Campaign:** `abyss-dynamic-eye-01-v01`  
**Owner authority:** GO  
**Execution:** bounded synthetic expedition complete with explicit limitations  
**Scientific qualification:** HOLD  
**Disposition:** direct exact execution remains the measured CPU winner; no production organ admission.

## Finding

The native Rust observer and independent Python oracle agree on {parity['integrated_exact_tasks']} exact relationship-filtered top-k tasks across 28 frozen synthetic fixtures and populations from 128 to 16,384 objects. Every task returns exact scores, deterministic ordered IDs and typed relationship witnesses under its consumer scope. Independent mismatch count is {parity['all_mismatch_count']}.

Adaptive coordinate observation reduces the runner's logical source-byte total by {pct_saved(total['B3_bytes'], total['B0_bytes']):.1f}% versus B0 and {pct_saved(total['B3_bytes'], total['B2_bytes']):.1f}% versus fixed B2. Its policy timer alone costs {total['B3_cpu']/total['B0_cpu']:.2f}× B0's measured CPU, before envelope construction. Shared exact B1 costs {total['B1_cpu']/total['B0_cpu']:.2f}× B0. Thus selective observation is exact and can reduce accounted bytes, but it does not pay for its CPU overhead on this workload.

## Hypothesis dispositions

| ID | Disposition |
|---|---|
| H-DE-01 | Supported within 672 bounded exact tasks. |
| H-DE-02 | One finite planning regime improves under stipulated costs; no integrated economic win. |
| H-DE-03 | Exact duplicate-query reuse only; broad field conservation unresolved. |
| H-DE-04 | Three small complete delta repairs pass; geometric continuation unavailable. |
| H-DE-05 | Interval cooperation correctness limited-pass; cooperation economics unproven. |
| H-DE-06 | Bounded finite-field linear synthesis controls pass/refuse; nonlinear grammar unavailable. |
| H-DE-07 | Not supported by measured integrated economics; direct exact wins CPU. |

## Atlas contents

See the deliverable crosswalk for 30 artifact pointers. Core outputs include selective observation, adaptive planning, exact one-dimensional decision cells and boundaries, limited regional repair, retention, cooperation, finite transcript controls, refinement min-cut/selector regret, linear constructive synthesis, integrated trace receipts, complete measured cost frontier, negative ledger and organ dispositions.

## Material limits

The expected historical mathematical archive was not recovered, so historical script replay, the original 576-case cut replay, and the historical 57/128 cooperative-family replay are unavailable. Regional polygon survival, nonlinear synthesis, general field economics, independent cooperation cost attribution, protected views, real archive qualification, physical I/O/cold-cache, allocator peak and process-tree economics are also unavailable. These are recorded as unavailable evidence, not adverse scientific facts.

The final sampled working set was {resource['peak_sampled_working_set_bytes']:,} bytes over {resource['samples']} samples with a {resource['kill_ceiling_bytes']:,}-byte sampled kill threshold; no hard VM/commit limit was applied. Builds targeted D: because G: had 245,760 bytes free and was reserved by another campaign.

## Exact evidence

- Native result SHA-256: `{sha256(NATIVE_PATH)}`.
- Independent parity receipt SHA-256: `{sha256(PARITY_PATH)}`.
- Frozen population manifest SHA-256: `{sha256(ROOT/'data/frozen/DE01-POPULATION-MANIFEST-V01.json')}`.
- Mathematical inheritance status: `PINNED_WITH_ARCHIVE_LIMITATION`.
- Seven-camp exit: bounded synthetic terminal review; stop for Scientist 1.

No successor expedition, GF-08, production integration, protected holdout, semantic encoder, external model/GPU, or Kammi V3 work is included.
"""
    write_report("ABYSS-DYNAMIC-EYE-ATLAS-V01.md", atlas_text)

    # A deterministic inventory covers source, controls, attempts, results, and reports.
    inventory_paths = []
    for folder in (ROOT / ".cargo", ROOT / "contracts", ROOT / "crates", ROOT / "data", ROOT / "results", ROOT / "scripts", REPORTS):
        inventory_paths.extend(
            p for p in folder.rglob("*")
            if p.is_file() and "__pycache__" not in p.parts and p.suffix != ".pyc"
        )
    inventory_paths.extend(p for p in ROOT.iterdir() if p.is_file())
    inventory_paths = sorted(set(inventory_paths), key=lambda p: p.relative_to(ROOT).as_posix().casefold())
    entries = []
    for path in inventory_paths:
        if path.name == "DE01-CAMPAIGN-ARTIFACT-MANIFEST-V01.json":
            continue
        entries.append({"path": path.relative_to(ROOT).as_posix(), "bytes": path.stat().st_size, "sha256": sha256(path)})
    manifest = {
        "schema": "abyss.dynamic_eye.campaign_artifact_manifest.v1",
        "campaign": "abyss-dynamic-eye-01-v01",
        "native_result_sha256": sha256(NATIVE_PATH),
        "independent_parity_receipt_sha256": sha256(PARITY_PATH),
        "source_manifest_sha256": sha256(ROOT / "DE01-SOURCE-MANIFEST-V01.json"),
        "population_manifest_sha256": sha256(ROOT / "data/frozen/DE01-POPULATION-MANIFEST-V01.json"),
        "external_build_artifacts": [
            {
                "path": "D:/abyss-dynamic-eye-01-target-20261212/release/eye-lab.exe",
                "bytes": 906240,
                "sha256": "155a14e95cbcf0e3fb929b58f27966eaf1df2f6281ff13f487b53903dfaf2e6f",
                "included": True,
                "note": "Release runner used for the final native result; build receipt is results/DE01-TEST-AND-BUILD-RECEIPT-V01.json."
            }
        ],
        "entries": entries,
        "self_hash_note": "Manifest intentionally omits its own digest; hash this file externally after freeze.",
    }
    (ROOT / "DE01-CAMPAIGN-ARTIFACT-MANIFEST-V01.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    print(json.dumps({"reports": 23, "inventory_entries": len(entries), "native_sha256": sha256(NATIVE_PATH), "parity_sha256": sha256(PARITY_PATH), "all_mismatches": parity['all_mismatch_count']}, indent=2))


if __name__ == "__main__":
    main()
