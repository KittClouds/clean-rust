"""ES-00 narrative documents and dispositions. Narrative paragraphs are written from the generated tables (docs/generated/*.md,
raw/analysis.json); every number quoted here appears in those tables or in manifests/*.json. Atlases go to docs/atlases/ (hashed in
the freeze); the phase diagram, mechanism atlas, negative-data ledger, handoff and recommendation go to docs/.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402

GEN = ROOT / "docs" / "generated"
ATL = ROOT / "docs" / "atlases"
DOCS = ROOT / "docs"
HDR = ("> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · "
       "review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional "
       "(shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.\n\n")


def gen(k):
    return (GEN / f"{k}.md").read_text(encoding="utf-8")


def put(path, title, body, table=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    txt = f"# {title}\n\n{HDR}{body.strip()}\n"
    if table:
        txt += "\n---\n\n" + gen(table)
    path.write_text(txt, encoding="utf-8")


ATLASES = {
    "FUNCTIONAL-ARITY-ATLAS.md": ("ES-00B Functional arity atlas", "B", """
**Design.** AE-03 acquisition episode, K = 3 input symbols, arity n ∈ {4, 8, 16, 32, 64, 128}, noise ε ∈ {0, 0.1}, 60 tasks per cell,
tmax 48. Policies: A1 random, A2 canonical fixed design, R32 (32 random candidates + exact EIG), CA coordinate ascent, A6 learned proposal,
A7 learned + exact (three frozen checkpoints s31–s33, inference only), A4 exhaustive EIG (explicit pool 3^n, n ≤ 12).

**Noise-free (ε = 0).** Every policy solves 100 % at every n. A2 is the cheapest and joint-fewest-observation mechanism at every n ≥ 8
(n = 128: 5.0 observations, 2e-5 s per decision). CA reaches the same observation count but pays 0.06 s per decision. R32 needs 6.92
observations at n = 128 (A2 − R32 = −1.92, 95 % CI [−1.98, −1.83]). Learned A6 is worse than R32 at every n ≥ 8 for all three seeds, and the gap
widens with n (s31: +9.95 observations at n = 128). A7 is seed-dependent: s32 beats R32 (−1.15 at n = 128) but remains worse than A2; s31
and s33 are worse than R32.

**Noisy (ε = 0.1).** The fixed design collapses: A2 needs 31.65 observations at n = 128 and has the highest false-claim rate (0.117). CA is the
most observation-efficient (14.5 at n = 128, false claims 0.033) at 0.22 s per decision; R32 is close (15.3, 0.067) at 7e-4 s. A4 is exhaustive and
completes n = 8, but stops at n = 12 (1536 MiB cap; under the contracted 4096 MiB cap it reaches the 300 s deadline). A7 s31 reaches the
120 s/300 s deadline at n = 128. The A7 s32/s33 and A4 ladders were first stopped by host headroom. They were re-run once headroom allowed and both
attempts are retained.

**Reading.** In this family, arity is not what makes acquisition expensive. The governing variable is noise. Without noise a fixed design suffices
at every tested arity. With noise, candidate recruitment (R32/CA) governs, and the choice between recruiters depends on price
(see OBSERVATION-PRICE-SENSITIVITY.json).
"""),
    "HYPOTHESIS-SCALE-ATLAS.md": ("ES-00C Hypothesis-space atlas", "C", """
**Design.** Exact explicit joint posterior over the hypothesis family versus the AE-03 factored posterior. Unrestricted maps (|H| = (n+1)^n,
n = 3..7, up to 2.1e6) and permutation maps (|H| = n!, n = 5..10, up to 3.6e6), ε ∈ {0, 0.1}, 20 tasks per cell, plus sparse banks
holding 1 % and 10 % of H.

**Unrestricted family.** The factored posterior equals the joint posterior to ≤ 1e-14 at every |H| up to 2.1e6, with or without noise
(V2 independently confirms this with a brute-force loop). The joint update costs 0.28–0.30 s per observation at 2.1e6 (local α ≈ 1.0 above
|H| ≈ 8e3, CI [1.00, 1.05]). The factored update costs ~1e-4 s. Peak commit is ~1 GiB. Explicit joint inference crosses 0.1 s per observation
between |H| = 1.2e5 and 2.1e6.

**Permutation family (joint constraint).** Without noise, factored and joint agree. With noise, the factored marginals depart from the joint
posterior (max |Δ| up to 0.97), no false identifications occur, and at n ≥ 9 the per-coordinate factored MAP falls outside the family in up to 5 % of tasks (at both noise levels). The joint
posterior stays feasible up to 3.6e6 hypotheses (0.69–0.71 s per observation, ~1.7 GiB). This is the territory where the joint constraint becomes
computationally consequential: factorization is no longer exact, and joint cost is linear in n!.

**Sparse banks.** Coverage of the truth is low (0–10 % for 1 % banks, 0–25 % for 10 % banks). Under noise, banks that miss the truth falsely identify a wrong hypothesis in
45–100 % of tasks. Without noise they are contradicted instead. A sparse bank is therefore not a safe approximation under noise.
"""),
    "EXPERIMENT-SPACE-ATLAS.md": ("ES-00D Experiment-space atlas", "D", """
