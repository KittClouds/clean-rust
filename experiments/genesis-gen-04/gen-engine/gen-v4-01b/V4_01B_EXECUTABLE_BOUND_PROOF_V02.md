# V4-01B executable bound proof (V02)

**Status:** derivation for the competitive scalar scheduler implemented in the isolated tree `gen-engine-v4-01b`.
**Supersedes:** the open items of `V4_01B_BOUND_DERIVATION_V01.json` (D5 numerical constants, D4 candidate envelope). V01 is preserved unchanged.
**Bound contract:** `V4-01B-BC-02`. **Scope of any certificate built on it:** inventory-relative (see section 9).

## 1. Source binding

### 1.1 Reference source (cap-32 FOB reference, byte-identical to the isolated tree before patching)

| File | SHA-256 | Role in the proof |
|---|---|---|
| `src/direct_runtime.rs` | `51138eb2113e166a872d30384bd7cdcf13b8925614a4f8de6bb9815757ff7597` | structural scorer, pool construction, structural depth truncation |
| `src/v3_math.rs` | `1fbf4e002c125eaf8807e4a70ffb0c68c903642c6a33ec67f8ff62cc9051fd6f` | V3 admission, `coherence_multiplier_bound` |
| `src/pipeline.rs` | `0e5ffdebdbefd77a2c34da63a605798e1bd09635226585ba5616c3f75193030a` | `build_v3`, base configuration |
| `src/engine.rs` | see identity manifest | `VariantConfig` defaults (coherence weights, decay, floor) |
| `src/profile.rs` | see identity manifest | GEN base profile (passive window, stale factor) |
| `src/telemetry.rs` | `80f71d588d0191bdb75a9cdcacfdbf33a647bece502542cb0e1b3cafe33f80f1` | StageTelemetry (unchanged; see section 10) |

Reference tree aggregate (27 files, `tree_identity.py`): `c5d05f360de7c18ebf088a845ce3f4965dd5c81c330d86ad0933032838fb08c2`. The isolated tree before patching has the same aggregate.

### 1.2 Line bindings (reference `direct_runtime.rs` unless stated)

| Step | Lines | Content |
|---|---|---|
| Pool key construction (frozen/ACQ) | 1820–1883 | `cs = lexical * cf(cov)`, sorted |
| V3 pool (admission, K_A, K_R) | 2583–2687 | tiered/continuous key; `truncate(k_a)` at 2669–2672; `truncate(structural_depth)` at 2674 |
| Structural loop start | 1905 | `for ci in 0..pool_cands.len()` (moved to `structural_score_one` in the isolated tree) |
| Winner occupancy, `matched_total` | 1909–1916 | `matched_total = max(matched_raw, 1)` |
| Field grouping | 1918–1948 | per-field `by_field` (no cross-candidate state) |
| `f_cov` | 1972 | `f_groups / matched_total` |
| Proximity `prox` | 1974–2016 | `1 / (1 + excess / decay)` or 0 when `proximity_weight == 0` |
| Order `ord` | 2018–2069 | ordered fraction (singleton returns 1) |
| Passive role | 2071–2092 | `ord = bonus` or `0.5` when passive matched |
| Phrase `phr` | 2094–2100 | `{0, 1}` |
| Segment `seg_c` | 2101–2116 | `max_segment count / matched_total` |
| Coherence | 2118–2125 | `coh = f_cov * (w_p*prox + w_o*ord + w_ph*phr + w_s*seg)`; `best_coh` = max over fields |
| Final score | 2128 | `final = (cs * (1.0 + best_coh)) as f64` |
| Entropy additive (E3/E4) | 2131–2146 | additive term; unsupported (section 7) |
| Metadata hard filter / soft factors | 2147–2189 | exclusion or multiplicative decrease |
| Store | 2190–2191 | `doc_final_scores`, `pool_scored` |
| Ranking comparator | 2194–2220 | `final` descending by `total_cmp`, ties by internal index ascending |
| Query-level bound (existing) | `v3_math.rs` 286–296 | `coherence_multiplier_bound`: `1 + w_p + w_o*ord_max + w_ph + w_s` with `ord_max = max(bonus, 1, 0.5)` under passive |
| Adjustment bound (existing) | `v3_math.rs` 300–305 | `max(stale, 1)` |
| Base profile | `profile.rs`, arm `FrozenProfile::Gen`: passive window 6, bonus 0.85, stale 0.10; M06 disabled | V3 arms build on `v3.acq.base` (`pipeline.rs` 156–170) |
| Coherence defaults | `engine.rs` 74–92 | `proximity_weight 0.35`, `order_weight 0.15`, `phrase_weight 0.30`, `segment_weight 0.20`, `proximity_decay 12.0`, `coverage_floor 0.2`, `coverage_exponent 2.0`, `m05_voice_order_bonus 1.0` (overridden to 0.85 by GEN) |

