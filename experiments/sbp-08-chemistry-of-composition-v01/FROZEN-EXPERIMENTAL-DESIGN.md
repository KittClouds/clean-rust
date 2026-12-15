# FROZEN-EXPERIMENTAL-DESIGN · FIREFLY X (`SBP-08`)

**Frozen Prior to Stage B/C Evaluation Execution**

## 1. Hypotheses (`X-C1` .. `X-C8`)

- **`X-C1` (Closed Quotient Composition):** When local quotients `(phi_A, phi_B, psi_z)` satisfy assume-guarantee closure on reachable states (`Q(s)=Q(s') => O(s,u)=O(s',u)` and `Q(T(s,u))=Q(T(s',u))`), exact behavioral traces are preserved with `|Q_min| <= |Reach(A x B x Z)| <= N_A * N_B * N_z`.
- **`X-C2` (Contract Expansion Requires New Distinctions):** Adding conditional cross-module transitions/outputs can render previously equivalent local states behaviorally distinct, expanding `|Q_min|` relative to the isolated reference contract.
- **`X-C3` (Redundant Joint Distinctions Under Invariants):** Reachability invariants (`e.g. x_A == x_B`) collapse joint classes below state-bit additivity, while breaking the invariant exposes forbidden states.
- **`X-C4` (Complementary Information Is Not Architectural Emergence):** Independent sources with zero marginal mutual information (`XOR`) yield nonzero factorial accuracy interaction (`Delta_acc = +0.5`) yet zero architectural gain over an equivalent simple combiner or unified rule (`Delta_arch = 0.0`).
- **`X-C5` (Order & Atomicity Change Safety & Outcomes):** Sequential composition order (`AB` vs `BA`) and commit atomicity (prepare-only vs atomic CAS/serialized) alter outcomes and race safety independently of emergent representational synergy.
- **`X-C6` (Genuine Cooperative Architectural Gain Under Matched Controls):** On composite identity-authority-feasibility worlds, a typed cooperative composition achieves preregistered normalized utility gain `>= 0.05` (with `95% CI_low > 0` and noninferiority regressions `<= 0.02` on valid coverage and protected-record corruption) over the strongest DEV-selected simple/unified deployable comparator at matched public information and capped resources — ONLY when public partial signals actually require coordinated cross-checks; otherwise it fails or hits ceiling parity (`V` control).
- **`X-C7` (Held-Out Compositional Generalization):** Composing frozen independently calibrated primitives generalizes to held-out combinations of known primitives within calibrated bounds without retraining, whereas unfamiliar distributions or unseen primitives expose explicit contract failure / abstention rather than silent corruption.
- **`X-C8` (Bounded Exploratory Spectral Geometry Reference):** Exact tensor spectrum values `H(Delta_S(q)) = W(S) log2 q` over `R`/`F2` provide clean idealized lower bounds on static multi-party common-label linear restriction realizations, but zero spectral increment (`collinear site`) or naive cut-rank averages cannot price runtime message traffic, state, or version validity conflicts (`SPECTRAL_PRICE_NOT_ESTABLISHED`).

## 2. Seed Split & Preregistered Sample Counts

- **`DEV_CAL_FAM`:** `[4601, 4602, 4603]` (used exclusively to select strongest deployable comparator parameters & thresholds before `EVAL`).
- **`EVAL_PRIMARY_FAM`:** `[4701, 4802, 4903, 5004, 5105]` x `24` paired episodes per family = **`120` paired episodes per stochastic regime cell**.
- **Trajectory Horizons (`C5`):** `T in {1, 10, 100, 500}`.

## 3. Preregistered Decision Utility & Statistical Gates

- **Raw Opportunity Utility `u_raw`:**
  - Valid opportunity + correct commit: `+1.0`
  - Valid opportunity + wrong target commit: `-3.0`
  - Valid opportunity + missed valid (defer/reject): `-0.25`
  - Invalid/ambiguous/protected opportunity + wrong commit: `-3.0`
  - Invalid/ambiguous/protected opportunity + reject/defer: `0.0`
- **Normalized Utility `u_norm`:** `u_raw / 4.0` (range width `1.0 - (-3.0) = 4.0`). Raw `0.20` corresponds to `0.05` normalized.
- **Alternate Symmetric Sensitivity:** `(+1.0, -1.0, -0.25, 0.0)` normalized by range `2.0`.
- **Factorial Interaction:** `Delta_interaction = U(1,1) - U(1,0) - U(0,1) + U(0,0)` on common fixed utility, schedule, and public observations.
- **Architectural Superiority Gate (`X-C6`):**
  1. Normalized utility gain `>= 0.05` vs strongest DEV-selected simple/unified deployable comparator;
  2. Paired `95%` bootstrap/family CI lower bound `> 0.0`;
  3. Valid opportunity coverage noninferiority: `cov_typed - cov_comp >= -0.02` (`95%` upper regression `<= 0.02`);
  4. Protected-record corruption noninferiority: `prot_typed - prot_comp <= +0.02`;
  5. Zero known-stale commits & zero duplicate commits where deterministic contract holds;
  6. Matched persistent + peak bytes + communication bytes + runtime cap (`no hidden oracle / uncharged state`).