**Design.** K = 2, pool = 2^n for n ∈ {7, 10, 14, 17, 20}, noise-free, 30 tasks per cell. Pure scoring cost is measured separately
(D:scoring_cost).

**Scoring cost.** Exhaustive EIG per decision grows roughly linearly in pool size (local α 1.09–1.13 from 2^10 to 2^20; 1.9 s per
decision at 2^20). R32 is flat (α ≤ 0.34; ~0.5 ms). CA evaluates ~160 candidates (α ≤ 0.19) and reached the exhaustive best score in every
measured decision.

**Acquisition.** All policies solve 100 %. A4 crosses 1 s per task between 2^14 and 2^17 and times out at 2^20. A2, CA and A4 use essentially the same
number of observations (≤ 0.1 apart). A6 and A7 s31/s33 use more; A7 s32 matches A2. A2 has the lowest J at every declared observation price. Candidate scoring dominates exhaustive
acquisition above ~2^14 candidates. Recruiters keep the same observation count at flat cost, so exhaustive scoring is unnecessary at
these scales.
"""),
    "PLANNING-HORIZON-ATLAS.md": ("ES-00E Planning-horizon atlas", "E", """
**Design.** AE-04 planners on M = 8 equiprobable worlds, A ∈ {4, 8, 16} actions (mixed reliability), horizon h ∈ {1, 2, 3, 4, 8, 16} (h ≤ A),
5 instances per cell. P0 greedy, P1 receding with exact depth-2, P2 unmemoised exact DP, P3 receding depth-1, P4 memoised exact DP,
P5 compiled canonical belief table. The independent AE-04 policy enumerator re-derives P4 on the smallest points (V8: 4 checks, 0 mismatches).

**Exact foresight.** P4 is exact and affordable to A = 8, h = 8 (0.25 s) and to A = 16, h = 4 (2.2 s). It crosses 1 s between h = 3 and h = 4 at
A = 16. At A = 16, h = 8 it stops: RESOURCE_STOP at the reduced 1024 MiB cap, and TIMEOUT (120 s, 1.3 GiB) at the contracted 4096 MiB cap.
Memoization delays the boundary. Unmemoised P2 takes 16.5 s at A16 h4 (P4: 2.2 s), and P2 times out already at A8 h8, where P4 needs 0.25 s.
P5 compilation has a ~0.6 s floor at A = 8 and times out at A = 16 even for h = 1.

**Bounded planning.** P0/P1/P3 complete to h = 16. Where an exact reference exists, their regret is 0 at h ≤ 2. It peaks at h = 3
(mean P0 0.18, P1 0.085 at A16; max 0.275 at A8) and falls again at h = 4 and 8. Regret is not monotone in h. Beyond A16 h4 no exact
reference completed, so regret is **unknown**, and no bounded planner is labelled exact there.

**Reading.** Exact foresight does not buy value at h ≤ 2, and buys ≤ 0.18 expected accuracy at h = 3–4. Its cost rises from milliseconds to
seconds over the same interval and then exceeds the deadline. The economically relevant frontier is A16 between h = 4 and h = 8.
"""),
    "COMPONENT-SCALING-ATLAS.md": ("ES-00F Component scaling atlas", "F", """
**Design.** m ∈ {2, 4, 8, 16, 32, 64} four-world components (admitted AE-04R pairwise components), territories C0 (separate budgets of 1,
additive), C1 (shared budget B ∈ {2, 3}, additive), C1×C2 (shared budget, multiplicative hybrid). Methods: local, explicit joint, factored
exact, frontier allocation, and Lagrangian relaxation (C1 only). Parity with the admitted pairwise code holds at m = 2.

**C0.** Local planning is exact and costs ≤ 16 ms up to m = 64. Joint coordination returns the same value and costs 11× more at m = 2 and
18,600× more at m = 4. It times out at m = 8. The provisional 38× AE-04R penalty is therefore not a constant. The penalty grows combinatorially
(4^m joint worlds), and a single ratio is not a scaling exponent.

**C1 / C1×C2.** Factored exact planning reaches m = 32 at B = 2 (65 s additive, 23 s multiplicative) and m = 8 at B = 3. Explicit joint planning
stops at m = 8. Frontier allocation matched the exact value at **every** measured point (regret 0, B2 m ≤ 32, B3 m ≤ 8) and costs ≤ 0.33 s at
m = 64. The Lagrangian upper bound is valid everywhere (0 false certificates; certified gap U − L ≤ 0.1). It costs 4–73 s, so it is
more expensive than the incumbent it certifies. Under the reduced 1024 MiB cap the multiplicative factored/joint ladders stopped on memory.
At 4096 MiB the same points reach the 120 s deadline instead (peaks 1.7–2.0 GiB).

