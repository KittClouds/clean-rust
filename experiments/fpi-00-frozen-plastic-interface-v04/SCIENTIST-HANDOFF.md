# SCIENTIST-HANDOFF · `fpi-00-frozen-plastic-interface-v04` (`Stage 0A.2R v04`)

**To:** Scientist 1, Owner, and Kestrel Reference Archive (no scope change to Kestrel)  
**From:** Antigravity (Operator)  
**Disposition:** **`BOUNDED_NEGATIVE_CONFIRMATION_HOLD`** (`Qualification = HOLD`)  
**Decision Rule:** Neural semantic-binding engineering inside `FPI-00` is **concluded**. Submitted alongside [TYPED-INTERFACE-ADAPTIVE-READINESS-PROPOSAL.md](file:///C:/code%20land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v04/TYPED-INTERFACE-ADAPTIVE-READINESS-PROPOSAL.md) (`DESIGN_ONLY`).

## 1. What the Rescue Recovered vs What Failed Confirmation

- **Recovered & Verified (`DEV_B_CONFIRM`):**
  1. Attention-pooled dual-depth (`L14+L15`) readouts hit **`observed_value = 1.0000`** (`STREAM = 1.0000`) and **`relation_role = 1.0000`** (`STREAM = 1.0000`, completely repairing `v03`'s `0.8681` miss).
  2. Query localization (`loc_qry_ctx = 0.9889`, `loc_qry_ent = 0.9542`, `exact_qry_addr = 0.9555`, `STREAM = 1.0000`) and lexical-transfer role binding on single-word seen grammars (`BC_C1..C3`: **`1.0000`** `corr_3cls`, `swap_recall`, `bin_ba`) succeeded.
  3. Inherited gates all passed: `NC_06` `0.3542` (`CI_hi <= 0.417 <= 0.45`), `same_ctx = 0.6450`, `same_ent = 0.7333`, `same_key = 0.8256`, `bin_role_swap = 0.7042` (`+22.1 pp` vs `v03`), `correspondence_3cls = 0.7167`.
  4. Destroying exact correspondence drops accuracy to chance (`0.3417`); dropping `L_span` leaves `0.0000` address localization; `L14_conv` alone beats `L15_global` alone on unseen `TUNE` syntax (`0.8222` vs `0.7000`).
- **Remaining Operational Failures on `DEV_B_CONFIRM`:**
  - `swap_recall = 0.5000 < 0.60`, `wrong_query_address_commits = 13 > 0`, `stream_slice_exact_obs_addr_acc = 0.3846`.
  - **Oracle Ladder Proof (`D0 -> D1 -> D4`):** Providing ONLY gold unordered `Observation` spans (`D1`) jumps `R4` from `0.7167 -> 0.8833` and `swap_recall` from `0.5000 -> 0.7583` (`BC_C6 loc_obs = 0.10`, `BC_C8 loc_obs = 0.15`), while `D4` (`gold roles`) hits `1.0000`. Thus, linear `SpanPtr` heads over frozen `L14+L15` word states cannot locate `Observation` operand boundaries reliably across novel grammatical prepositions or shared-prefix multiword phrases without explicit grammar coverage.

## 2. Transfer Notes for Kestrel (Scope Unchanged)

1. Always enforce **training-time auxiliary span cross-entropy** (`L_span = 0` collapses address grounding to `0%` despite `0.71` sequence classification).
2. Always include **preceding, intervening, and following** cue regions (`[pre, a1, mid, a2, post]`) and antisymmetric orientation `Gamma(a, b) = -Gamma(b, a)` paired with `AMBIGUOUS_REPEATED` / missing gating.
3. For zero-shot syntax generalization of observation boundaries (`D1 - D0 = +25.8 pp` swap recall gap), span localization itself—not merely downstream role routing—is the primary remaining bottleneck on frozen `LFM3` features.

## 3. FPI Next Step

Proceed directly to **Stage `0A.3-T` (`DESIGN_ONLY` proposal attached)** using the typed deterministic public interface to test computational plasticity (selective change, delayed persistence, interference resistance) cleanly without making adaptive research wait on open-world neural parsing.
