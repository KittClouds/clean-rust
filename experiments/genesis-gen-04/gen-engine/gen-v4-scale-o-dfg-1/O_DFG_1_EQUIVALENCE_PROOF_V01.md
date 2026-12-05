# O-DFG-1 equivalence proof (V01)

**Code:** `src/dfg_gate.rs` (predicates), `src/direct_runtime.rs` (`dfg_prepare`, `dfg_a1`, `dfg_b1`, `dfg_decision`, `dfg_shadow_check`).

## 1. Historical reference

For document `d` with active groups `0..G-1`, `W(d) = { g : w[d,g] != None }` where `w[d,g]` is the final retained winner kind. Let `df(k) = winner_df(k)` and `n = external_ids.len().max(1) as f32`.

`R(d) = min_{g in W(d)} df(w[d,g]) as f32 / n`, and `R(d) = f32::INFINITY` when `W(d)` is empty. The historical decision is `R(d) <= theta`.

## 2. Claim E: existential equivalence

**Statement.** For finite `theta`, `R(d) <= theta` iff there exists `g in W(d)` with `df(w[d,g]) as f32 / n <= theta`.

**Proof.**

1. `usize -> f32` conversion is monotone non-decreasing: `x <= y` implies `fl(x) <= fl(y)`.
2. For a fixed positive `n`, `x -> fl(x / n)` is monotone non-decreasing, because IEEE division is correctly rounded and `n > 0`.
3. Composing (1) and (2): `m_1 <= m_2` (integers) implies `fl(fl(m_1)/n) <= fl(fl(m_2)/n)`. Hence for a finite set of integers `{df_g}`, `fl(fl(min_g df_g)/n) = min_g fl(fl(df_g)/n)`. The minimum commutes with the rounding.
4. Therefore `R(d) = min_g a_g` with `a_g = fl(fl(df_g)/n)`. Then `min_g a_g <= theta` iff `exists g: a_g <= theta`. This is the standard property of a minimum over a finite set, valid for any real `theta`; for finite `theta` the comparison is exact.

**Empty case.** With `W(d)` empty, `R(d) = INF`. For finite `theta`, `INF <= theta` is false. The existential over an empty set is false. The two agree.

**The only disagreement.** `INF <= INF` is true, so for `theta = INF` the empty case disagrees with the existential. Non-finite thresholds therefore use the historical expression (fallback guard, section 5). `theta = NaN`: both sides are false under the historical inclusive comparison, but the guard routes it to the historical path regardless.

**Numerical check.** The commutation of section 3 was verified on 200,000 randomized cases against float32 arithmetic with zero mismatches (`O_DFG_1_SYNTHETIC_FIXTURES_V01.json`, `claim_e_randomized_bare_gate_matches_historical`).

## 3. Strict-threshold control

`passes(df, n, theta, strict=true)` evaluates `df as f32 / n < theta`. At exact equality (`theta = fl(df/n)`) it differs from the inclusive decision. Used only as a defect control.

## 4. Claim W: winner membership

Every non-None value written to `winners_kind[base + g]` is `kinds[k]` for `k < cnt` of the group's own expansion list `g_items[g]`. Verified by audit of the O-SEL-1-derived source:

- additive path: `winners_kind[slot] = kinds[k]` only when the slot is `None`;
- non-additive path: `winners_kind[slot] = kinds[k]` when `cand_sc > prev_sc` (literal-first skips do not write);
- the only other write is `fill(WinnerKind::None)` at first touch of a document.

Therefore `w[d,g]` is an expansion of group `g`, for additive, non-additive and mixed groups alike. Retained-kind semantics are not redefined.

## 5. Fallback

For non-finite `theta`, eligibility uses `min_df_ratio` directly. In validated configurations `theta_df` lies in `[0, 1]`, so the fallback is not reached on populations; it is covered by the fixture `nonfinite_thresholds_take_the_historical_fallback` and by the engine guard.

## 6. Scope

The proof covers the eligibility predicate only. It does not change winner selection, accumulation order, scores, tier assignment or the coverage and visibility tests, which all retain their positions in the eligibility order.