### 1.3 Isolated-tree implementation (`gen-engine-v4-01b/src`)

| Item | Location |
|---|---|
| Per-candidate scorer (verbatim loop body, hard-filter `continue` becomes `return None`) | `direct_runtime.rs` `structural_score_one` (line 1565) |
| Envelope multiplier `K` | `direct_runtime.rs` `competitive_multiplier` (line 1866) |
| Top-k maintenance | `direct_runtime.rs` `insert_top` (line 1905) |
| Competitive scan, guard, certificate | `direct_runtime.rs` `competitive_scan` (line 1924) |
| Dispatch (exhaustive/historical vs competitive) | `direct_runtime.rs` `search_into_impl`, multiplier selection at line 2400 |
| Certificate and audit types | `src/competitive.rs` |
| Patch scripts (reproducible) | `gen-v4-01b/patch_v4_01b.py`, `patch2_v4_01b_controls.py`, `patch3_v4_01b_guard.py` |

Equivalence of the moved loop body is established by behaviour, not assumed: the historical verifier output on R23, S01 and CONTROLS (arms T0, T1, V3-0, V3-A, V3-AB) is byte-identical to the registered reference output (`raw/verify_v401b_parity_final.json`, SHA-256 equal to `fob-v4/verify_reference.json`).

## 2. Scoring path (what the proof binds to)

For a candidate `d` with stored pre-structural key `cs` (an `f32` already in the pool, `cs = lexical * cf(cov)` or the continuous key):

1. `matched_total = max(matched_raw, 1)`, `matched_raw` = number of groups with a winner (`0 ≤ matched_raw ≤ group_count`).
2. For fields `fi ∈ {0, 1}`: `f_groups` = popcount of groups present in field `fi`, so `0 ≤ f_groups ≤ matched_raw ≤ matched_total`.
3. Components (each computed in `f32`):
   - `f_cov = f_groups / matched_total`
   - `prox = 1 / (1 + excess / decay)` with `excess ≥ 0`, `decay > 0`; or `0` when `w_p = 0`
   - `ord` = ordered fraction `ord_count / n`, `ord_count ≤ n`; or `1.0` when `n ≤ 1`; or the passive value `bonus` or `0.5`
   - `phr ∈ {0, 1}`
   - `seg = max over segments of (count / matched_total)`
4. `coh_fi = f_cov * (w_p*prox + w_o*ord + w_ph*phr + w_s*seg)` evaluated left to right; `best = max(0, coh_f0, coh_f1)` updated only on strict increase.
5. `M1 = fl(1 + best)`, `final32 = fl(cs * M1)`, `final = final32 as f64` (exact widening).
6. Post-coherence steps only decrease `final` (section 4.4); entropy additive is excluded (section 7).

## 3. Supported configurations (proof domain)

The proof covers a configuration exactly when `competitive_multiplier` returns `Ok`. It returns `Err` (declared fallback) otherwise. The supported domain is:

- **Admission:** `V3Admission::Continuous { gamma }` for any `gamma`. (`gamma` enters only the stored key `cs`, which the proof takes as given.)
- **Entropy:** `entropy = None` (no additive arm).
- **Weights:** `w_p, w_o, w_ph, w_s` finite and `≥ 0`.
- **Decay:** `proximity_decay` finite and `> 0`.
- **Passive:** if `m05_passive_max_window` is set, `m05_voice_order_bonus` finite and `≥ 0`; the order ceiling is `O = max(bonus, 1, 0.5)`.
- **Metadata:** `m06_text_stale_factor` (if set) in `[0, 1]`; `m06_meta_mode` may be `Disabled`, `HardFilter` (excludes; never raises), or `SoftFloor0p05` (multiplies by `0.05`).
- **Order scope:** any `OrderScope` (each yields an ordered fraction in `[0, 1]`).

