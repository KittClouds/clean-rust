# AD-DF-03 · What does experience add to a strong solver? Contract, prediction ledger and freeze

Campaign `grimoire-gr05-autodidact-v01`, package AD-DF-03. **Design and freeze only. The fresh stage has not been run.** Status: proposed
sidecar development evidence, AI-only review. Frozen K0, GR-00..GR-04R2, AD-DF-01 and AD-DF-02 receipts are unchanged. Environment C is
withheld. No production, terminal, neural or sibling claim. Local commits only; nothing pushed, merged or tagged. ANAMNESIS stays
deferred and out of the principal comparison; the records it needs (below) are preserved.

## 1. Question and scoring
**Primary question.** Holding the starting census and the available computation fixed, do actual earlier problems teach verified
simplifications that reduce later, previously unseen expressions more than spending the same budget without those experiences?

**Scoring.** For each predeclared comparator B, the paired mean of size(B output) − size(experience output) over all assigned targets;
positive favours experience. Abstention or budget exhaustion keeps the unchanged input; coverage is reported separately. Any inequivalent
answer makes that arm unsound and it cannot support an advantage. The replication unit is the independent history, paired across arms.
Reported: gains, regressions, ties, per-family distribution, worst history, history-level t interval (two-sided 95 %) and a seeded
bootstrap. Exact minimality is reported only where independently established (the 4-atom oracle, depth 12; not used at 10 and 12 atoms).

**Decision criterion (frozen).** An experience advantage is claimed in a group (ambient vocabulary × history kind) only if, on the main
denominator, the history-level 95 % lower bound of the paired advantage exceeds **δ_main = 0.05 nodes** against *each* of: the census
alone, the inference-time local improver, and the equal-budget offline discovery (the strongest matched non-experience methods).
The census-resistant set is secondary (**δ_res = 0.25 nodes**) and cannot rescue a primary failure. Statistical uncertainty and the
resource verdict are reported separately. If most cases are at ceiling that is disclosed (it is expected, section 8).

## 2. Size semantics and the small exact comparator (confirmed, not assumed)
Objective: unit tree size (every node costs 1) over independent four-valued atoms, unary NOT, binary AND/OR, no constants. A tree with
b binary and u unary nodes has b+1 leaves and size 2b+1+u, so a result of size ≤ d depends on at most ⌊(d+1)/2⌋ distinct atoms: exact
lookup through size 6 needs tables through 3 atoms, size 8 through 4, size 9 through 5; a size-12 target writes at most 6 atoms even in a
12-name vocabulary. Essential atoms are those whose positive or negative input bit can change either output plane (exact cofactor
comparison); inessential written atoms are replaced by one essential atom at unchanged size, so the minimum over the ambient vocabulary
equals the minimum over the essential set (never empty in this grammar). Joint evidence restrictions, typed names, constants and
structural counting objectives are out of scope here.

