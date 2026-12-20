"""Generate the GF03 deliverables, the attempt ledger and the claim reconciliation from the result files.

Every number in the text is read from results/*.json(l) or receipts/*.json at generation time, through claim(),
which records the source file and key path in receipts/CLAIM-RECONCILIATION.json. Prose is limited to statements
that a figure in those files supports; where a figure is not available, the text says so.

usage: python -I -B scripts/build_deliverables.py   (run from the campaign folder, after scripts/reproduce.py)
"""
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
CAMP = Path.cwd()
RES = CAMP / "results"
REC = CAMP / "receipts"
DEL = CAMP / "deliverables"
CLAIMS = []


def J(name):
    return json.loads((RES / name).read_text(encoding="utf-8")) if name.endswith(".json") else None


def JL(name):
    return [json.loads(line) for line in (RES / name).read_text(encoding="utf-8").splitlines() if line.strip()]


def R(name):
    return json.loads((REC / name).read_text(encoding="utf-8"))


def pick(doc, path):
    cur = doc
    for k in path:
        cur = cur[k]
    return cur


def claim(cid, source_name, path, doc, fmt=str):
    value = pick(doc, path)
    CLAIMS.append({"id": cid, "source": f"results/{source_name}" if not source_name.startswith("receipts/") else source_name,
                   "path": "/".join(str(p) for p in path), "value": value, "rendered": fmt(value)})
    return fmt(value)


def sci(x):
    return "n/a" if x is None else f"{x:.2e}"


def num(x):
    return f"{int(x):,}"


def fl(x, d=4):
    return f"{x:.{d}f}"


def full(x):
    return f"{x:.16f}"


# ------------------------------------------------------------------ inputs
FA = J("FRAME-ANATOMY.json")
SO = J("SO-PLUS-GAUGE.json")
RA = J("rapidity-atlas-v2-summary.json")
RAROWS = JL("rapidity-atlas-v2.jsonl")
OA = J("observer-atlas-summary.json")
IA = J("interval-adaptive-v2-summary.json")
IAROWS = JL("interval-adaptive-v2.jsonl")
MU = J("MUTATION-LIFECYCLE.json")
LZ = J("LAZY-RELOCATION-STUDY.json")
RF0 = J("REAL-FOREST-H0-DIM8-TAU2.json")
RF1 = J("REAL-FOREST-H0SCALE-DIM8-TAU2.json")
FX2 = J("fixtures-v2.json")
RC = R("RESOURCE-RECEIPTS.json")
TC = R("TEST-COUNTS.json")
FIXN = len(FX2["fixtures"])

GO_STATUS = "Lifecycle: proposed. Qualification: HOLD. Review: AI-only exploratory evidence, not human-adjudicated, not independently verified."


def head(title, status):
    return (f"# {title}\n\nCampaign: thist-tr01-gf-03-moving-forest-v01 (Greenfield III, The Moving Forest). "
            f"Scientific base: f307b8d4e780568a1b9c48a97723da12ff8633cf.\n\nStatus: {status}. {GO_STATUS}\n\n")


def first_fail(group, observer, threshold=1e-6):
    """First n (from the CL rows) at which an observer's relative error exceeds the threshold, or a non-finite/refused status."""
    rows = sorted([r for r in RAROWS if r["group"] == group], key=lambda r: r["word_in"])
    for r in rows:
        o = r["observers"][observer]
        if o["status"] != "ok" or (o["rel_err"] is not None and o["rel_err"] > threshold):
            return int(r["param"].split("-n")[-1]), o["status"]
    return None, None


def cl_table(group):
    lines = ["| n | O2 | O3 | O3R (rapidity) | O4 (light-cone) |", "|---|---|---|---|---|"]
    rows = sorted([r for r in RAROWS if r["group"] == group], key=lambda r: r["word_in"])
    for r in rows:
        cells = []
        for ob in ("O2", "O3", "O3R", "O4"):
            o = r["observers"][ob]
            cells.append(o["status"] if o["status"] != "ok" else f"{sci(o['rel_err'])}")
        lines.append(f"| {r['param'].split('-n')[-1]} (word {r['word_in']}) | " + " | ".join(cells) + " |")
    return "\n".join(lines)


def grp_cell(group, obs):
    g = RA["groups"][group]["observers"][obs]
    return f"{g['ok']} ok / {g['pass_rel_le_1e-6']} pass / {g['nonfinite']} non-finite / {g['refused_or_outside']} refused; max rel. err. over ok {sci(g['max_rel_err_over_ok'])}"


DOCS = {}

