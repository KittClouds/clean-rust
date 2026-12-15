# ROB-03C C2 and C3 Preregistration v01

Written before any C2 or C3 run. Fixed in advance. Fresh-audit results are reported after the developmental gates are applied and are not used to change any definition, budget or threshold below.

Build: `gen-engine-scale-w1-namr`, features `w1_active namr_alloc` (which implies `namr_observe`). Parent unchanged.

## 1. Hook (C2)

`namr_alloc` adds one step at the K_R cut: if an explicit plan is set, `pool_cands` is replaced by the admitted candidates at the given admission ranks (ascending order), then truncated to K_R as before. Admission ranks are the native order, so `doc_prerank` and all downstream tie-breaks are unchanged. Plan `None` is the native path.

## 2. Native-prefix parity (required)

For every query in the instrument, the plan `[0 .. min(K_R, admitted))` must reproduce the native run exactly: scored candidate tiers, touched coverage, menu, and delivered ids. Any mismatch fails C2 and stops the flight.

## 3. Quantities

For a query q with strong set R(q) (ledger `strong` list) and admitted candidate set P(q) (size `admitted`, with ranks 0..admitted-1):

- `G(S)` = |R ∩ delivered(S)|, where S is an admitted-rank plan, delivered is the packed set after native scoring, menu selection and packing with plan S.
- `Gm(S)` = |R ∩ menu(S)|.
- `G_N` = G(native prefix), `M_N` = Gm(native prefix).

### Upper bound (U_BOUND)

Let `U(q) = min(K_R, |R ∩ P(q)|)`. Justification: delivered ⊆ S and |S| ≤ K_R = 24, so |delivered ∩ R| ≤ min(K_R, |S ∩ R|) and S ⊆ P gives |S ∩ R| ≤ |R ∩ P|. The delivery item budget is 24 = K_R, so the bound holds regardless of packing. Any G(S) above U(q) is a bug. Check: `U_violations = 0` for every query.

### Oracle (G_STRONG, evaluator only)

Evaluator-only: it uses strong labels, which the native path never sees. Search per query:
- Two starts: native prefix; strong-first (strong ranks in P in native order, then the remaining ranks in native order, first K_R taken).
- Hill climb on the lexicographic objective (G(S), Gm(S)). Moves: swap one element of S for one element of P \ S. Candidate entrants are all strong members of P \ S plus 16 non-strong members drawn with the seed `20261203 XOR query_index` (fixed). First improvement; restart from the other start if the first reaches a local optimum.
- Budget: 300 plan evaluations per query (both starts combined). Not exhaustive by design.
- `G_L(q)` = best G found. `Gm_L(q)` = Gm of the same plan.

Queries with |P| ≤ K_R have no choice: G_L = G_N.

### Quantities per query and per root

- Recovery `R(q) = G_L(q) − G_N(q)`.
- Headroom `H(q) = U(q) − G_N(q)`.
- Root-level: `ΣR` and `ΣH` over queries with at least one strong passage in P.

## 4. Continuation gate (C2)

Applied to the development roots only (4 controlled, 2 natural).

A root is **recovery-positive** if ΣR > 0.
A root is **headroom-positive** if ΣH > 0.
The continuation gate passes if at least **two** development roots are recovery-positive and headroom-positive, and U_violations = 0 across the instrument.

Parity failure or U_violations > 0 fails C2 outright.

## 5. Observation collisions (C3)

For each query, the beyond-cut candidates are P \ {ranks 0..K_R-1}. Each has observation signature σ = (mask, round(cov, 3)) from the pre-depth record. A strong beyond-cut candidate is **collided** if some non-strong beyond-cut candidate in the same query shares its σ. Report the collision rate per root. Collision rate is descriptive, not a gate.

## 6. Observable marginal contribution (C3)

Plan NAMR-proxy (label-free, computed only from pre-depth observables):
- Anchors: ranks 0..17 (18 anchors, native order).
- Reserve: 6 picks from beyond-cut candidates, greedy by marginal coverage gain Δ(d | S) = Σ_g w_g · max(0, a_dg − m_g(S)), where w_g = query group weights (`namr_group_weights`), a_dg = quality of group g for candidate d if its mask bit is set (else 0), m_g(S) = max over selected anchors and reserve picks so far. Ties broken by lower rank.
- Plan = sorted(anchors ∪ reserve). Evaluate G and Gm through the native pipeline.

Controls per query:
- Native G_N.
- Random reserve: 5 seeds (`20261203 XOR query_index XOR seed`), 6 uniformly drawn from beyond-cut candidates, same anchors. Take the median G across seeds.

Marginal contribution `M(q) = G_greedy(q) − G_N(q)`.

Root-level: `ΣM`, and `ΣG_greedy` vs `Σ median-random G`.

## 7. Observation gate (C3)

A development root is **observation-positive** if ΣM > 0 and ΣG_greedy > Σ median-random G.

The C3 gate passes if at least **two** development roots are both recovery-positive (C2) and observation-positive (C3).

## 8. Disposition

- C2 fails → stop. Record the stop condition. NAMR is not implemented.
- C2 passes and C3 fails → stop. Record. NAMR is not implemented.
- Both pass → C4 proceeds. C4 controls and fresh-audit reporting follow the preregistered gates in `ROB03C_PREREGISTRATION_V01.md`. Fresh-audit results are not used to change any threshold.

No canonical promotion in any case.