**Reading.** Coordination imposes large unnecessary expenditure in the separable territory C0. Under a shared budget, local value frontiers
kept every distinction needed at the measured scales. No point was found where adaptive joint coordination earned its overhead. AE-04R's
corrected hybrid classification of the multiplicative territory is retained, not revised: the measured points do not contradict it.
"""),
    "COUPLING-GEOMETRY-ATLAS.md": ("ES-00G Coupling geometry atlas", "G", """
**Design.** m ∈ {2, 3, 4, 5, 6, 8} binary components coupled through the prior (pairwise MRF, ψ = 3 on equal neighbours), i.e. *evidence*
coupling. Geometries: independent, disjoint pairs, chain, star, cycle, dense. Shared budget B = 2. The exact reference is the explicit joint
recursion. The factored planner runs on true marginals and is evaluated exactly under the joint model. Objective coupling is covered by C1×C2
in ES-00F.

**Cost.** Exact cost is set by m (Spearman ρ = 0.97 between log exact time and m; edges 0.64, max degree 0.41, treewidth 0.23). The
explicit joint recursion enumerates 2^m worlds regardless of geometry. The factored planner is 1–38× cheaper, and the advantage grows with m.

**Adequacy.** Geometry decides whether factored planning loses value, but not monotonically. Regret is 0 for independent, star and dense graphs.
It is 0.40 for pairs (m ≥ 4), 0.61 for the chain at m = 8, and 0.28 for the cycle at m = 8. The factored believed value is systematically
mis-estimated whenever there are edges (up to −2.4 for dense m = 8), even when the chosen policy is optimal. A sparse graph (chain) gave the
largest regret, and the densest graph gave none.

**Reading.** For this exact mechanism, interaction structure predicts approximation adequacy, not exact cost. Raw component count predicts
cost. Treewidth-exploiting exact inference is not an admitted mechanism and was not built.
"""),
    "PERSISTENT-INVENTORY-ATLAS.md": ("ES-00H Persistent inventory atlas", "H", """
**Design.** Inventories of R ∈ {16 … 16384} admitted AE-04R problems, each solved by the cold DP. Ordinary memo (exact key) is compared with
the AE-04R canonical memo (hit on admissible relabelling, verified by exact row comparison). The query stream has 2000 queries: 30 % repeats,
30 % relabellings, 30 % fresh problems and 10 % invalidating variants (changed prior, budget or masked action). Misses fall back to the cold DP
and are charged. For R ≤ 4096 the inventory is serialized as HMAC-authenticated files on the D: bank, a sample of ≤ 64 is restored and
revalidated, and a generation bump is tested (it must be refused).

**Construction.** Building the inventory costs R cold solves (137 s at R = 16384 ordinary; canonical 116 s plus 20.6 s of canonicalization).
Retained canonical bytes reach 146 MB at R = 16384 (2.7 GiB process peak, which completed at 4096 MiB after a RESOURCE_STOP at 1024 MiB).

**Lookup.** An ordinary lookup costs 20–29 µs. A canonical lookup costs 1.1–1.9 ms, because canonicalization happens on every query.
Canonical hits cover relabellings (hit rate 0.60–0.64 vs 0.30), with zero wrong reuse in the audit. Fresh-query hits rise with R (0 → 0.118 at
R = 16384) as the inventory begins to cover the problem space.

**Amortization.** Per 2000-query stream, ordinary reuse saves ~1.3–7 s against cold solving, and canonical saves a further 0.8–1.6 s. At
R = 16384, recovering the 137 s construction takes ~22 streams (~44k queries) for ordinary reuse. The extra 20.6 s of canonicalization takes
~17 streams. At R = 16 it takes under one stream. Break-even depends on the query mix; that mix is a design choice, not a measured
workload.

**Maintenance.** Restore takes 0.16–0.78 s per sample of ≤ 64, revalidation takes 5–26 ms, and generation-bumped artifacts were refused in
100 % of tests. No maintenance-dominated regime was reached. The bank files were deleted after each cell.
"""),
    "CONSTRUCTIVE-TRANSITION-SCALE-REPORT.md": ("ES-00I Constructive transition scale report", "I", """
**Design.** The AE-04R REC01 constructive engine (`ae04r/constructive.py`: repeatable actions, state transitions, state-dependent reward,
shared hard budget). Literal W1/W2 were reproduced in AE-04R Reconciliation 01 and re-admitted in ES-00A (parity P-receipts). The model is unchanged.
One-axis sweeps vary components m (1..8), prerequisite depth d (1..32), actions per component k (1..16) and budget B (1..32). No DEFINE_MACRO,
DEFINE_PROBE or other new operators.

**Growth.** DP time is ≤ 0.12 s at every point and no ladder stopped. The memo state count grows exponentially in m (local α rising from 1.3 to
3.9, ~3^m) and linearly in B. It saturates in d (231 states for d ≥ 16, because the budget cannot reach deeper) and in k (110 states for
k ≥ 4, because extra actions merge). The nominal unmerged tree (e.g. 3.4e34 at B = 32) bears no relation to the measured work: merging carries
the engine.

**Exactness.** Independent policy enumeration confirms the DP only at m = 1 (33,673 policies, 3.5 s) and at B ≤ 2. The m = 2 enumeration timed
out at 120 s in attempt 2, and is recorded as an enumeration boundary, not a DP failure. Beyond those points, exactness rests on the DP's
construction alone.