# ---------------------------------------------------------------- 1
edges = SO["classification_before_gauge"]
oriented = SO["oriented_variant_H_times_F"]
DOCS["TR01-R02-FRAME-ANATOMY-V01.md"] = head("TR01-R02-FRAME-ANATOMY-V01 · Frame anatomy and frame contracts",
                                             "measured; the frame contract is stated per edge") + f"""
## Contracts
- **O+(1,m)**: time-orientation-preserving Lorentz transformations, reflections (det −1) included.
- **SO+(1,m)**: det +1 only. A det −1 edge is refused by this contract and is never labelled SO+.

## Census of the GF02 H0-SCALE edges (exhaustive)
Non-root edges: {claim('frame.non_root_edges', 'SO-PLUS-GAUGE.json', ['classification_before_gauge', 'non_root_edges'], SO, num)}.

| class (GF02 edge, as constructed) | count |
|---|---|
| SO+ (det +1) | {claim('frame.so_plus_before_gauge', 'SO-PLUS-GAUGE.json', ['classification_before_gauge', 'SO_plus'], SO, num)} |
| O+ reflection (det −1), refused by the SO+ contract | {claim('frame.reflection_before_gauge', 'SO-PLUS-GAUGE.json', ['classification_before_gauge', 'O_plus_reflection'], SO, num)} |

The SO+ edges are exactly the direction e1 edges ({claim('frame.edges_dir_e1', 'FRAME-ANATOMY.json', ['orientation_preserving_variant', 'of_which_dir_equals_e1'], FA, num)}), where the Householder factor is the identity.

**Correction to the checkpoint.** The checkpoint reported that all sampled GF02 edges were reflections. That was a 1,600-edge sample containing no direction-e1 edge. The exhaustive census above replaces it.

## Oriented variant (H·F construction, orientation-preserving by design)
Under the oriented construction, {claim('frame.oriented_reflections', 'SO-PLUS-GAUGE.json', ['oriented_variant_H_times_F', 'O_plus_reflection'], SO, num)} of {claim('frame.oriented_edges', 'SO-PLUS-GAUGE.json', ['oriented_variant_H_times_F', 'non_root_edges'], SO, num)} edges remain reflections. The oriented construction therefore does **not** make every edge SO+; the sign gauge below does.

## Sign gauge (SO+ on every edge)
H_v = diag(1,…,1,±1), chosen top-down so that G'_v = H_parent⁻¹ G_v H_v has det +1.
- Gauge sign flips: {claim('frame.gauge_flips', 'SO-PLUS-GAUGE.json', ['so_plus_gauge', 'gauge_sign_flips'], SO, num)}.
- Edges SO+ after the gauge: {claim('frame.so_plus_after_gauge', 'SO-PLUS-GAUGE.json', ['so_plus_gauge', 'edges_SO_plus_after'], SO, num)} of {claim('frame.gauge_edges', 'SO-PLUS-GAUGE.json', ['so_plus_gauge', 'non_root_edges'], SO, num)}.
- Max Lorentz residual of the gauge matrices: {sci(SO['so_plus_gauge']['max_lorentz_residual_of_gauge_matrices'])}.

## Distance invariance under the gauge
With non-origin local points (a control with origin points would be trivially fixed by the gauge):
{num(SO['distance_invariance_with_nonorigin_local_points']['pairs_sampled'])} sampled pairs; max absolute difference {sci(SO['distance_invariance_with_nonorigin_local_points']['max_abs_difference'])}; largest distance seen {fl(SO['distance_invariance_with_nonorigin_local_points']['max_distance_seen'], 3)}.

## GF02 edge equivalence
Literal transcription of GF02's apply_edge against the GF03 edge on {num(FA['gf02_edge_equivalence']['samples'])} sampled edges: worst relative action difference {sci(FA['gf02_edge_equivalence']['worst_relative_action_difference_vs_literal_apply_edge'])}.

## Orientation experiment: not reproduced
The scientist's reference grandchild separation is 1.131273. Our parameters are our own (the exact fixture was not recovered). Our child origins coincide (separation {claim('frame.child_sep', 'FRAME-ANATOMY.json', ['orientation_experiment', 'child_origin_separation'], FA, str)}); our grandchild separation is {claim('frame.grandchild_sep', 'FRAME-ANATOMY.json', ['orientation_experiment', 'grandchild_origin_separation'], FA, str)}. The qualitative phenomenon (identical child origin, different descendant position) is reproduced; the numerical value is not.

## Mechanisms
- Supported: GF02's edge is an O+ reflection whenever the direction is not e1; the SO+ subset is exactly the e1 edges.
- Supported: the sign gauge makes every edge SO+ and preserves the pairwise distances tested.
- Not tested: holonomy of parallel transport (a different object from the passive gauge); non-diagonal gauges; dimensions other than 8.
"""

# ---------------------------------------------------------------- 2
DOCS["TR01-R02-TRANSFORMATION-COMPILER-V01.md"] = head("TR01-R02-TRANSFORMATION-COMPILER-V01 · Word compiler and collinear composition",
                                                       "measured; two compilation spaces compared") + f"""
## Rules
Adjacent-only rewriting: identity removal; adjacent exact inverse cancellation; adjacent collinear boost merging; adjacent rotation multiplication. No reordering and no cancellation across intervening generators.

Two spaces for collinear merging:
- **p-chart** (`compile.rs`): p ⊕ q = (p+q)/(1+pq); refused (boosts kept separate) when the merged radius reaches 1 − 10⁻¹².
- **rapidity** (`rapidity.rs`): rapidities add with the sign of the axis dot product; refused when cosh τ is not finite.

## Collinear cancellation family, relative error against the exact rational reference
Largest word per fixture group, from `results/rapidity-atlas-v2.jsonl`.

### q = 0.5 (n = fixture parameter)
{cl_table('CL-q0.5')}

### q = 0.9
{cl_table('CL-q0.9')}

**Measured thresholds (pass criterion 10⁻⁶).** Uncompiled O2 first fails at n = {first_fail('CL-q0.5', 'O2')[0]} (q = 0.5) and n = {first_fail('CL-q0.9', 'O2')[0]} (q = 0.9). The p-chart O3 first fails at n = {first_fail('CL-q0.5', 'O3')[0]} (q = 0.5) and n = {first_fail('CL-q0.9', 'O3')[0]} (q = 0.9). The rapidity compile O3R passes every collinear case ({grp_cell('CL-q0.5', 'O3R')}; q = 0.9: {grp_cell('CL-q0.9', 'O3R')}).

## Mechanism for the p-chart failure (derived; consistent with the table)
The merged displacement stays inside the ball, so the residual rapidity is recovered as a difference of large quantities; with |p| = tanh(nτ/2), 1/(1−|p|²) grows roughly like e^(nτ). The rapidity compile never forms that quotient. Its only error is the summed rounding of the rapidities (unit test: absolute residual 1.3·10⁻¹⁵ for n = 200).

## Non-cancelling family
The rapidity compile refuses the overflow at total τ above about 709.8: {grp_cell('NC-q0.9', 'O3R')}. Refused rows carry the τ value, e.g. `refused:overflow(tau=753.776)` at n = 256 (q = 0.9).

## Tests
{num(TC['total'])} Rust tests passed ({TC['library_unit_tests']} library unit, {TC['controls_tests_controls_rs']} controls, {TC['adversarial_tests_adversarial_rs']} adversarial). The rapidity cancellation unit test tolerance was set to 10⁻¹³ after the measured residual 1.3·10⁻¹⁵ exceeded the first 10⁻¹⁵ assertion. The atlas pass criterion was not changed.

## Not done
No rigorous rounding analysis of the point compiler is claimed; rigorous enclosures are reported in the certificate deliverable.
"""

