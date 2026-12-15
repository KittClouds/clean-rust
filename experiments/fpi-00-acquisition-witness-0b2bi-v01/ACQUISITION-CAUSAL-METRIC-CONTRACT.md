# Acquisition & Causal Measurement Contract (`Gate 07` & `Section 11`)

- **Campaign:** `fpi-00-acquisition-witness-0b2bi-v01` (`FPI-00-0B2B-I-INSTRUMENT-V01`)
- **Metric Serializer Verified:** `score_e2op_queries()` in [`ternary_affine_witness.py`](file:///C:/code%20land/clean-rust/experiments/fpi-00-acquisition-witness-0b2bi-v01/scripts/ternary_affine_witness.py#L291-L348).

---

## 1. Required Four-Way Dissociation at Evaluation Time

1. **Acquisition (`Native_Unfrozen_Support -> Frozen_Query`):** Query accuracy and proper clipped log-loss on **disjoint unseen combinations** after immediate support experience.
2. **Retention (`Freeze_P_At_Query_Boundary`):** Performance when `P_t` updates and decay are disabled (`frozen_P = True`) throughout `is_query == 1`, verifying retained operator execution without feedback updates.
3. **Causal Contribution (`Native` vs `PostSupport_ZeroP` vs `ZeroP_Throughout`):**
   - `T1a_PostSupport_ZeroP`: Run identical native `(h, M, P)` support trajectory through step `k_supp - 1`, then zero ONLY `P_blocks = 0` at `t = k_supp` while keeping `(h, M)` intact.
   - `T1b_ZeroP_Throughout`: Enforce `eta_0 = 0` from `t = 0` (`CI-01`), separating in-support plasticity benefits mediated through `h`/`M` from `P_{k_supp}` itself at query time!
4. **Ordinary State Availability (`C0` Initially Retained vs Future `C3` Reset):** Initially permit native `M` and `h` to remain available during query execution (`C0`); never demand `P`-only sufficiency as a prerequisite to proving architecture-level acquisition in Phase I.

---

## 2. Strict Query Integrity Locks (`Gate 07`)

- **Zero `P` updates** during query scoring (`is_query == 1`).
- **Zero `lambda_P` decay** during query scoring (no passive shrinking of `P` across consecutive queries).
- **Zero authoritative feedback** during queries (`FB_due_mask == False` on every query step).
- **Zero terminal support-feedback flush** leaking into query evaluation under any future delayed extension; immediate support feedback is synchronous (`due_step = t`, verified before next step `t+1`).
- **Source-time association invariant:** Future delayed extensions must bind updates strictly to source-time `(z_src, p_src)` handles without contaminating query scoring.

---

## 3. Verified Endpoint Serializers & Anti-Abstention Rules

- Every evaluation emits all `12` required metrics:
  1. `forced_choice_acc` *(mandatory over 100% of queries — abstaining cannot raise forced score!)*
  2. `clipped_logloss` *(proper score over 100% of queries; `Unknown` maps explicitly to its predicted distribution, e.g. `[1/3, 1/3, 1/3]` under uniform prior = `1.09861` nats)*
  3. `brier`
  4. Calibration / ECE
  5. `identifiable_forced_acc` & `identifiable_clipped_logloss` *(distinguishing true learning failure from mathematical non-identifiability!)*
  6. `unresolved_forced_acc` & `unresolved_clipped_logloss` *(anti-leak check on ambiguous queries)*
  7. `coverage`, `abstention_rate`, `selective_acc_when_answered`, `selective_risk_when_answered` *(BANK-08 `Unknown` preservation without gaming)*
  8. Per-`support_rank` (`r in {3, 4, 5}`) breakdowns
  9. Per-`distinct_support_count` (`k_supp in {4, 8, 16, 24, 32}`) scaling curves
  10. Paired `Native - PostSupport_ZeroP` and `Native - ZeroP_Throughout` causal deltas (`12`-cluster `4,000`-resample bootstrap per seed)
  11. Learned vs Ordinary Frontier gaps (comparing `PlasticCTM` against `ExactHypBank_GF3`, `ExactEpisodicLookup`, and `AlgebraMatched` baselines)
  12. Per-episode acquisition CPU/wall time, parameter census, and mutable state size (`PREFLIGHT-RESOURCE-LEDGER.jsonl`).