**Value.** Adaptive gain over the best open-loop plan is small (≤ 0.21). Greedy regret is large and grows with budget (up to 1.5 at B ≥ 16).
Constructive transitions do impose measurable planning pressure beyond observation-only models: greedy fails where it did not in E. Within the
tested ranges, however, the exact DP stays cheap.
"""),
}

OTHER_ATLASES = {
    "RESOURCE-BOUND-ATLAS.md": ("Resource-bound atlas", """
**Valid bounds.** The only admitted resource relaxation is the AE-04R Lagrangian upper bound for additive shared budgets (C1), with the
frontier allocation as incumbent lower bound L. Across 12 (B, m) points it gave **0 false certificates**: L ≤ V ≤ U wherever an exact V
exists (V9 independently recomputes this from stored Fractions). The certified gap U − L is ≤ 0.1 and is 0 at 8 of 12 points.

**Economics.** The bound costs 4–73 s against 0.01–0.33 s for the incumbent, and the incumbent was exact at every point with a reference. A valid
bound is therefore **not** an economically beneficial stopping rule anywhere in the measured range. It becomes informative only at
m = 64 (B2) and m ≥ 16 (B3), where no exact reference completed. There it certifies the frontier allocation within ≤ 0.05.
That is its one positive contribution: a certificate where exactness is unaffordable.

**Stops are not falsifications.** The resource-stop ledger lists every TIMEOUT, RESOURCE_STOP and host-headroom refusal. The cap-restored
follow-up shows that the memory stops at reduced caps become deadline stops at the contracted cap, with one exception (H R = 16384 completes).
"""),
    "SELECTED-INTERACTION-ATLAS.md": ("Selected interaction atlas (ES-00J)", """
Only bounded local interactions near observed transitions were examined. They come from data already in the one-axis sweeps; no new
Cartesian sweep was run.

| Interaction | Evidence | Finding |
|---|---|---|
| Horizon × action count | E grid A ∈ {4, 8, 16} × h | Exact foresight boundary moves from h > 8 (A = 8) to 4 < h ≤ 8 (A = 16); P5 compile is blocked by A alone (A = 16, h = 1). |
| Component count × coupling | G grid (6 geometries × m ≤ 8) | Exact cost follows m; geometry changes factored regret (0 to 0.61) at fixed m. |
| Hypothesis count × candidate count | C (H ladder) and D (pool ladder) are separate one-axis sweeps | Both are linear in their own axis; the joint interaction was **not executed**: unresolved. |
| Inventory × reuse frequency | H R ladder × fixed 30/30/30/10 mix | Break-even streams fall with smaller R; reuse-frequency variation was **not executed**. |
| Inventory × invalidation | H generation-bump and invalid-variant queries | Invalidation is refused correctly at all R; maintenance cost stays small. No maintenance-dominated point. |
| Observation expense × planning latency | B/D J at six prices | Under noise the cheapest acceptable mechanism changes with price (A1 → R32 → CA); without noise A2 at all prices. |
"""),
    "LIFECYCLE-ECONOMICS-ATLAS.md": ("Lifecycle economics atlas", """
**Learned proposals are not free.** The recorded AE-03 training cost (51.0 / 51.3 / 51.9 s for s31–s33; CPU) is charged against the marginal
per-task J saving relative to R32, for horizons N ∈ {1, 2, …, 128}.

- Noise-free B: A6 never saves (it needs more observations than R32 at every n ≥ 8, all seeds). A7 saves only for some seeds and only at
  high observation prices. At c_o = 1 s, A7 s32 breaks even within 128 tasks only at n = 64 (116 tasks). n = 8, 16, 32 need 206–367 tasks, and
  at c_o = 100 ms it needs > 7,500 tasks. At c_o ≤ 10 ms it never breaks even.
- Against the strongest admitted comparator (A2 noise-free; CA or R32 noisy) no learned mechanism shows a net benefit at any price or
  horizon. A2 beats A7 s32 by 0.77 observations at n = 128 noise-free, at lower cost.
- Marginal inference: A6/A7 cost 0.08–0.25 s per decision at n = 128, which is 110–350× R32.

Previous finding (AE-03: the learned proposal is rejected) **remains stable** under scale. H3 is not supported.
"""),
    "AMORTIZATION-CROSSOVER-ATLAS.md": ("Amortization crossover atlas", """
| Mechanism | Construction | Saving per unit | Break-even | Class |
|---|---|---|---|---|
| Ordinary memo inventory (R = 16384) | 137 s (R cold solves) | ~6.2 s per 2000-query stream vs cold | ~22 streams (~44k queries) | measured, mix-dependent |
| Canonical over ordinary (R = 16384) | +20.6 s canonicalization | ~1.2 s per stream | ~17 streams | measured, mix-dependent |
| Canonical over ordinary (R = 16) | +0.03 s | ~0.8 s per stream | < 1 stream | measured |
| P5 compiled table (A = 8) | 0.59 s compile floor | walk ≈ free | not computed (compile per instance in E) | unresolved |
| Learned proposal A7 s32 (n = 64, c_o = 1 s) | 51.3 s training | 0.44 s per task vs R32 | 116 tasks | measured; dominated by A2 |
| Learned proposal (c_o ≤ 10 ms) | 51 s | ≤ 0 | never | measured |