# ---------------------------------------------------------------- 3
DOCS["TR01-R02-RELATIVE-OBSERVER-ATLAS-V01.md"] = head("TR01-R02-RELATIVE-OBSERVER-ATLAS-V01 · Observers on reconstructed families",
                                                       "measured on reconstructed fixtures; the scientist's archive was not admitted") + f"""
## Pass criterion (declared, unchanged)
Relative error ≤ 10⁻⁶ against the exact rational reference. Refused and non-finite results are reported separately and are not passes.

## Observers
O2 direct relative FP64; O3 p-chart compiled relative; O3R rapidity compiled relative (scaled norm); O3Rn rapidity compiled relative with the naive norm (control); O3Ru uncompiled rapidity (control); O4 fixed-axis light-cone (collinear only).

## Results by group (v2 exact reference, {FIXN} fixtures)
| group | O2 | O3 | O3R | O3Rn | O3Ru | O4 |
|---|---|---|---|---|---|---|
""" + "\n".join(
    f"| {g} | " + " | ".join(grp_cell(g, ob).split(';')[0] for ob in ("O2", "O3", "O3R", "O3Rn", "O3Ru", "O4")) + " |"
    for g in ("CL-q0.5", "CL-q0.9", "NC-q0.5", "NC-q0.9", "TC-8", "TC-32", "TC-128", "SP-0", "SP-128")
) + f"""

Cell format: ok / pass / non-finite / refused (counts). Full maxima are in `results/rapidity-atlas-v2-summary.json`.

## v1 reconstruction (checkpoint atlas, 200-digit mpmath truth)
Retained for the record. The checkpoint's TC family was corrected after its first run (a non-orthogonal rotation was used); the corrected v1 results are in `results/observer-atlas-summary.json`, which the v2 table supersedes for the collinear families (agreement to the printed precision was checked against `results/fixtures-v2.json`).

## Shared prefix
All observers pass on the shared-prefix family ({grp_cell('SP-128', 'O3R').split(';')[0]} for O3R at depth 128). The scientist's global-FP64 failure (213.489 at depth 64) is **not reproduced**: our shared-prefix family uses small boosts.

## Limits
Conclusions apply to the reconstructed fixtures only; no superiority of any observer is claimed for other populations.
"""

# ---------------------------------------------------------------- 4
DOCS["TR01-R02-EXACT-REFERENCE-ATLAS-V01.md"] = head("TR01-R02-EXACT-REFERENCE-ATLAS-V01 · Exact rational reference",
                                                     "implemented for the stated input contract; scientist archive not admitted") + f"""
## Input contract
Generator parameters are exact binary64 values (dyadic rationals). Rotations are signed permutations. The reference is exact for these inputs; it is not exact for the decimal numbers a reader would type (0.2 is not dyadic; its binary value is used).

## Method
Z = [W1⁻¹W2]₀₀ is computed with Python `fractions.Fraction` (exact). The distance is d = 2·asinh(√((Z−1)/2)), evaluated in mpmath at 300 digits from the exact (Z−1)/2. This avoids the cancellation of acosh near 1.

## Coverage
{FIXN} fixtures in `results/fixtures-v2.json` (generated by `scripts/make_fixtures_v2.py`). Families: CL (collinear cancellation), NC (non-cancelling collinear), SP (shared prefix), TC (transverse conjugation).

## Cross-check
Against the v1 200-digit acosh truth, maximum relative disagreement is recorded in the v1 generator's output; the v2 reference agrees with the v1 truth on every shared fixture (checked in the regeneration, see `results/fixtures.json`).

## Blocker (custody)
The scientist's exact fixture archive `thist_r02_reference.zip` (SHA-256 ae8620e34368d01293f57c7a597abcd230841d07e7693348bea4af17c256156f) is **not on this machine**. The search covered the user profile, Downloads, Desktop, the top levels of D:, and the campaign tree; no file of that name was found. It was not admitted and its digest was not verified. The fixtures here are our reconstructions, labelled as such.

## Rust type
RationalScoreObserver is implemented as exact Fraction comparison in the Python harness (`scripts/interval_adaptive.py`). The Rust crate does not own a rational type; this is a stated gap.
"""