The V3-A and V3-AB arms (GEN base: passive window 6, bonus 0.85 so `O = 1`; stale factor 0.10; M06 disabled) are inside the domain. Measured: the audit reports `unsupported = 0` on every evaluated candidate of R23, S01, CONTROLS, LONGPROSE and the SCALE-DEV configurations.

## 4. Derivation

Let `u = 2^-24` (unit roundoff of IEEE-754 binary32 with round-to-nearest). Let `O` be the order ceiling from section 3 and

`W = w_p + w_o*O + w_ph + w_s` (real sum of the f32 weight values, each exactly widened to f64; the weights are nonnegative by the domain).

### 4.1 Component ceilings (L1)

Every component is finite and bounded on the scoring path:

- `0 ≤ f_cov ≤ 1`: `f_groups ≤ matched_total` and the f32 quotient of nonnegative integers with `a ≤ b` is `≤ 1`.
- `0 ≤ prox ≤ 1`: `excess ≥ 0`, `decay > 0`, so `1 + excess/decay ≥ 1` and its reciprocal is `≤ 1`; rounding preserves `≤ 1` because `1` is representable.
- `0 ≤ ord ≤ O`: ordered fraction `≤ 1`; passive values are `bonus ≤ O` or `0.5 ≤ O`.
- `phr ∈ {0, 1}`.
- `0 ≤ seg ≤ 1`: a segment mask is a subset of matched groups, so its popcount is `≤ matched_total`.

### 4.2 Rounding model (L2)

For nonnegative normal-range `x, y`, `fl(x ⊙ y) = (x ⊙ y)(1 + δ)` with `|δ| ≤ u` for `⊙ ∈ {+, ×, /}`. This model is applied only to results in the normal range (section 6 excludes subnormal intermediates); the smallest nonzero intermediate that can arise is a product involving a nonzero coherence component, which is at least `min(1/(1+E/decay), 1/32)·min(w) ≫ 2^-126` for every admissible configuration, so no subnormal intermediate occurs. Exact zeros are exact.

### 4.3 Coherence sum (L3)

Let `t_k = fl(w_k c_k)` with `c_p = prox`, `c_o = ord`, `c_ph = phr`, `c_s = seg`. Then `t_k ≤ w_k c_k (1 + u)`. The sum is evaluated left to right in three additions. For nonnegative terms, `fl(a + b) ≤ (a + b)(1 + u)`, and by induction on the nested additions

`S_fl ≤ (1 + u)^3 (t_p + t_o + t_ph + t_s) ≤ (1 + u)^4 (w_p prox + w_o ord + w_ph phr + w_s seg) ≤ (1 + u)^4 W`,

using `prox, ord, phr, seg ≤ 1, O, 1, 1` respectively.

### 4.4 Coherence and best coherence (L4)

`coh_f = fl(f_cov * S_fl) ≤ (1 + u) f_cov S_fl ≤ (1 + u)^5 W =: B`.

Hence `best ≤ B` (the maximum over fields of values each `≤ B`, starting from `0`).

### 4.5 Final score (L5)

`M1 = fl(1 + best) ≤ (1 + B)(1 + u)`, and `final32 = fl(cs * M1) ≤ cs * M1 * (1 + u) ≤ cs * (1 + B)(1 + u)^2` for `cs ≥ 0` in the normal range (section 6 excludes subnormal `cs`).

Define `K0 = (1 + B)(1 + u)^2`. Then `final32 ≤ K0 * cs`.

Metadata steps (L6): `HardFilter` removes the candidate; `SoftFloor0p05` multiplies by `0.05`; a stale factor multiplies by `sf ∈ [0, 1]`. Each multiplication by a factor in `[0, 1]` cannot increase a nonnegative value, so `final_after ≤ final32 ≤ K0 * cs`.

