# ROB-00C · Feasible depth ordering within K_R (findings, V01)

**Status:** exploratory, single developmental population (S01), AI-only review. No fresh population, no protected evaluation access, no canonical promotion, no deployment. Pre-registration: `ROB00C_PREREGISTRATION_V01.md` (written before any ROB-00C arm was run).

## 0. Decision

No non-gold depth ordering tested here recovers relevant pairs over the native path at K_R = 24 on S01. Three pre-registered keys (coverage, lexical, min-df rarity) each lose more relevant pairs than they recover. The two misordering controls lose 73 to 76 net, so the metric is sensitive to ordering, and the losses are real. The oracle depth ordering (ROB-00B reference) gains +4 with no losses, so the gain depends on gold membership, which no native signal carries here.

Owner direction applied: Priority 1 of the research priorities (coupled candidate selection under fixed K_R), target 1 from ROB-00B.

## 1. Results (S01, 40 queries, 166 relevant: 78 strong, 88 contextual)

Native N: 130 relevant delivered (71 strong, 59 contextual).

| Arm | Signal (gold used?) | Relevant delivered | Strong | Contextual | Recovered | Lost | Net vs N | Native scored displaced (relevant) |
|---|---|---|---|---|---|---|---|---|
| N | native admission score | 130 | 71 | 59 | 0 | 0 | 0 | 0 |
| N_EMPTY | plumbing control | 130 | 71 | 59 | 0 | 0 | 0 | 0 |
| EO_OPEN | E: all touched tier-ineligible (no gold) | 132 | 71 | 61 | 2 | 0 | +2 | 34 (0) |
| **D_COV** | coverage desc (no gold) | 128 | 71 | 57 | 1 | 3 | −2 | 67 (2) |
| **D_LEX** | lexical desc (no gold) | 128 | 71 | 57 | 0 | 2 | −2 | 7 (2) |
| **D_RARE** | min-df ratio asc (no gold) | 124 | 66 | 58 | 2 | 8 | −6 | 97 (8) |
| C_REV (control) | native score asc | 57 | 29 | 28 | 3 | 76 | −73 | 268 (76) |
| C_COV_ANTI (control) | coverage asc | 60 | 29 | 31 | 4 | 74 | −70 | 255 (74) |
| EO_OPEN_D_COV | E open + D_COV (no gold) | 129 | 71 | 58 | 2 | 3 | −1 | 67 (2) |
| DO_REF (reference) | ROB-00B oracle depth | 134 | 71 | 63 | 4 | 0 | +4 | 5 (0) |

Budgets on every arm: max 24 items, max 11,629 bytes (of 32,768), max 1,500 tokens (of 1,500). Structural evaluations: 880 for depth arms (K_R cap), 950 for E-open arms.

**Interaction (coupled):** I(EO_OPEN, D_COV) = V(EO_OPEN_D_COV) − V(EO_OPEN) − V(D_COV) + V(N) = 129 − 132 − 128 + 130 = **−1**. ROB-00B's oracle interaction was +14. The non-gold pair is not complementary on S01.

## 2. Which pairs moved

- D_RARE recovers Q04|P26 (g1) and Q33|P101 (g1). Both are in the oracle DO_REF recovered set, which has 4 pairs (Q04 P26, Q18 +1, Q33 +2). So the rarity key points at 2 of the 4 oracle-recoverable pairs, and it also loses 8, including 6 in Q05 alone.
- D_COV recovers 1 of the oracle set (Q04|P26). D_LEX recovers none.
- Losses are concentrated: D_RARE loses 6 of its 8 in Q05 alone (Q05 net −6). The mechanism for Q05 was not traced; this is a reported count, not an explained cause.

## 3. Controls and sensitivity

- Misordering controls lose 70 to 76 net, with native displacement of 255 to 268 scored pairs. The harness responds strongly to ordering.
- The non-gold keys lose only 2 to 8 relevant pairs, far fewer than the controls. This is a descriptive contrast. It does not by itself show why native score is hard to beat here.

## 4. Integrity

- Golden verify on the isolated build: 7,120 checked, 0 mismatches (`gen-golden verify`).
- N and N_EMPTY match ROB-00B native rows on all 40 queries for menu, delivered, scored and inventory (0 mismatches).
- DO_REF reproduces ROB-00B DO exactly (0 mismatched queries), so the new harness is consistent with the earlier flight.
- The engine change is inert when `depth_key == 0` and when no overlay is set. The non-gold arms never read grades (the overlay carries only the key and the non-gold EO_OPEN set). Gold was joined only after the run, in `analysis/rob00c_arms.py`.

## 5. Hypothesis status

| ID | Hypothesis | Status | Basis |
|---|---|---|---|
| B-D1 | Depth limits relevant pairs | **Supported** (oracle ceiling, unchanged) | DO_REF +4 with 0 losses |
| B-D2 (new) | A non-gold ordering inside K_R reproduces part of the oracle depth gain | **Rejected** on S01 for the three pre-registered keys | D_COV −2, D_LEX −2, D_RARE −6, all net negative |
| B-J2 (new) | Non-gold E relaxation and depth ordering are complementary | **Rejected** on S01 | I = −1 (oracle interaction was +14) |
| B-M1 | Measurement is sensitive to ordering | **Supported** | Controls −70 to −73 net |

## 6. Limits

- One developmental population (S01), already used by ROB-00A, ROB-00B and V4-07R-T2a. The result is a negative descriptive finding on this population only.
- Three keys were tested, all pre-registered. No further key was tried, so the negative is not a search result. Still, a broader search on S01 would be developmental selection and is not claimed here.
- No fresh sealed population exists in this repository. The available P2 and P2b completion families are 4-passage worlds, too small for K_R = 24 to bind, so they cannot test depth ordering.
- Keys are single signals. No weighted combination, learned score or neural signal was tested (out of scope).
- AI-only review. Gold is construction-time and evaluator-only.

## 7. Recommendation for the next step

1. **Do not promote any depth key from this flight.** Within K_R, the native admission score is the best of the non-gold orderings tested here.
2. Priority 1 would need a signal that is not a re-weighting of coverage, lexical match, or rarity. Such a signal would have to be learned or otherwise produced outside the current native state. That is a new operator, so it needs separate owner approval.
3. Priority 2 (scoped identifier accessibility) remains the open route, but it needs a fresh family generated and sealed before any claim. This flight did not generate one.

## 8. Files

- Pre-registration: `ROB00C_PREREGISTRATION_V01.md`
- Engine patch (vs W1 source, includes both flight bins): `ROB00C_ENGINE_PATCH_V01.diff`
- Harness: `gen-engine-rob-00b/src/bin/rob00c_flight.rs`
- Raw: `raw/rob00c/flight_rows_v01.json`, `raw/rob00c/arm_results.json`
- Analysis: `analysis/rob00c_arms.py`
- Evaluator-only gold: `raw/rob00b/oracle_gold_EVALUATOR_ONLY.json` (not registered)