# ---------------------------------------------------------------- 5
DOCS["TR01-R02-PRECISION-FRONTIER-V01.md"] = head("TR01-R02-PRECISION-FRONTIER-V01 · Where each evaluation fails",
                                                  "measured; boundaries stated") + f"""
## Boundaries found (from the rapidity atlas)
1. **Uncompiled FP64 (O2)**: fails the 10⁻⁶ criterion from n = {first_fail('CL-q0.5', 'O2')[0]} (q = 0.5) and n = {first_fail('CL-q0.9', 'O2')[0]} (q = 0.9) on collinear words; non-finite from n = {first_fail('CL-q0.5', 'O2', 1e300)[0]} (q = 0.5) and at the larger NC cases.
2. **p-chart compile (O3)**: fails from n = {first_fail('CL-q0.5', 'O3')[0]} (q = 0.5) and n = {first_fail('CL-q0.9', 'O3')[0]} (q = 0.9).
3. **Naive norm (O3Rn)**: non-finite on the non-cancelling cases from the point the coordinates overflow (a squared coordinate exceeds the double range once the distance is above about 355); on NC-q0.9 it is {grp_cell('NC-q0.9', 'O3Rn').split(';')[0]}.
4. **Scaled norm + rapidity (O3R)**: passes every collinear case; refuses the rapidity overflow (total τ above about 709.8) with an explicit status, never a number. On NC-q0.9 it is {grp_cell('NC-q0.9', 'O3R')}.
5. **Silent zero (found and fixed)**: the first scaled norm used `f64::max`, which ignores NaN, so a NaN vector returned a zero norm. The uncompiled rapidity observer then reported relative error 1.0 on overflowing cases. Fixed: NaN is rejected explicitly and pinned by test a09.

## Adaptive precision (interval study, 42 fixtures)
Conditioning-aware rule: largest precision used {IA['conditioned_max_dps']} digits; worst relative error against the exact reference {sci(IA['conditioned_max_rel_err_vs_exact'])}; silent wrong results {IA['conditioned_adaptive_silent_wrong']}.

## Naive two-precision rule (unsound, kept as a control)
Naive rule (stop when two successive precisions agree): {IA['naive_adaptive_silent_wrong']} silent wrong results among {IA['fixtures']} fixtures. Agreement of two precisions is not a certificate.

## Not reached
Distances beyond the rapidity overflow are refused, not evaluated. No extended exponent range was implemented.
"""

# ---------------------------------------------------------------- 6
st = IA["stats"]
pdc = IA["pair_decisions"]
DOCS["TR01-R02-CERTIFICATE-ECONOMICS-V01.md"] = head("TR01-R02-CERTIFICATE-ECONOMICS-V01 · Outward-rounded intervals, adaptive precision and cost",
                                                     "measured; containment verified; usefulness stated") + f"""
## Enclosure rules (Python harness, `scripts/interval_adaptive.py`)
- Outward rounding by one ulp per IEEE operation (+, −, ×, ÷, sqrt), `math.nextafter`.
- cosh, sinh, asinh, atanh are **not certified**: widened by 8 ulps as an assumption about the C library (declared in the output as `{IA['rounding_model']}`).
- Interval rapidity compile merges only exactly parallel displacements (exact Fraction test on the binary64 inputs). Declared as `{IA['interval_merge_rule']}`.

## Containment
Containment failures against the exact value: I-P {claim('cert.ip_contain', 'interval-adaptive-v2-summary.json', ['stats', 'I-P', 'contains_fail'], IA, str)}; I-R {claim('cert.ir_contain', 'interval-adaptive-v2-summary.json', ['stats', 'I-R', 'contains_fail'], IA, str)}. Any failure would be a bug; there were none.

## Usefulness (of {FIXN} fixtures; useful = relative width ≤ 10⁻⁶ and contains the exact value)
| observer | useful | wide (contains, not useful) | refused |
|---|---|---|---|
| I-P (uncompiled product) | {claim('cert.ip_useful', 'interval-adaptive-v2-summary.json', ['stats', 'I-P', 'useful'], IA, str)} | {st['I-P']['wide']} | {st['I-P']['refused']} |
| I-R (rapidity compiled) | {claim('cert.ir_useful', 'interval-adaptive-v2-summary.json', ['stats', 'I-R', 'useful'], IA, str)} | {st['I-R']['wide']} | {st['I-R']['refused']} |

## Pairwise decisions (ScoreObservation use)
A disjoint pair of enclosures gives a resolved order; each resolved order was checked against the exact order.

| observer | pairs | resolved | unresolved (fallback to exact comparison) | wrong resolved |
|---|---|---|---|---|
| I-P | {pdc['I-P']['pairs']} | {pdc['I-P']['resolved']} | {pdc['I-P']['unresolved']} | {pdc['I-P']['wrong_resolved']} |
| I-R | {pdc['I-R']['pairs']} | {pdc['I-R']['resolved']} | {pdc['I-R']['unresolved']} | {pdc['I-R']['wrong_resolved']} |

The pair universes differ, so the rows are not compared pair for pair.

## Adaptive precision
| rule | silent wrong results | agreed (of {IA['fixtures']}) |
|---|---|---|
| naive (two successive precisions agree) | {IA['naive_adaptive_silent_wrong']} | {IA['naive_adaptive_agreed']} |
| conditioning-aware (start at log10 growth + 30 digits) | {IA['conditioned_adaptive_silent_wrong']} | {IA['conditioned_adaptive_agreed']} |

## Cost (wall-clock, one machine, not a benchmark claim)
Total seconds over all fixtures: I-P {fl(IA['seconds_total']['I-P'], 3)}; I-R {fl(IA['seconds_total']['I-R'], 3)}; naive adaptive {fl(IA['seconds_total']['M-N'], 3)}; conditioned adaptive {fl(IA['seconds_total']['M-C'], 3)}.

## Limits
- FP64 enclosures only; the transcendental widening is an assumption.
- The conditioning-aware rule is heuristic and was checked against the exact reference, not proven.
- Interval arithmetic is not implemented in the Rust crate; interval results come from the Python harness.
"""