### 4.6 Implemented envelope (L7)

The implementation uses `K = K0 * (1 + 2^-40)` and the envelope `U_i = fl64(K * cs_i)`. Since `fl64(K cs) ≥ K cs (1 - 2^-53)` and `(1 + 2^-40)(1 - 2^-53) ≥ 1`, we have `U_i ≥ K0 cs_i ≥ final_i` for every evaluated candidate, where `final_i` is the f64 widening of the computed final score. The comparison `final_i ≤ U_i` and the scheduler's comparison `U_i < kth` are therefore sound for the computed values.

### 4.7 Numerical value for the V3 weights

With `u = 2^-24`, `w_p = fl32(0.35)`, `w_o = fl32(0.15)`, `w_ph = fl32(0.30)`, `w_s = fl32(0.20)` and `O = 1`:

- `W = 1.0000000149011612`
- `B - 1 = 3.1292442503882967e-07`
- `K0 = 2.0000005513430485`
- `K = 2.0000005513448675` (recorded in every competitive certificate as `k_multiplier_bits`)

Because `K ≈ 2`, `U_i ≈ 2 cs_i`: the global envelope of V01 (D3) is retained, now with an explicit rounding allowance. The f32 accumulation chain of V01 D5 is thereby closed: the allowance is `K0 - 2 ≈ 5.5 × 10^-7` relative, derived above, not an arbitrary epsilon.

## 5. Ranking comparator and tie behaviour (L8)

The historical comparator is final score descending by `f64::total_cmp`, ties by internal document index ascending (`direct_runtime.rs` 2194–2220). The scheduler uses the same comparator (`insert_top`). For equal finals the lower internal index ranks first. Candidate visit order is the pool order (`cs` descending, index ascending, verified by the guard `InventoryOrderViolation`).

Stop rule: with `k` evaluated candidates in the top set, stop before candidate `c` only if `U_c < kth_exact` (strict). Equal envelopes are evaluated. Any candidate `x` not evaluated satisfies `final_x ≤ U_x ≤ U_c < kth`, so it cannot enter the top-k. The k-th exact score over the evaluated subset is `≤` the k-th over the full inventory, so the rule is conservative. Excluded (hard-filtered) candidates never enter the ranking under either arm.

Signed zero: `final = ±0` exactly when `cs = ±0`. IEEE comparison treats `-0 = +0`, and both arms use the same comparator, so the result is deterministic. Zero keys are audited (`zero_key`).

## 6. Numerical domain and unsupported states

| State | Handling | Basis |
|---|---|---|
| Nonnegative finite normal `cs` | proof applies | L5 |
| Zero `cs` | `final = 0`, `U = 0`, `final ≤ U` holds | exact zero |
| Signed zero key | treated as zero; IEEE comparisons | section 5 |
| Subnormal `cs` (`0 < cs < f32::MIN_POSITIVE`) | fail closed: `FallbackUnsupported("NonFiniteSubnormalOrOutOfRangeKey")` | section 4.2 model not valid below the normal range |
| `cs` non-finite or `> f32::MAX/4` | fail closed (same reason family) | overflow headroom: `cs * 2.0000006 < f32::MAX` |
| Inventory not sorted by `(cs desc, index asc)` | fail closed (`InventoryOrderViolation`) | visit order is required for the stop rule |
| Subnormal intermediate (coherence components) | excluded by the bound on nonzero components (section 4.2) | `≥ 2^-100` for admissible configurations |
| Negative or non-finite coherence weight | `Err(NegativeOrNonFiniteCoherenceWeight)` (fallback) | model assumes nonnegative weights |
| `proximity_decay ≤ 0` or non-finite | `Err(ProximityDecayUnsupported)` (fallback) | avoids `0/0` in prox |
| Stale factor outside `[0, 1]` | `Err(StaleFactorOutsideUnitInterval)` (fallback) | multiplicative decrease required |
| Passive bonus negative or non-finite | `Err(PassiveBonusUnsupported)` (fallback) | ceiling `O` undefined |
| Entropy arm (any) | `Err(EntropyArmUnsupported)` (fallback) | additive term after coherence has no envelope (V01 D3 exclusion) |
| Tiered admission | `Err(NonContinuousAdmissionUnsupported)` (fallback) | ranking is not by `final` over the pool |
| `k = 0` | fallback `ZeroRequestedK` | no top set |
| `inventory < k` | complete inventory evaluated (`InventoryBelowK`), no pruning | section 5 |
| Envelope violation observed (`final > U`) or non-finite final | `FallbackBoundViolation`: remaining inventory evaluated, certificate `NOT_CERTIFIED_BOUND_VIOLATION` | directive 7.1: a violation invalidates the contract |
| `unsupported` multiplier in the exhaustive audit | counted in `BoundAudit.unsupported` | audit field |

