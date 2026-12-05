# GEN Engineering Flight 03 · GEN-V3-MATH-01 — Decision-Surface Stability and Witness Utility

**Nature:** a bounded developmental investigation on previously exposed instruments (NEON S01, GEN-04 Dev V02, GEN-00 G-E and unobservable). It is proposed, AI-only, single-operator evidence: not independently reviewed, not a qualification. Gate 4 was not touched, and no new annotation was done.

**Records:**
- Lock (frozen before measurement): [`results/GEN_V3_MATH_01_LOCK_V01.json`](results/GEN_V3_MATH_01_LOCK_V01.json) (`df09add7…`).
- Full results: [`results/GEN_V3_MATH_01_RESULTS_V01.json`](results/GEN_V3_MATH_01_RESULTS_V01.json).
- Compact summary: [`results/GEN_V3_MATH_01_SUMMARY_V01.md`](results/GEN_V3_MATH_01_SUMMARY_V01.md).

## Part A — the 32 recovered V02 deliveries are candidate removal, not normalization

The cases were every V02 query where native GEN-ACQ v02 failed and V3-B (tiered, K_R 24, with candidate scoring identical to v02) succeeded: 32. Controls were 16 both-complete and 16 both-incomplete queries, chosen by SHA-256(query_id) order.

| Observation (32 recovered cases) | Value |
|---|---|
| Native v02 pool size / menu capacity | 28 / 24 for every case, so the menu is oversubscribed |
| Retained K_R 24 subset fits the menu | 32/32 |
| Retained candidates' raw scores and evidence features bit-identical to native | 32/32 |
| Replay R1 (native pool, native normalization) reproduces the native menu | 64/64 (cases and controls) |
| R1: witnesses in menu / complete | 0/32 / 0 |
| R2 (retained subset, subset normalization): witnesses in menu / complete | 32/32 / 32 |
| R3 (retained subset, **full-pool** normalization): witnesses in menu / complete | 32/32 / 32 |
| R4 (native pool, **subset** normalization): witnesses in menu / complete | 0/32 / 0 |
| Frozen GEN (native) / **frozen GEN with an ExactLimit(24) pool** | 0 / **32** complete |

**Attribution:** 32/32 are *candidate removal relieving menu oversubscription*. Normalization changes nothing in either direction:

- R3 equals R2, so applying the full-pool normalization to the retained subset still recovers every case.
- R4 recovers nothing, so applying the subset normalization to the full pool recovers no case.
- In all 32 cases, `max_v2` and `m_pool` are identical between the full pool and the subset, because the removed candidates held neither maximum.

The mechanism:
- The 4 candidates that pre-structural truncation removes would, after positional coherence, have outranked the witness in M01.3. In all 32 cases the witness sits at native pool position 26 (0-based) of 28.
- Removing them lets the whole retained set fit the menu.
- This is a property of the **frozen GEN decision surface**, not of the V3 operators: frozen GEN capped at 24 recovers the same 32.
- Controls: GEN-K24, v02 and GEN each give 16/16 on the both-complete controls, and all 32 controls are unchanged.
- The cases are M06.1 adversarial 24 and M05.2 adversarial or opportunity 8. These are metadata-conflict and role-swap structures, where structural reordering promotes foils above a witness that ranked well before coherence.

## Part B — adaptive witness utility (common V3-AB inventory, scores and menu)

All arms keep a = 0.60, b = 0.40, c = 0.25, η = 0.10 and τ = 0.12, and share coverage, cost, feasibility, ties and packing. V3-ABC-WU re-expresses V3-ABC through the new path and is identical to it on every instrument. V3-AB, V3-AB-Ratio and V3-ABC reproduce their Flight-02 S01 deliveries and Gate-3 completeness exactly.

### NEON S01 delivered evidence