Amortization crossovers are reported as intervals between measured points, never as interpolated thresholds.
"""),
}


def phase_md():
    pd = json.loads((paths.MAN / "COMPUTATIONAL-PHASE-DIAGRAM.json").read_text(encoding="utf-8"))
    rows = ["| Territory | Regime | Evidence | Pareto mechanisms | Measured boundary |", "|---|---|---|---|---|"]
    for t in pd["territories"]:
        rows.append(f"| {t['id']} | {t['regime']} | {t['evidence_class']} | {'; '.join(t['pareto_mechanisms'])} | {t['measured_boundary']} |")
    xs = ["| Crossover | Lower cell (OK) | Upper cell (OK) | Interval |", "|---|---|---|---|"]
    for c in pd["crossovers"]:
        xs.append(f"| {c['id']} | `{c['lower_cell']}` | `{c['upper_cell']}` | {c['interval']} |")
    body = """
The machine-readable diagram is `manifests/COMPUTATIONAL-PHASE-DIAGRAM.json`. Every `measured` territory cites OK ledger cells, every
`measured_stop` cites a stopped cell, and every crossover cites two OK cells (verifier V10/V12). Labels are candidate classifications, assigned
only where the evidence supports them. **Maintenance-dominated** was not observed and is not assigned.

## Territories

""" + "\n".join(rows) + """

## Crossovers (intervals between measured points)

""" + "\n".join(xs) + """

## Summary map

- **Exact mathematics is still cheap** for: the factored posterior over unrestricted maps (to 2.1e6), the explicit joint over permutations (to 3.6e6),
  memoised foresight to A16 h4 or A8 h8, factored shared-budget planning to m = 32 (B2), and constructive DP at every tested point.
- **Fixed design wins** whenever observations are noise-free (all n ≤ 128, all pools ≤ 2^20).
- **Recruitment wins** under noise and at large pools. R32 and CA share the frontier, chosen by observation price.
- **Coordination is pure overhead** in separable C0. Frontier allocation kept every distinction under shared budgets at the measured scales.
- **Resource-blocked:** explicit joint composition at m ≥ 8; exact foresight at A16 h ≥ 8; P5 compile at A = 16; exhaustive EIG at 2^20 (D) and
  n ≥ 12 under noise (B).
- **Unresolved:** coupling geometry beyond m = 8, the H × A interaction, reuse frequency × inventory, and the Lagrangian bound's economic role.
"""
    put(DOCS / "COMPUTATIONAL-PHASE-DIAGRAM.md", "Computational phase diagram", body)


MECH = """
| Mechanism | Applies where (measured) | Dominated / blocked where | Exactness |
|---|---|---|---|
| A2 canonical fixed design | noise-free, n ≤ 128, pool ≤ 2^20: lowest J at all prices | any noise (ε = 0.1 at n ≥ 4): most observations, highest false claims | not a planner |
| R32 random-32 + exact EIG | noisy, c_o 10–100 ms; flat cost to 2^20 | noise-free (A2 better) | approximate recruiter |
| CA coordinate ascent | noisy, c_o ≈ 1 s, n ≤ 64; matches exhaustive best score | cheap observations (0.2–3 s per task planning) | approximate; matched A4 score where measured |
| A4 exhaustive EIG | pool ≤ 2^17; n ≤ 8 under noise | 2^20 (TIMEOUT), n = 12 noisy | exact one-step EIG |
| A6 learned proposal | nowhere net-positive | all measured points | approximate |
| A7 learned + exact | one seed (s32) better than R32 noise-free n ≥ 8 | A2 everywhere noise-free; CA/R32 noisy; training never amortised against A2 | approximate |
| Factored posterior | unrestricted family (exact to 2.1e6) | permutation family under noise (not exact) | exact only under independence |
| Explicit joint posterior | permutations to 3.6e6 | unrestricted family (factored equivalent and ~2000× cheaper) | exact |
| P4 memoised exact DP | A8 h ≤ 8, A16 h ≤ 4 | A16 h ≥ 8 | exact (enumerator-verified small points) |
| P2 unmemoised DP | small h only | A8 h8, A16 h8 (TIMEOUT); always ≥ P4 cost | exact |
| P5 compiled table | A ≤ 8 | A = 16 (TIMEOUT at h = 1) | exact |
| P0/P1/P3 bounded planners | complete to h = 16 | regret up to 0.18 (A16 h3); unknown beyond h = 4 | approximate |
| Local C0 planning | all m ≤ 64 | — | exact in C0 |
| Explicit joint composition | m ≤ 4 | m ≥ 8 | exact |
| Factored shared-budget DP | m ≤ 32 (B2), m ≤ 8 (B3) | m = 64 (B2), m ≥ 16 (B3) | exact |
| Frontier allocation | all m ≤ 64; regret 0 at every reference | — | approximate (not certified) |
| Lagrangian bound | valid at all points; useful only where no exact reference | everywhere an exact reference is affordable (cost 4–73 s) | valid upper bound |
| Ordinary memo inventory | all R; saves vs cold | — | exact reuse |
| Canonical memo inventory | relabel-heavy streams; amortises within ≤ 17 streams | lookup 50–70× ordinary | exact reuse (0 wrong in audit) |
| Constructive DP | all tested axes | not reached | exact by construction; enumerator-verified only at m = 1, B ≤ 2 |
"""

NEG = """
Negative, null, failed and censored evidence is preserved here, not summarised away.