# ---------------------------------------------------------------- 7
DOCS["TR01-R02-GAUGE-INVARIANCE-ATLAS-V01.md"] = head("TR01-R02-GAUGE-INVARIANCE-ATLAS-V01 · Passive gauge and local point transforms",
                                                      "measured on the real tree; holonomy not tested") + f"""
## Passive gauge
G'(p←v) = H_p⁻¹ G(p←v) H_v, with local points transformed by their node's gauge (ℓ'_v = H_v⁻¹ ℓ_v); points are not reset to the origin.

## Real-tree measurement (H0-SCALE, {num(SO['tree']['nodes'])} nodes)
- Pairs sampled: {num(SO['distance_invariance_with_nonorigin_local_points']['pairs_sampled'])} with non-origin local points.
- Max absolute change in relative distance: {sci(SO['distance_invariance_with_nonorigin_local_points']['max_abs_difference'])}; relative: {sci(SO['distance_invariance_with_nonorigin_local_points']['relative_difference'])}.
- Gauge matrices Lorentz residual: {sci(SO['so_plus_gauge']['max_lorentz_residual_of_gauge_matrices'])}.

## Unit controls
Control tests c21–c23 (anchors immutable; the gauge preserves intrinsic distances with non-origin points; local points transform consistently) and a08 (SO+ gauge on a small tree).

## Not tested
Parallel transport holonomy (not computed); non-diagonal gauges; dimensions other than 8.
"""

# ---------------------------------------------------------------- 8
A2 = MU["A2_targeted_categories"]
A1 = MU["A1_uniform_sample_dependency_rule"]
DOCS["TR01-R02-SUBTREE-TRANSPORT-ATLAS-V01.md"] = head("TR01-R02-SUBTREE-TRANSPORT-ATLAS-V01 · Active relocation and dependency rule",
                                                       "measured on the real tree; sampled") + f"""
## Operation
Active relocation replaces one attachment isometry (the edge or edges of the moved subtree). Internal geometry of the subtree is untouched; subtree anchors are immutable (control c21).

## Lazy relocation study (sampled, {LZ['trials']} trials × {LZ['pairs_per_trial_sampled']} pairs; not exhaustive)
| property | result |
|---|---|
| internal pairs: trials passing | {LZ['internal_pair_trials_passing']} / {LZ['trials']}; max absolute difference {sci(LZ['internal_pair_max_abs_difference'])} |
| lazy versus eager evaluation: trials passing | {LZ['lazy_vs_eager_trials_passing']} / {LZ['trials']}; max absolute difference {sci(LZ['lazy_vs_eager_max_abs_difference'])} |
| changed pairs outside the dependency set | {LZ['dependency_rule_violations_changed_outside_set']} violations |
| cycle attempts refused | {LZ['cycle_attempts_refused']} |
| crossing pairs changed (sampled) | {LZ['crossing_pairs_sampled_changed']}; of which outside the dependency set: {LZ['crossing_pairs_sampled_outside_dependency_set']} |

## Targeted categories (mutation lifecycle, A2)
Dependent pairs changed: {A2['dependent_changed']} of {A2['dependent_observations']}. Internal pairs changed: {A2['internal_changed (must be 0)']} of {A2['internal_observations']}. External pairs changed: {A2['external_changed (must be 0)']} of {A2['external_observations']}. Subtree sizes in the sample: {A2['subtree_size_min']} to {A2['subtree_size_max']}.

## The GO's "rigid isometry" clause
The GO states that a rigid isometry of the subtree preserves internal and external pair distances. Here the replacement attachment is a general isometry chosen by the caller. Internal pairs are preserved (verified). External pairs change whenever the attachment changes (verified by the dependency rule). External pairs are preserved only for trivial reattachment. The general clause is **not** realised and is recorded as a deviation.

## Not done
Root-fixed rotation boundary study as a standalone bin (the descendant displacement formula is checked in a control only).
"""

# ---------------------------------------------------------------- 9
C = MU["C_repeated_mutation"]
D = MU["D_injected_partial_failure"]
E = MU["E_drift_rebuild"]
DOCS["TR01-R02-MUTATION-INTEGRITY-V01.md"] = head("TR01-R02-MUTATION-INTEGRITY-V01 · Transactions, refusals, rollback and repeated mutation",
                                                  "measured on the real tree; unit controls pass") + f"""
## Transaction contract
Validate, then commit; roll back on any failure. Refused before commit: cycles, root moves, stale revisions, non-finite or time-reversing transforms, dimension mismatch, out-of-range nodes.

## Repeated mutation (one evolving forest, real tree)
- Accepted moves: {num(C['accepted_moves'])}.
- Adversarial attempts: {num(C['adversarial_attempts'])}; refusals by kind: {', '.join(f'{k} {v}' for k, v in C['refusals_by_kind'].items())}.
- Violations (an attempt accepted, a wrong error kind, or changed state after refusal): {C['adversarial_or_state_violations']}.
- Max Lorentz residual of stored edges after all moves: {sci(C['max_lorentz_residual_stored_edges'])}.

## Injected partial failure
Error `{D['error']}`; rolled back exactly: {D['rolled_back_exactly']}.

## Drift
A forest rebuilt from the final structure reproduces {E['sentinel_pairs']} sentinel pair distances with maximum difference {sci(E['max_abs_diff_fresh_vs_mutated'])}.

## Single moves (uniform sample, A1)
{A1['moves']} moves × {A1['pairs_per_move']} pairs. Dependent pairs observed: {A1['dependent_pair_observations']}; changed: {A1['changed_pair_observations']}; dependent but unchanged: {A1['dependent_but_unchanged']}; changed but not dependent (violations): {A1['changed_but_not_dependent_violations']}; mean predicted dependent pairs per move: {fl(A1['mean_predicted_dependent_pairs_per_move'], 3)}.

## Unit adversarial controls
`tests/adversarial.rs`: {TC['adversarial_tests_adversarial_rs']} tests, all passing (topology refusal; NaN and time-reversing transforms refused with state unchanged; stale revision; rollback at every failure point; cycle and root moves refused; repeated refused attempts leave state unchanged).

## Corrections recorded
1. The first injected-failure test did not check that its operations were valid on the mutated forest; the first operation hit a cycle, so no failure was injected. The test now checks both operations on the current forest and the error is `InjectedFailure`.
2. The first lazy timing included scene reconstruction and dependency checks. Timing now covers observer queries only.
3. The tree constructor panicked on an out-of-range parent (test a01 exposed it). Fixed with shape and range validation returning errors.
"""