Implementation: `sidecar/ad3/support.py` (`LocalSupport`, bound 4 atoms, table depth 8, 5,816 constructions). Local packed signature over
the written atoms; cofactor test; deterministic renaming of the essential set in sorted-name order; lookup of the first minimal
representative (the table's level-by-level construction order is the common tie rule); reverse renaming; local equivalence proof.
More essential atoms than the bound is a proven bounded miss. Charged: local signature nodes (per query, independent of cache state),
projection steps, lookups, proof nodes, table build. Standalone mathematical control `brief3/AD-DF-03-support-control.py` (sha256
`a351d984…1a46`) reproduced: 44,914 classes, 860 and 6,580 hits at bounds 6 and 8, 0 mismatches (`receipts3/support-control-a001.json`).
It tests cost and membership only, not the lab implementation, representative choice, resource advantage or learning.

**Lab validation** (`receipts3/local-comparator-validation-a001.json`, exposed): against a global semantic table at 5 and 6 ambient atoms
the local lookup agrees in size on every hit (2,707 and 2,616 hits; identical representatives, tie sensitivity 0 under the common tie rule)
and reports no miss where the global table has a representative within the bound; injective renamings into 10 and 12 names (order
preserving and random) change no size over 800 trees; the evaluator accepts 385 equivalent pairs and rejects 382 mutants; the 41-law census
baseline reproduces. **End-to-end renaming control** (`receipts3/rename-control-exposed-a001.json`): learning and evaluating on 4-name and
12-name copies of identical trees gives identical libraries, gaps and output sizes (0 differences over 3 histories × 310 targets).

Evaluator-side independence: equivalence by its own packed signatures over the union of written atoms plus 64 random scalar-`truth` worlds
(the participant never calls it; the retained scalar universal checker certifies every law over all worlds of its variables and random
typed substitution instances). Evaluator-only information is never passed to any learner, including scheduling.

## 3. Populations
- Ambient vocabulary: **4 (calibration)**, **10 and 12 (primary)**. Class-uniqueness uses ambient-independent local class keys.
- **Main denominator** (never conditioned on a census failure): nine families × 40 targets of exact size 8..12: abs, dist, dem, idem, comp,
  mislead, neutral, repeat (planted and structural families from AD-DF-02) and `rand4` (natural, independently specified: uniform random
  trees over four random atoms; no planted gadget).
- **Census-resistant set** (80 targets, reported separately): generator-side rejection sampling of natural targets whose census normal
  form the local lookup can still shrink. Used for headroom and for the history-exchange contrast, never as a main denominator.
- Histories (independent, class-unique, sizes 8..10, horizon 480): `natural` (rand4, neutral, repeat round-robin, unfiltered) and
  `gaprich` (generator-side filter: census residual still shrinkable; histories only, never test denominators). Offline synthetic inputs:
  an independent stream of the same kind (seed + 7777, 2× horizon).
- Overlap reported per history: exact term, renaming-equivalent (first-appearance relabelling) and semantic class.

## 4. Arms (order fixed) and shared contract
Common normaliser (children first, shrinking rewrites), common verification contract (every law verified over its own 4^k worlds, k ≤ 6, scalar
recheck, random typed instances), common tie rule, learning off during evaluation, every counted operation charged (constructions,
matches, lookups, signature nodes, checks, candidates; wall seconds from `perf_counter`; peak RSS from `GetProcessMemoryInfo`).
1. **census** (C0): the depth-7, 41-law census alone.
2. **exp** (E1): census + residual experience with the local size-8 improver (shape-general AU, residual pair, θ = 1); evaluated at 120 and 480.
3. **inference**: census + the same local improver spent directly at inference (up to 4 rounds per target, charged to execution).
4. **offline@N**: census + equal-budget offline discovery on independent synthetic inputs with E1's counted budget (candidates, checks, lookups) at N; learning stops when the first cap is reached.
5. Diagnostics: **exp-whole** (whole-pair lifting), **exp-raw** (raw-pair learning), **exp-nocensus**.
6. **exp-gap-without-learned**: identical history and initial state; learned rewrites disabled *only* when constructing later gaps (census only), same budget; final libraries used at evaluation.
7. Final-library deletion/restore: minus second-generation laws, minus all experience (= census), supplied copy.
8. History-exchange contrast (separate script): K_A from a dist-structured gap-rich history, K_B from a rand4-structured one, K_O generic offline; identical machinery and budget (400 candidates, 60,000 checks, 1,000 lookups). D = M(K_A,H_A) − M(K_B,H_A) + M(K_B,H_B) − M(K_A,H_B), M = mean node reduction relative to the census on census-resistant sets H_A (dist) and H_B (rand4), 60 targets each.
Guarded rules are not in the principal comparison (their invocation cost needs the four-atom universe; AD-DF-02 results stand). Retrospective
(ANAMNESIS) scoring is excluded.

## 5. Horizons, snapshots, resources
Primary horizon **480** episodes; atomic snapshots at 30, 60, 120, 240, 480 (laws with lineage, gap ids, raw and residual terms, parent
rewrite ids, counterexamples, candidate counts, match and check costs, cumulative acquisition seconds, elapsed time, peak RSS, random
state). Interrupt/resume at an interior snapshot reproduces the uninterrupted run (digest, counters, gaps, laws, stats): exposed 2 of 2
gap-rich runs at 12 atoms, fresh 15. Limits fixed before freeze: **300 s per history, 2 GB peak RSS, 3 h total wall**; a capped run is
retained and reported as censored, never replaced.

## 6. Replication, variance and projection (exposed basis, published)
Exposed history-level SD of the paired difference (5 histories per group): vs census main 0.002–0.017, resistant 0.006–0.51; vs equal-budget
offline main 0.003–0.012, resistant 0.12–0.34; vs inference main 0.002–0.017, resistant 0.006–0.51; contrast D 0.32–0.94. To resolve
δ_res = 0.25 against the offline comparator (SD up to 0.34) the standard error must be ≲ 0.08, so **20 independent histories per
(vocabulary, kind)**: SE ≈ 0.076, margin ≈ 3.3 SE. Contrast: 20 seeds per vocabulary. Exposed per-history wall seconds (480 horizon, all
arms): natural 5.5–6.6, gap-rich 17.3–34.0. **Projected fresh runtime ≈ 85 min** (screen ≈ 28 min; contrast ≈ 47 min at ≈ 47 s/seed;
controls ≈ 5 min), peak RSS ≈ 0.43 GB measured. Exposed elapsed: V4/V12 screen 318 s for 20 histories.

## 7. Prediction ledger F1–F16 (thresholds frozen; `analysis3/check_predictions3.py`)
Thresholds were set with the exposed results in view (dry run 16 of 16 on exposed data, `receipts3/prediction-dryrun-exposed.json`); the
fresh seeds are disjoint by construction (`receipts3/seed-ledger-a001.json`, no same-role collisions).
- F1 every arm of every history sound (0 unsound answers).
- F2 local comparator agrees with the global table on every hit (size) and the end-to-end renaming control shows 0 size differences.
- F3 resume equals uninterrupted replay in every resume test.
- F4 main-denominator headroom over the census: natural groups ≤ 0.05 nodes, gap-rich groups ≥ 0.04 (ceiling disclosed).
- F5 resistant advantage over the census ≥ 0.25 in every group.
- F6 no advantage over equal-budget offline discovery: |main| ≤ 0.03 and resistant lower bound ≤ 0.25 in every group.
- F7 the inference-time local improver is at least as good: main ≤ 0.02 and resistant ≤ 0 in every group.
- F8 no second-generation acquisition by parent rewrites (0 in every history).
- F9 learned rewrites matter during acquisition under the budget: gap-rich groups main ≥ 0.01, resistant ≥ 0.5 against exp-gap-without-learned.
- F10 diagnostics: exp-nocensus worse (gap-rich ≥ 2.0 main), whole-pair worse by ≥ 0.25 resistant, raw-pair not better.
- F11 history-specific capability: D ≥ 1.0 with lower bound > 0.5 at each vocabulary, while D against the generic offline learner has |mean| ≤ 0.5 and an interval containing 0.
- F12 natural-history acquisition amortises against inference-time search within 50,000 targets (wall-clock).
- F13 no degradation with horizon (resistant size at 480 ≤ at 120 in ≥ 90 % of histories).
- F14 exact overlap ≤ 0.01 and renaming overlap ≤ 0.05 (group means; semantic overlap reported only).
- F15 within the caps (300 s per history, 2 GB).
- F16 the frozen experience-advantage claim (section 1) is **not** supported in any group.

## 8. What the exposure showed (record, not evidence)
Exposed screen (`receipts3/aggregate-exposed-a001.json`, 3 vocabularies × 2 kinds, 5/3 histories): the census leaves little headroom on natural
targets; experience beats the census by 0.01–0.03 (natural) and 0.06–0.12 (gap-rich) nodes on the main denominator and by 0.65–3.3 on
the census-resistant set; against equal-budget offline discovery the difference is ≈ 0 (|main| ≤ 0.014; resistant intervals contain 0); the
inference-time local improver is at least as good (−0.099 to +0.006 main; −0.28 to −3.16 resistant); second-generation acquisition by parent
rewrites did not occur (0), while disabling learned rewrites during gap construction cost 0.018–0.049 (main) and 1.36–1.53 (resistant)
nodes in gap-rich histories — a dependency of budgeted rediscovery, not of derivation. The history-exchange contrast (exposed at 4 and 12 atoms only; 10 atoms is unexposed for the contrast) is positive (D mean
2.9 at 4 atoms, 2.1 at 12) and, against a generic offline learner at the same budget, null (−0.17 to +0.09). The expected outcome of the
fresh stage is therefore a history-specific, verified, budget-efficient but not superior experience channel against a strong solver.

## 9. Development log (changes after exposure began) and caveats
Switched run and acquisition timing from `process_time` to `perf_counter` after the first screen process started (the final exposed
screen used the new clocks); reduced the offline synthetic stream from 6× to 2× horizon and capped gap-rich rejection sampling at 150,000
tries after a stall at 4 atoms; stopped two duplicate screen processes by id; changed shape-parameter atom codes from 10+ to 50+ in
`ad2/au.py` to clear 12-name vocabularies (canonical forms unchanged); added the `rand4` family and `FAMILIES3` to `ad2/gen2.py`. The
earlier 480-task AD-DF-02 run that never finished is not repeated. Caveats: AI-only review; the generator is the author's; wall-clock
lifecycle figures are single-process and noisy; the census-resistant set and gap-rich histories are generator-side curricula; the
experience machinery cannot exceed the local table bound (8) at inference or acquisition; no Environment C.

## 10. ANAMNESIS preservation
Original experiences, stable episode identities, acquired-law revisions, derivation lineage (gap ids, raw and residual terms, parent
rewrite ids), observation receipts (counters, wall seconds, RSS) and state snapshots are preserved in the learner snapshots and the per-
history receipts for a later equal-budget replay test. No folded recruitment or retrospective feature expansion exists in this package.