1. **Learned proposals (A6/A7) remain uneconomic.** They are worse than A2 noise-free and not better than CA/R32 under noise. Lifecycle
   break-even within 128 tasks occurs only for A7 s32 at n = 64 with c_o = 1 s, and A2 dominates it even there.
2. **Exhaustive EIG A4** timed out at pool 2^20 (D) and stopped at n = 12 under noise (B; RESOURCE_STOP at 1536 MiB, TIMEOUT at 4096 MiB).
3. **Explicit joint composition** stopped at m = 8 in C0, C1 and C1×C2 (TIMEOUT; RESOURCE_STOP under the 1024 MiB cap).
4. **Factored shared-budget DP** stopped at m = 64 (B2) and m = 16 (B3).
5. **P4 exact foresight** stopped at A16 h8. **P2** stopped at A8 h8 and A16 h8. **P5** compile is blocked at A = 16, h = 1.
6. **Sparse hypothesis banks** under noise falsely identify a wrong hypothesis in 45–100 % of tasks when the truth is missing.
7. **The factored posterior is not exact for permutations under noise** (max |Δ| up to 0.97; MAP outside the family in up to 5 % of tasks at n ≥ 9).
8. **Factored planning under evidence coupling** loses up to 0.61 (chain m = 8) and mis-estimates value up to −2.4 (dense m = 8).
9. **The Lagrangian bound** is valid but never economically beneficial where an exact reference exists.
10. **The constructive enumeration reference** timed out at m = 2 (120 s).
11. **The C0 penalty of 38× (AE-04R)** is not a stable constant: it measured 11× at m = 2 and 18,600× at m = 4.
12. **Infrastructure failures (preserved):** supervisor stdout-pipe deadlock, repaired by writing results to a file (two of my own child PIDs
    killed). A cold-DP charge was double-attributed in an early inventory version (fixed before the principal run). Host headroom collapsed
    during attempt 2 (most E–I cells refused). Caps were reduced twice, and all attempts are retained (`raw/*_attempt*_headroom_stopped.json`).
    Verifier v4 missed the dropped-timeout mutant (receipt preserved) and was repaired once.
13. **AE-04R Library registration** is still unresolved (three planned runs, zero artifacts). Per the brief, ES-00 did not touch it.
"""

HYP = {
    "H1": ("supported (measured)", "Exact acquisition (A4, P4, joint composition) dominates or ties only while affordable: A4 → TIMEOUT at 2^20; P4 → A16 h8; joint m ≥ 8. "
           "Where exact is affordable, cheaper non-exact mechanisms match it (A2/CA noise-free; frontier allocation)."),
    "H2": ("supported in D and noisy B; not in noise-free B", "Recruiters (R32/CA) reach the exhaustive best score with flat cost before A4 becomes infeasible (2^14–2^17). "
           "Noise-free, a fixed design makes recruitment unnecessary."),
    "H3": ("not supported", "No learned proposal shows net benefit against the strongest comparator at any n, price or horizon; one seed (A7 s32) beats R32 but not A2."),
    "H4": ("supported", "Exact foresight cost rises from ms to > 120 s across h = 2 to 8 at A = 16, while the value over bounded planners is ≤ 0.18 and non-monotone in h."),
    "H5": ("partially supported / mixed", "For the explicit joint mechanism, cost is predicted by m (ρ 0.97), not geometry. Geometry predicts factored approximation adequacy (regret 0 to 0.61). "
           "Structural independence predicts the factored/joint split in C (unrestricted vs permutation)."),
    "H6": ("first clause supported; second not observed", "C0 coordination costs 11× to 18,600× with no value gain. No shared-constraint point was found where adaptive joint coordination beat frontier allocation."),
    "H7": ("supported, mix-dependent", "Ordinary and canonical reuse amortise after ~22 and ~17 streams (R = 16384) under the declared mix; canonical lookup costs 50–70× ordinary."),
    "H8": ("not supported in measured range", "Valid Lagrangian bounds (0 false certificates) cost 4–73 s vs an already-exact 0.01–0.33 s incumbent; useful only as a certificate where exact is unaffordable."),
    "H9": ("supported (bounded)", "Constructive transitions raise greedy regret (to 1.5) and memo growth ~3^m beyond observation-only models; exact DP remained ≤ 0.12 s in the tested ranges."),
    "H10": ("exploratory; no architectural conclusion", "Scale separates responsibilities that were indistinguishable at small scale: candidate recruitment (noise), exact-reference availability (horizon), "
            "and approximation adequacy (coupling). This does not establish a need for new architecture or for two heads."),
}
GATES = {
    "G0": ("PASS", "FROZEN-INSTRUMENT-ADMISSION: 19/19 instruments admitted, no source mismatches, checkpoints hash-match"),
    "G1": ("PASS", "PREDECESSOR-PARITY P1–P6 pass; V2 brute-force posterior; V8 enumerator 4/4; constructive DP = enumeration at m = 1, B ≤ 2"),
    "G2": ("PASS", "B, C, D, E, F, G, H, I each measured as one-axis ladders with first-stop records"),
    "G3": ("PASS with caveat", "per-cell wall/CPU/peak commit/working set; timing provisional (shared host); GPU not used"),
    "G4": ("PASS", "grouped paired bootstrap on shared task populations (B, D); J reported with the resource vector; false-claim rates reported, not monetised"),
    "G5": ("PASS", "exact labels restricted to P2/P4/P5/joint/factored-under-independence/DP; regret 'unknown' when no reference (V8)"),
    "G6": ("PASS", "C factored/joint boundary; G geometry vs regret; C1×C2 retained"),
    "G7": ("PASS", "training (51 s/seed) and inventory construction charged; break-even horizons reported"),
    "G8": ("PASS", "0 false certificates across 12 bound points (V9); economic disposition negative"),
    "G9": ("PASS", "local α with bootstrap CI; crossovers only between adjacent measured OK points (V10)"),
    "G10": ("PASS", "NEGATIVE-DATA-LEDGER; all attempts retained; resource-stop ledger with superseded flags"),
    "G11": ("PASS with unresolved territories", "20 territories / 8 crossovers; Maintenance-dominated not observed; several interactions not executed"),
    "G12": ("PENDING at doc generation", "verification 12/12 clean, 12/12 defects; registration status recorded in REGISTRATION-READBACK.json"),
}

HANDOFF = """
Answers below are bounded by the measured ranges. "Not observed" means not executed, not refuted. No answer is an architecture proposal.