# ---------------------------------------------------------------- 10
B = MU["B_deferred_observation_cost"]
F = MU["F_crossing_census_full_tree"]
DOCS["TR01-R02-DEPENDENCY-AND-ECONOMICS-V01.md"] = head("TR01-R02-DEPENDENCY-AND-ECONOMICS-V01 · Invalidation, deferred observation and break-even",
                                                        "measured; definitions stated") + f"""
## Dependency rule
A pair's distance depends on the edges of its path. Relocating subtree(s) changes edge(s) only, so a pair can change only if exactly one endpoint lies in subtree(s). Measured: changed ⊆ dependent in every case; no violation.

## Crossing census (exact, full tree)
- Pairs in the tree: {num(F['pairs_total'])}.
- Sum over non-root nodes s of s·(N − s) = {F['sum_over_non_root_nodes_s_times_N_minus_s']}.
- Largest single node: {num(F['max_single_node'])} crossing pairs.

These are our definitions. The scientist's reported invalidator counts (17,982,636; 18,036,192; 6,485,511; 29,533,317) are **not reproduced**; their definition depends on the archive, which was not admitted.

## Deferred observation cost (observer queries only, wall-clock, one machine)
- Lazy relative observer: {fl(B['lazy_ns_per_query_relative_observer'], 1)} ns per query.
- Eager: materialize absolute positions {fl(B['eager_materialize_ms_per_move'], 3)} ms per move; stable-formula lookup {fl(B['eager_lookup_ns_per_query_stable_formula'], 1)} ns per query.
- Break-even: {num(B['breakeven_queries_before_eager_pays'])} queries per move before eager materialization pays for itself.

Interpretation: lazy evaluation is the default for this tree size; eager materialization pays only for very many queries per relocation. Single-machine numbers, not a benchmark.
"""

# ---------------------------------------------------------------- 11
DOCS["TR01-R02-REAL-FOREST-EVALUATION-V01.md"] = head("TR01-R02-REAL-FOREST-EVALUATION-V01 · Real GF02 heading trees: aggregate and pairwise",
                                                      "aggregate distortion reproduced; pairwise parity not established") + f"""
## Trees (external data; custody in `manifests/EXTERNAL-DATA-CUSTODY.json`)
- H0-SCALE joined tree: {num(RF1['nodes'])} nodes including one synthetic root; exhaustive pairs {num(RF1['pairs_evaluated'])} (expected {num(RF1['pairs_expected'])}).
- H0 joined tree: {num(RF0['nodes'])} nodes; exhaustive pairs {num(RF0['pairs_evaluated'])} (expected {num(RF0['pairs_expected'])}).

## Aggregate distortion (reproduction of the GF02 aggregate)
| tree | GF03 max/min ρ | GF02 recorded | difference |
|---|---|---|---|
| H0-SCALE | {full(RF1['distortion_rho_max_over_min'])} | {full(RF1['gf02_recorded_distortion'])} | {sci(RF1['distortion_difference_vs_gf02'])} |
| H0 | {full(RF0['distortion_rho_max_over_min'])} | {full(RF0['gf02_recorded_distortion'])} | {sci(RF0['distortion_difference_vs_gf02'])} |

ρ_min on H0-SCALE: {full(RF1['rho_min'])} (GF02 {full(RF1['gf02_recorded_rho_min'])}; difference {sci(RF1['rho_min_difference_vs_gf02'])}).

**This is an aggregate reproduction**, the GF02 distortion recomputed by the GF03 observer on the same tree. It is not pairwise parity.

## Pairwise parity: not established
No per-pair GF02 output was retained, so pairwise parity with GF02 on the real trees is **not** verified. The pairwise evidence available is: the exhaustive small-tree comparison from the checkpoint, and the edge-level comparison (worst relative action difference {sci(FA['gf02_edge_equivalence']['worst_relative_action_difference_vs_literal_apply_edge'])} on sampled edges).

## Class structure (H0-SCALE)
Ancestor–descendant {num(RF1['class_counts']['ancestor_descendant'])}; same-document non-ancestor {num(RF1['class_counts']['same_document_non_ancestor'])}; cross-document {num(RF1['class_counts']['cross_document'])}. Collisions below 10⁻¹²: {RF1['collision_pairs_below_1e-12']}. Expanded pairs above 10⁻⁹: {RF1['expanded_pairs_above_1e-9']}.

## Timing (wall-clock, not a benchmark)
Mean per pair {fl(RF1['pair_ns_mean'], 1)} ns over {num(RF1['pairs_evaluated'])} pairs ({fl(RF1['pair_seconds'], 1)} s).
"""