Every fallback runs the historical exhaustive loop and emits `NOT_CERTIFIED_FALLBACK_EXHAUSTIVE`; no competitive exactness certificate is produced in these states.

## 7. Entropy and additive arms

The additive arms add a term after coherence (`direct_runtime.rs` 2131–2146) that is not covered by the envelope. They are excluded from the competitive scheduler by the domain rule. They are not authorized by this flight. The PCI arms modify the stored key rather than adding after coherence; they are also excluded in the same guard (`entropy.is_some()`), a conservative choice declared here.

## 8. Cardinality-bound audit (directive section 4.3)

Audited behaviour (source-verified, not assumed):

- Singleton proximity: when `f_groups ≤ 1`, `bs = 1` and `excess = 0`, so `prox = 1` exactly. It is **not** zero.
- Singleton order: `ordered_frac_slice` returns `1.0` when `n ≤ 1` (`direct_runtime.rs` 3903–3905). It is **not** zero.
- Phrase: `exact_phrase_slice` (3918–) is an indicator in `{0, 1}`; it cannot be assumed zero for a singleton group set without the positional check.
- Segment: `seg = count / matched_total`; for a singleton the value is `1/matched_total` only if the group falls in one segment, which requires positional data.

Conclusion: a tighter candidate bound requires per-field `f_groups` (positional occupancy) and per-segment counts, i.e. positional work. The positional-free quantities available before scoring are `matched_total`, `cs`, and `W`; with these alone the sharp ceiling is the one in section 4. **No cardinality-tightened envelope is registered or used.** The directive's optional cardinality arm is therefore not run.

## 9. What a certificate asserts (scope)

A certificate asserts, for the supplied frozen admitted inventory `I` and comparator `C`: the returned scalar prefix equals the exact top-k of `{structural score of d : d ∈ I}` under `C`, given the envelope of sections 4–6.

It does **not** assert: corpus-wide completeness (`I` is the post-K_A inventory); identity binding; complete witness-set delivery; factual correctness; epistemic sufficiency. The certificate is inventory-relative and is a future V4-05 input.

## 10. StageTelemetry

`telemetry.rs` is byte-identical to the reference. The isolated tree measures `size_of::<StageTelemetry>() = 512` bytes and `align_of = 8` (test `stage_telemetry_size_and_alignment_recorded`). The existing `size ≤ 512` assertion is at its ceiling; the measured value is recorded rather than inferred.

## 11. Empirical checks (not substitutes for section 4)

Measured on the registered populations and the developmental populations (section 4 of the findings file): zero envelope violations; maximum observed `final / cs` ratio `1.7000001` (consistent with V01 D4); maximum `final / U` ratio `0.85`; minimum slack `U - final ≈ 0.065` on R23/S01/CONTROLS. These confirm the proof's conclusion does not fail on the populations; they do not establish it.

## 12. Unresolved source references

The directive names `art_fbba9edeb5442f68`, `art_ea46610edad7f13c` and `art_375298964d84a8c6`. Each returns `node not found` in the Kammi Library (checked this session). The bindings in sections 1–2 are therefore to source hashes and line numbers, which are verified directly.

## 13. Result

`BOUND_PROOF_ESTABLISHED` for the supported domain of section 3, with the fallbacks of section 6. The Phase A numerical constants are fixed (section 4.7). The candidate envelope is `U_i = K cs_i` with `K = 2.00000055134486…`.