| Arm | Items | Bytes | Relevant delivered | Packet precision | Evidence recall | Complementary sets | Empty | Same-count ranked prefix: relevant / sets |
|---|---:|---:|---:|---:|---:|---|---:|---|
| GEN (frozen) | 358 | 171,353 | 95 | 0.265 | 0.613 | 3/4 | 1 | — |
| V3-AB (fixed) | 880 | 372,972 | 130 | 0.148 | 0.839 | 3/4 | 0 | — |
| V3-AB-Ratio | 29 | 5,901 | 21 | 0.724 | 0.205 | 0/4 | 21 | 21 / 0 |
| V3-ABC | 41 | 9,814 | 35 | **0.854** | 0.393 | 0/4 | 1 | 36 / 0 |
| V3-ABC-R | 196 | 59,448 | 65 | 0.332 | 0.551 | 2/4 | 0 | **76 / 3** |
| V3-ABC-N | 45 | 11,446 | 36 | 0.800 | 0.397 | 0/4 | 1 | 37 / 0 |
| V3-ABC-RN | 413 | 157,309 | 98 | 0.237 | 0.680 | 3/4 | 0 | 98 / 3 |

**Relative-relevance × redundancy-removal factorial (S01):**

| Metric | Main effect R | Main effect N | Interaction (DoD) |
|---|---:|---:|---:|
| Relevant delivered | +46 | +17 | +32 |
| Items delivered | +262 | +111 | +213 |
| Packet precision | −0.542 | −0.074 | −0.041 |
| Evidence recall | +0.221 | +0.066 | +0.125 |

### Historical instruments (original budgets)

| Set | Arm | Complete | vs GEN (reg / imp) | vs V3-AB (reg) | Items | Same-count prefix complete | Role-swap delivery; positive margins | Multi-witness complete |
|---|---|---:|---|---:|---:|---:|---|---|
| V02 (1,200) | GEN / V3-AB | 904 / 936 | — | — | 27,648 / 27,648 | — | 44 / 48; 48 | 144 / 144 |
| V02 | V3-ABC | 736 | 168 / 0 | 200 | 1,500 | 736 | 44; 48 | 0/144 |
| V02 | V3-ABC-R / -N / -RN | 792 each | 144 / 32 | 144 | 13,868 / 13,356 / 15,500 | 792 each | 48; 48 | 0/144 |
| G-E (144) | GEN / V3-AB | 135 / 135 | — | — | 1,632 / 1,957 | — | — | 39 / 39 |
| G-E | V3-ABC / -N | 120 | 15 / 0 | 15 | 168 / 320 | 96 | — | 24/48 |
| G-E | V3-ABC-R | 121 | 14 / 0 | 14 | 243 | 97 | — | 25/48 |
| G-E | **V3-ABC-RN** | **135** | **0 / 0** | **0** | **924** | 111 | — | **39/48** |
| Unobservable (40) | every arm | 0 | — | — | 24–264 | — | — | — |

On insufficient-evidence queries every arm delivers on 16/16; there is no abstention. Zero-overlap controls get a non-empty delivery on 4 (GEN) or 7 (V3 arms) of 24.

## Part C — why witnesses are missed (evaluated against the final selected set)

| Instrument | Arm | Absent from menu | Coverage saturation | Redundancy penalty | Insufficient relevance | Resource infeasible |
|---|---|---:|---:|---:|---:|---:|
| S01 (relevant passages) | V3-ABC(-WU) | 36 | 28 | 1 | **66** | 0 |
| S01 | V3-ABC-R | 36 | 25 | **33** | 7 | 0 |
| S01 | V3-ABC-N | 36 | 33 | — | **61** | 0 |
| S01 | V3-ABC-RN | 36 | 26 | — | 6 | 0 |
| V02, incomplete queries (witnesses) | V3-ABC(-WU) | 24 | **272** | 72 | 0 | 0 |
| V02 | V3-ABC-R | 24 | 144 | **104** | 0 | 0 |
| V02 | V3-ABC-N | 24 | **272** | — | 0 | 0 |
| V02 | V3-ABC-RN | 24 | **144** | — | 0 | 0 |
| G-E | V3-ABC / -N | 2 | 0 | — | **22** | 0 |
| G-E | V3-ABC-R | 2 | 0 | **21** | 0 | 0 |
| G-E | V3-ABC-RN | 2 | 0 | — | 0 | 7 |

The missed witnesses fall into three groups:
- **Bounded-score arms:** these miss witnesses because Ŝ is too small. Relevance compression, found in Flight 02, dominates on S01 and G-E.
- **Relative-relevance arms:** these expose the second barrier. Some missed witnesses are penalized for lexical overlap with already-selected documents; others are blocked by coverage saturation.
- **Coverage saturation:** this is the residual barrier in every arm. On V02 the second witness of each multi-witness family adds **no marginal lexical coverage**, so no lexical-utility arm retains any of the 144 V02 multi-witness families.