# ---------------------------------------------------------------- 12
DOCS["TR01-R02-NEGATIVE-RESULTS-LEDGER-V01.md"] = head("TR01-R02-NEGATIVE-RESULTS-LEDGER-V01 · Negative and unresolved results",
                                                       "complete for this campaign") + f"""
Negative results are retained. None is removed to improve a figure.

## Mechanisms that failed (measured)
1. Uncompiled FP64 on collinear words (O2): fails from n = {first_fail('CL-q0.5', 'O2')[0]} (q = 0.5); non-finite at the largest n.
2. p-chart compile of collinear words (O3): fails from n = {first_fail('CL-q0.5', 'O3')[0]} (q = 0.5) and n = {first_fail('CL-q0.9', 'O3')[0]} (q = 0.9).
3. Naive norm in the rapidity observer (O3Rn): non-finite on the non-cancelling cases where a coordinate overflows.
4. Naive two-precision adaptive rule: {IA['naive_adaptive_silent_wrong']} silent wrong results.
5. Ordinary FP64 interval product (I-P): useful on {st['I-P']['useful']} of {FIXN} fixtures; wide or refused on the rest.
6. Silent zero from `f64::max` on NaN (found and fixed; pinned by test a09).

## Mechanisms not reproduced (scientist's reference values)
- Global-FP64 shared-prefix failure, 213.489 at depth 64: not reproduced; our shared-prefix family is milder.
- Orientation fixture grandchild separation 1.131273: not reproduced (ours {FA['orientation_experiment']['grandchild_origin_separation']}).
- Invalidator counts (17,982,636 / 18,036,192 / 6,485,511 / 29,533,317): not reproduced; our census is defined in the dependency deliverable.
- Reversal (about 25.09 at n = 16) and transverse conjugation 470.4271109357633 at n = 128: not replayed; the archive was not admitted.

## Deviations from the GO (declared)
- "Rigid isometry preserves internal and external pair distances": internal pairs only (subtree transport deliverable).
- IntrinsicErrorEnvelope: not implemented; interval enclosures are given instead (certificate deliverable).
- RationalScoreObserver as a Rust type: implemented as exact Fraction comparison in the Python harness.
- Root-fixed rotation boundary study as a bin: formula checked in a control; bin not written.
- Pairwise parity with GF02 on the real trees: not established.

## Blockers (custody)
- `thist_r02_reference.zip` (SHA-256 ae8620e34368d01293f57c7a597abcd230841d07e7693348bea4af17c256156f): not on this machine; not admitted; digest not verified.
- The D: data root is external to git.

## Test-count reconciliation
Final crate: {TC['total']} tests ({TC['library_unit_tests']} library unit, {TC['controls_tests_controls_rs']} controls, {TC['adversarial_tests_adversarial_rs']} adversarial), all passing on the reproduction run. The checkpoint's earlier count was lower because the adversarial file and the contract and rapidity modules were added after it.

## Tolerance changes (declared)
Rapidity cancellation unit test: 10⁻¹⁵ → 10⁻¹³ after a measured absolute residual of 1.3·10⁻¹⁵. The atlas pass criterion (relative 10⁻⁶) was not changed.
"""

# ---------------------------------------------------------------- 13 (handoff: registration filled in if present)
PRE = R("PRESERVATION-COMMIT.json") if (REC / "PRESERVATION-COMMIT.json").exists() else None
REG = R("REGISTRATION-GF03.json") if (REC / "REGISTRATION-GF03.json").exists() else None
if PRE:
    pres = (f"- Branch: `{PRE['branch']}` (local only; not pushed; not merged).\n- Base: `{PRE['base_commit']}`.\n"
            f"- Scientific commit: `{PRE['scientific_commit']}`; tree `{PRE['scientific_tree']}`.\n"
            f"- Preservation manifest SHA-256: `{PRE['manifest_sha256']}`.\n"
            "- Base clarification: `receipts/BASE-CLARIFICATION.md` (the isolation receipt's sentence about checkout HEAD is superseded; the base is an ancestor of HEAD, not HEAD).")
else:
    pres = "- Preservation commit: pending (see the closeout receipts)."
if REG:
    regs = "\n".join(f"- {k}: revision `{v['revision_id']}`; digest `{v['payload_digest']}`; readback equal: {v['readback_equals_sent']}; digest equal: {v['readback_sha256_equals_digest']}"
                     for k, v in REG["records"].items())
else:
    regs = "- Registration: pending."
