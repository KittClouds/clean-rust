# GEN-V4-02D — structural-depth decoupling, findings (V01)

**Track status:** Track B (V4-02D) executed. **Track A (V4-01A, 128-group capacity) not executed in this pass** (see §7).
**Isolation:** instrumented tree `gen-engine-v4-instr/` (copy of canonical sources plus the V4 changes below). Canonical `gen-engine/src` unchanged. Exposed populations only (S01, exposed R23). G0-T2 population not touched. No neural component. No parameter tuned.

**Labels:** VERIFIED, MEASURED, CORRECTED, INFERRED, UNOBSERVABLE, BLOCKED_BY_TELEMETRY, NOT_TESTED.

## 0. Disposition

- **D2 (dynamic Tier-1 protection) does not earn further development.** It leaves strong delivery, B4 losses and the named Tier-1 witness failure unchanged. Its one measurable effect is that the Tier-1 scored fraction rises (R23 81% → 92%), which does not move any delivered strong evidence.
- **D1 (fixed depth 24) improves strong recall, at 2.2× the delivered items and bytes and about 1.8× the warm p50 latency.** The gain is significant on S01 and marginal on R23 (CI touches zero). It is a resource trade, not a compact-delivery improvement. This does not establish a favourable quality–resource trade-off over the fixed alternatives (D0 is the compact reference).
- **D3 is identical to D1 by construction.** In this codebase the V3-AB configuration differs from V3-A only in structural depth (`v3_ab` and `v3_a` share the same admission and delivery). The directive's "wider delivery configuration" does not exist as a separate element. D3 results equal D1 results on every metric.

## 1. Source inspection (VERIFIED)

- `V3Config.structural_depth` (K_R) is the only difference between V3-A (10) and V3-AB (24). Both use `V3Admission::Continuous` and `V3Delivery::Original`.
- Truncation happens once, after the pool is ordered and capped by K_A: `pool_cands.truncate(structural_depth)`. For Continuous admission the pool is ordered by score only, so **Tier-1 members receive no pre-structural precedence**.
- The menu and physical delivery are built from the structurally scored set, so a larger K_R increases delivered items. Delivery budgets (24 items, 32,768 bytes; 1,500 tokens on R23) are the same in all arms.

## 2. Implementation (isolated tree)

- D2: `kr_eff = max(K_R, min(K1, 24))` where K1 is the number of admitted Tier-1 members of the pool (after K_A). Applied at the single truncation point. Trace accessor added (read-only): inventory pre-structural rank, tier, structurally scored, final rank.
- D0, D1, D3 reuse existing constructors (`v3_a`, `v3_ab`, `v3_ab`).

## 3. Parity (VERIFIED)

| Check | Mismatches |
|---|---:|
| R23 D0 vs frozen V3-A menus and deliveries | 0 |
| R23 D1 and D3 vs frozen V3-AB | 0 |
| S01 top-10, D0 vs registered V3-A; D1 and D3 vs registered V3-AB | 0 |

## 4. Primary measurements

| Population | Arm | Strong recall (mean) | Strong delivered (total) | Items (mean / total) | Bytes (mean) | Structural evaluations (mean) | Strong inventory not scored (total) | Warm p50 / p95 / p99 (µs) |
|---|---|---:|---:|---|---:|---:|---:|---|
| S01 | D0 (depth 10) | 0.899 | 64 | 10.0 / 399 | 4,088 | 10.0 | 8 | 26 / 48 / 131 |
| S01 | D1 (depth 24) | 0.947 | 71 | 22.0 / 880 | 9,027 | 22.0 | 1 | 43 / 76 / 94 |
| S01 | D2 (dynamic) | 0.899 | 64 | 10.1 / 404 | 4,144 | 10.1 | 8 | 32 / 50 / 73 |
| S01 | D3 (= D1) | 0.947 | 71 | 22.0 / 880 | 9,027 | 22.0 | 1 | 42 / 73 / 93 |
| R23 | D0 (depth 10) | 0.940 | 94 | 10.0 / 590 | 4,419 | 10.0 | 4 | 53 / 82 / 131 |
| R23 | D1 (depth 24) | 0.944 | 95 | 22.5 / 1,325 | 9,535 | 24.0 | 2 | 93 / 153 / 261 |
| R23 | D2 (dynamic) | 0.940 | 94 | 11.2 / 660 | 4,958 | 11.2 | 4 | 52 / 84 / 95 |
| R23 | D3 (= D1) | 0.944 | 95 | 22.5 / 1,325 | 9,535 | 24.0 | 2 | 86 / 127 / 151 |

R23 counts 59 answered queries (Q43 refused by all engine arms; see §7 note). S01 counts 40.