1. **Explicit joint inference becomes impractical at** ~1e6–2e6 hypotheses for a per-observation budget of 0.1 s (crossing between 1.2e5 and
   2.1e6; 0.28 s/obs and ~1 GiB at 2.1e6). Permutations stay feasible to 3.6e6 at 0.7 s/obs.
2. **The factored posterior stays exact** for the unrestricted map family at every arity tested (to 2.1e6), and for independent components.
3. **Joint constraints become consequential** in the permutation family under noise (factored |Δ| up to 0.97) and under evidence coupling (G).
4. **Candidate scoring dominates** exhaustive acquisition above ~2^14 candidates (A4 > 1 s per task between 2^14 and 2^17; TIMEOUT at 2^20).
5. **Random-32 stays competitive** at 2^20 (flat cost, all tasks solved) and under noise at n = 128 (15.3 obs vs CA 14.5).
6. **Coordinate ascent stays competitive** on observations (matches exhaustive best; best under noise), but costs 0.06–0.22 s per decision at n = 128.
7. **The rejected learned proposal does not become economically useful** (H3 not supported). One A7 seed beats R32, but never the strongest comparator.
8. **Exact foresight becomes unaffordable** between h = 4 and h = 8 at A = 16 (P4 2.2 s → TIMEOUT), and after h = 8 at A = 8 for unmemoised P2.
9. **Bounded planning regret** where measurable: 0 at h ≤ 2, up to 0.18 mean (0.275 max) at h = 3, falling at h = 4–8; unknown beyond A16 h4.
10. **Memoization delays the boundary meaningfully:** ~7× at A16 h4 and from P2-TIMEOUT to 0.25 s at A8 h8.
11. **Canonical reuse beats ordinary** on stream total at every R (0.8–1.6 s / 2000 queries) when relabellings are 30 % of the stream. Its lookup is 50–70× slower.
12. **The C0 coordination penalty grows with m:** 11× (m = 2) → 18,600× (m = 4) → TIMEOUT (m = 8).
13. **Coupling structures:** cost is governed by component count. Chains, disjoint pairs and cycles cause factored regret; stars and dense graphs did not.
14. **Local value frontiers remained exact** at every point with a reference (m ≤ 32 B2, m ≤ 8 B3, additive and multiplicative).
15. **Adaptive coordination justified its overhead nowhere** in the measured territories.
16. **Valid resource bounds became economically beneficial nowhere** measured. They are informative only where exact references were unaffordable.
17. **Persistent inventory:** lookup stays flat with R (ordinary ~25 µs; canonical 1.1–1.9 ms). Restoration costs 0.16–0.78 s per ≤ 64 artifacts plus 5–26 ms revalidation.
18. **Maintenance did not defeat amortization** in any tested configuration (not observed).
19. **Robust under memory pressure:** local/frontier/factored-posterior/R32/A2/constructive DP (< 20 MiB to ~1.4 GiB, mostly interpreter and torch). Fragile: explicit joint
    composition, P4 at A16, the H R = 16384 inventory, and the multiplicative factored DP (stopped at 1024 MiB).