## Findings

1. **Decision-surface stability (Part A).** Frozen GEN's menu is unstable under oversubscription. Here a 28-candidate pool competes for 24 slots, and structural scoring promotes 4 candidates above a witness that ranked well before coherence. Truncating to 24 *before* structural scoring removes that competition; normalization plays no part.
2. **Relative relevance is the dominant lever (Part B).** On S01 it multiplies delivered relevant evidence by 1.9 (35 → 65) and recovers 2 complementary sets. It also lowers packet precision from 0.85 to 0.33. Removing redundancy alone barely matters (35 → 36), because the bounded score blocks first. The two interact strongly: RN reaches 98 relevant (V3-AB: 130) in 413 items (V3-AB: 880), at precision 0.237 against V3-AB's 0.148.
3. **The adaptive policies mostly do not beat simply delivering fewer ranked documents.** Against an ordinary ranked prefix with the same realized count:
   - On S01, every utility arm is matched or beaten by the prefix: V3-ABC-R reaches 65 relevant against the prefix's 76, and 2/4 complementary sets against 3/4.
   - On V02 the prefix ties exactly (792 = 792).
   - **G-E is the exception:** V3-ABC-RN completes 135 against the prefix's 111. It matches V3-AB's 135/144 with 0 regressions while delivering 924 items instead of 1,957, which halves the delivery.
4. **Lexical coverage cannot identify independently necessary witnesses.** On V02 the multi-witness families are lost by every utility arm through coverage saturation, regardless of relevance scaling or redundancy. This supports Flight 02's open question.
5. **Containment holds:**
   - Golden digests: 7,120/0. Historical parity: 7,200/7,200.
   - Flight-02 arms reproduce exactly.
   - Delivery and packing allocations: 0 for every arm. Warm scratch is stable for every arm.
   - `StageTelemetry` is unchanged at 512 B.
   - S01 warm p95 for the R arms: 67–69 µs, against 45–54 µs for the other adaptive arms and 50 µs for V3-AB. Each p95 is the median of 11 sweeps.

## Capability frontier

| Objective | Best arm | Cost |
|---|---|---|
| Delivered-packet precision | V3-ABC: 0.854 | evidence recall 0.39; no complementary sets; worst historical delivery |
| Evidence recall with complementary sets | V3-AB (fixed): 0.839, 3/4 | precision 0.148; 880 items |
| Balanced S01 delivery | V3-ABC-RN: 0.680 recall, 3/4 sets, precision 0.237 | 413 items (47% of V3-AB) |
| G-E historical delivery per item | V3-ABC-RN: 135/144 in 924 items | none relative to V3-AB on G-E |
| V02 historical delivery | V3-AB or V3-B fixed delivery: 936 | full menus |

**No adaptive arm distinguishes independently necessary witnesses from redundant retrieval noise using lexical coverage alone.** Where an arm is precise, the precision comes from delivering fewer items, and an equal-length ranked prefix matches it. The exception is the G-E decision structure, where relative-relevance utility without redundancy beats the prefix.

## Defects and deviations (transparent)

- **Harness identity check.** The first Gate-3 "V3-ABC-WU equals V3-ABC" comparison included explain and prefix fields that only the new path populates, so it reported a false mismatch. Re-checked from the recorded per-query data on the comparable fields (id, complete, delivered count, bytes, margin): identical on all three sets. S01 delivery identity was already true. The results file was not rewritten.
- **Packer for the prefix.** The same-count prefix uses the frozen reference packer (`pack_cost_normalized_density`), which was shown equivalent to the direct packer in EXP-3A. It is not the engine's internal pack call.
- **No outcome-informed mathematical change was made.** All arms are as locked.

## Open questions (not acted on)

1. Witness necessity needs a signal beyond lexical group coverage. Coverage saturates after the first witness, so the necessity of the second cannot be seen.
2. Menu stability under oversubscription could be studied as a property of M01.3 itself: when the pool exceeds the menu, structural reordering decides membership.
3. Relative relevance scales with the menu's best document. Its behaviour on queries where nothing is relevant is a natural next observation; no arm currently abstains.