**Allocation.** Warm buffer and scratch capacity were stable in every arm. The allocation counts were identical across arms (S01 2,811 calls and 117,691 bytes per warm sweep; R23 5,903 calls and 266,160 bytes). Identical counts across arms that deliver different volumes indicate that the counting instrument does not capture per-arm allocation. **Arm-level allocation differences are NOT_TESTED here.**

**Tier-1 protection (D2 verification, §6.2 of the directive).** Tier-1 inventory members scored:

| Population | D0 (depth 10) | D2 (dynamic) | Tier-1 members still unscored under D2 |
|---|---:|---:|---:|
| S01 | 168 / 181 (93%) | 172 / 181 (95%) | 9 |
| R23 | 392 / 483 (81%) | 443 / 483 (92%) | 40 |

Mean K1 per query: S01 4.5; R23 8.2. Protection is partial. The extension only happens when K1 > 10, and it extends to K1 positions of a score-ordered pool, so Tier-1 members beyond that cutoff stay unscored. **Protection is not the intended guarantee under the pre-structural ordering.**

## 5. Contrasts against D0 (paired over queries)

| Contrast | Population | Mean Δ strong recall | 95% CI | Wins / losses | Strong evidence lost |
|---|---|---:|---|---|---:|
| D1 − D0 | S01 (39 queries with strong evidence) | +0.048 | [+0.012, +0.092] | 5 / 0 | 0 |
| D1 − D0 | R23 (55 queries with strong evidence) | +0.004 | [0.000, +0.011] | 1 / 0 | 0 |
| D2 − D0 | S01, R23 | 0.000 | [0, 0] | 0 / 0 | 0 |

D1 gains: S01 Q05 (3 items), Q12, Q16, Q29, Q34; R23 Q10 (1 item). D1 loses no strong evidence in either population.

## 6. Named witness boundary traces (R23)

| Witness | Inventory tier | Pre-structural rank (0-based) | D0 | D1 | D2 | Final status under D1 |
|---|---|---:|---|---|---|---|
| Q10 / DOC-057 | Tier 2 | 20 | not scored | scored, final rank 18, menu, **delivered** | not scored | **Full recovery** |
| Q44 / DOC-139 | Tier 1 | 16 | not scored | scored, final rank 23, menu, **not delivered** | not scored | **Partial recovery** (B7 payload) |
| Q51 / DOC-009 | Tier 2 | 28 | not scored | not scored | not scored | Unreachable at depth 24 |
| Q56 / DOC-199 | Tier 2 | 24 | not scored | not scored | not scored | Unreachable at depth 24 (rank 24 lies beyond depth 24's 0–23) |

- **Q44 / DOC-139** is the Tier-1 member that D2 was designed to protect. D2 extends the depth for this query to 15 (K1 = 15 admitted Tier-1 members), but DOC-139 sits at pre-structural rank 16 (0-based), one position beyond the extended depth. The protection rule counts Tier-1 members but truncates by position, so a Tier-1 member placed after the K1-th position is still excluded. This is the concern in the directive, confirmed on a real query.
- **Q10 / DOC-057** is Tier 2, so D2's Tier-1 rule does not apply to it. Only the fixed-depth arms reach it.

## 7. Items not executed or limits

1. **Track A (V4-01A, 128-group capacity) is not executed.** It needs a capacity change in the isolated tree (`MAX_GROUPS` and `MAX_QUERY_GROUPS` from 32 to 128, with winner-array memory scaling), the boundary battery (31–129 groups), synthetic query generation at each boundary, and historical parity. I have not started this. Q43 (33 tokens) is the only existing developmental case, and Track B does not depend on it.
2. **Q43 refusal** is unchanged in every arm: the native 32-group limit applies. No Q43 result can be claimed.
3. **Warm-latency variance.** Single host; the D1 vs D0 p50 ratio (about 1.8) is measured within this run, not across hosts.
4. **Quality–resource criterion.** D1 is a resource-heavy quality gain, and the R23 CI touches zero. D2 is not a favourable trade-off. Neither operator is an adoption candidate under the directive.
5. **Allocation instrument** does not resolve arm-level differences (§4).

## 8. Interpretation

- Scoring more structural candidates recovers evidence, but at a resource cost proportional to delivered volume. Depth alone, under score-only pre-structural ordering, is the lever.
- Tier-1 protection by a depth rule cannot guarantee inclusion when the pre-structural ordering is score-based. A guarantee would need an ordering change, which the directive reserves for a separate flight.
- The named Tier-1 failure (Q44 / DOC-139) is a payload failure under D1, not a structural one, so depth alone cannot repair it.

## 9. Smallest justified next step

- Track A (capacity) on its own merits, then a separate pre-structural ordering flight that places Tier-1 members ahead of Tier-2 inside the structural depth, measured against D1's resource profile.
- No operator is nominated for adoption.