20. **Constructive engine scaling:** memo ~3^m in components, linear in budget, saturating in depth and actions. DP ≤ 0.12 s. Greedy regret up to 1.5.
21. **Stable negative findings:** learned proposal rejected (AE-03); coordination penalty in C0 (AE-04R, now stronger); exhaustive acquisition not needed noise-free.
22. **Scale-dependent negative findings:** the C0 penalty's magnitude (38× was one point on a combinatorial curve). The "fixed design suffices" finding depends on noise, not scale.
23. **Unexpected crossovers:** bounded-planner regret is non-monotone in h; the sparse chain graph gave larger factored regret than the dense graph; fresh-query canonical
    hits appear at large R.
24. **Unnecessary even at substantial scale:** exhaustive EIG (noise-free), explicit joint composition in C0, the Lagrangian bound as a stopping rule, learned proposals,
    and P2 (dominated by P4).
25. **Unresolved responsibilities worth future investigation:** the H × A interaction; reuse-frequency × inventory; exact mechanisms that exploit coupling
    structure (not admitted here); noise-level sweeps between 0 and 0.1 for the fixed-design boundary; regret certification for bounded planners beyond A16 h4.

**Provenance.** Single AI agent (Claude, Opus 5.5 session). Review is AI-only. Qualification HOLD, authority proposed. Git changes uncommitted.
"""

NEXT = """
Recommendations are scientific next steps within existing authority. None of them authorizes new architecture, CW3 changes, training or promotion.

1. **Noise-level sweep for the fixed-design boundary.** ε ∈ {0, 0.01, 0.02, 0.05, 0.1} at n ∈ {16, 64}. Locate where A2 stops dominating.
   This is the single most decision-relevant unknown in B.
2. **Bounded-planner regret certification beyond A16 h4.** Use only admitted bounds. Today regret is unknown exactly where foresight becomes unaffordable.
3. **Reuse-frequency × inventory interaction.** Vary the repeat/relabel/fresh mix at R ∈ {256, 4096} to turn mix-dependent break-even into a frontier.
4. **H × A interaction.** A small grid near the C (2e6) and D (2^17) crossovers.
5. **Quiet-host replication** of the timing-sensitive crossovers (E A16 h3/h4, F B3 m4/m8, D 2^14/2^17), with three processes and the full warm-up protocol.
6. **Close AE-04R registration** (owner decision pending; three planned runs with zero artifacts) before any campaign that cites it as registered.
"""


def main():
    for fn, (title, tab, body) in ATLASES.items():
        put(ATL / fn, title, body, tab)
    for fn, (title, body) in OTHER_ATLASES.items():
        put(ATL / fn, title, body)
    phase_md()
    put(DOCS / "MECHANISM-APPLICABILITY-ATLAS.md", "Mechanism applicability atlas", MECH)
    put(DOCS / "NEGATIVE-DATA-LEDGER.md", "Negative data ledger", NEG)
    put(DOCS / "SCIENTIST-HANDOFF.md", "Scientist handoff: ES-00 The Scale Observatory", HANDOFF)
    put(DOCS / "NEXT-RESEARCH-RECOMMENDATION.md", "Next research recommendation", NEXT)
    base = {"authority": "proposed", "qualification": "HOLD", "review": "AI-only (single agent)"}
    (paths.MAN / "HYPOTHESIS-DISPOSITION.json").write_text(json.dumps({**base, "schema": "es00.hypothesis_disposition/1",
        "hypotheses": {k: {"disposition": d, "evidence": e} for k, (d, e) in HYP.items()}}, indent=1), encoding="utf-8")
    (paths.MAN / "GATE-DISPOSITION.json").write_text(json.dumps({**base, "schema": "es00.gate_disposition/1",
        "gates": {k: {"disposition": d, "evidence": e} for k, (d, e) in GATES.items()},
        "positive_economic_claims": "none beyond fixed-design (noise-free) and recruiter (noisy) Pareto territories; no promotion"}, indent=1), encoding="utf-8")
    (DOCS / "REGISTRATION-SUMMARY.txt").write_text(
        "ES-00 Scale Observatory (Alpine Ettin), proposed/HOLD, AI-only. One-axis scale ladders over frozen AE-03/AE-04/AE-04R mechanisms "
        "(arity to 128, |H| to 3.6e6, pool to 2^20, horizon to 16, components to 64, coupling geometries, inventory to 16384, constructive engine). "
        "Phase diagram: fixed design dominates noise-free; recruiters (R32/CA) under noise and large pools; factored exact for unrestricted maps; "
        "joint needed for permutations under noise; exact foresight blocked A16 h>=8; joint composition blocked m>=8; frontier allocation exact at all "
        "references; Lagrangian bounds valid (0 false certificates) but uneconomic; learned proposals still uneconomic. Verification 12/12 clean, "
        "12/12 defects detected (one verifier repair, original preserved). Host headroom stops and reduced-cap attempts preserved.", encoding="utf-8")
    print("docs written")


if __name__ == "__main__":
    main()