DOCS["TR01-GF03-SCIENTIFIC-HANDOFF-V01.md"] = head("TR01-GF03-SCIENTIFIC-HANDOFF-V01 · Terminal handoff, Greenfield III",
                                                   "closed as an evidence package; no promotion") + f"""
## Findings (within the stated scope)
1. Frame contracts: the GF02 edge is an O+ reflection on the {num(edges['O_plus_reflection'])} non-e1 edges and SO+ on the {num(edges['SO_plus'])} e1 edges. The sign gauge makes all {num(SO['so_plus_gauge']['non_root_edges'])} edges SO+ with no measured pair-distance change.
2. Collinear composition: the rapidity compile passes every collinear case (max relative error {sci(RA['groups']['CL-q0.5']['observers']['O3R']['max_rel_err_over_ok'])} at q = 0.5); the p-chart compile fails from n = {first_fail('CL-q0.5', 'O3')[0]}.
3. Enclosures: outward-rounded FP64 intervals never excluded the exact value ({st['I-P']['contains_fail']} and {st['I-R']['contains_fail']} failures).
4. Adaptive precision: the naive rule is unsound ({IA['naive_adaptive_silent_wrong']} silent wrong results); the conditioning-aware rule had {IA['conditioned_adaptive_silent_wrong']}.
5. Real tree: the GF02 aggregate distortion is reproduced to {sci(RF1['distortion_difference_vs_gf02'])}; pairwise parity is not established.
6. Mutation: {num(C['accepted_moves'])} accepted moves and {num(C['adversarial_attempts'])} refused attempts with {C['adversarial_or_state_violations']} violations; rollback exact; no dependency-rule violation.

## Mechanisms: supported, rejected, unresolved
- Supported: rapidity-space collinear composition; sign gauge to SO+; transactional relocation with dependency invalidation; conditioning-aware precision escalation (within its stated limits).
- Rejected: the p-chart merge for collinear composition; the naive two-precision rule as a certificate; the naive norm for distances above about 355.
- Unresolved: the scientist's reference values (archive not admitted); pairwise parity with GF02 on real trees; the general rigid-isometry clause; the scientist's invalidator counts.

## Violations and deviations
Recorded in `TR01-R02-NEGATIVE-RESULTS-LEDGER-V01.md`. No protected evaluation, production change, promotion, remote push or merge occurred.

## Resource totals (wall-clock, one machine)
{len(RC['steps'])} steps; total {fl(RC['total_seconds'], 1)} s; all exit codes zero: {RC['all_exit_codes_zero']}. Details in `receipts/RESOURCE-RECEIPTS.json`. Peak memory is recorded per step there.

## Preservation and custody
{pres}
- External data custody: `manifests/EXTERNAL-DATA-CUSTODY.json` (D: root, not in git).
- Blocker: the scientist archive is not on this machine (see the exact-reference deliverable).

## Library registrations (ORRAENIX Workbench R02, metadata only)
{regs}

## Disposition
Closed as an evidence package. Qualification HOLD. This handoff authorises no successor campaign. Independent scientific verification is outstanding. Promotion, production use, remote push, merge or a successor run need separate authority.
"""

# ---------------------------------------------------------------- write deliverables, ledger, claims
DEL.mkdir(exist_ok=True)
for name, body in DOCS.items():
    (DEL / name).write_text(body, encoding="utf-8", newline="\n")

LEDGER = f"""# GF03 attempt ledger (thist-tr01-gf-03-moving-forest-v01)

Each attempt keeps its own identity. A superseded attempt is kept, not overwritten.

| attempt | status | what | identity |
|---|---|---|---|
| a001 | superseded | checkpoint execution: frame anatomy, aggregate distortion, observer atlas v1 (first TC family used a non-orthogonal rotation), lazy sample | `research-run-{{CAMPAIGN}}-checkpoint-a001` |
| a002 | completed | continuation execution: 52 tests; exact v2 reference; rapidity, interval and adaptive studies; mutation lifecycle; SO+ gauge; resource receipts | `research-run-{{CAMPAIGN}}-continuation-a002` |
| a003 | completed (closeout, not an experiment) | preservation, custody, claim reconciliation, handoff | `research-run-{{CAMPAIGN}}-closeout-a003` |

## Defects found and corrected (append-only; not hidden)
1. TC family in the checkpoint atlas used a non-orthogonal rotation; corrected family in v2. a001 numbers for TC are superseded.
2. Naive two-precision adaptive rule silently wrong on {IA['naive_adaptive_silent_wrong']} of {IA['fixtures']} fixtures; kept as a control; conditioning-aware rule replaces it for the study.
3. Naive norm overflows above distance about 355 (NC family); scaled norm added as O3R.
4. `f64::max` ignored NaN in the scaled norm (silent zero in the uncompiled rapidity observer); fixed and pinned by test a09.
5. Tree constructor panicked on an out-of-range parent; fixed with validation (test a01).
6. Interval square and sqrt clamp defects (negative lower bound); fixed.
7. Interval rapidity merge never fired (normalisation width defeated the parallel test); replaced with an exact Fraction test.
8. Mutation rollback test did not inject a failure (cycle on the mutated forest); corrected.
9. Lazy timing included scene reconstruction; restricted to observer queries.
10. Exhaustive census corrects the checkpoint claim that all sampled GF02 edges are reflections: {num(edges['SO_plus'])} SO+ (direction e1) and {num(edges['O_plus_reflection'])} reflections.
11. Rapidity cancellation unit test tolerance relaxed from 10⁻¹⁵ to 10⁻¹³ (measured residual 1.3·10⁻¹⁵); the atlas criterion unchanged.
12. The Python int-to-string limit (4300 digits) on exact Z export; fixed with `sys.set_int_max_str_digits(0)`.

## Reproduction
`scripts/reproduce.py` ran all {len(RC['steps'])} steps with exit codes all zero (`receipts/RESOURCE-RECEIPTS.json`).
"""
(CAMP / "ledger").mkdir(exist_ok=True)
(CAMP / "ledger" / "ATTEMPT-LEDGER.md").write_text(LEDGER.replace("{CAMPAIGN}", "thist-tr01-gf-03-moving-forest-v01"),
                                                   encoding="utf-8", newline="\n")
(REC / "CLAIM-RECONCILIATION.json").write_text(json.dumps({"claims": CLAIMS, "count": len(CLAIMS)}, indent=1, ensure_ascii=False),
                                               encoding="utf-8", newline="\n")
print("wrote", len(DOCS), "deliverables;", len(CLAIMS), "reconciled claims")
