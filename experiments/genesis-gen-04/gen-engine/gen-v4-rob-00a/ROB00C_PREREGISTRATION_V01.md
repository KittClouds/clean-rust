# ROB-00C · Pre-registration (V01): feasible depth ordering within K_R

**Status:** written before any ROB-00C arm was run. Exploratory. Population S01 (developmental, already used by ROB-00A, ROB-00B and V4-07R-T2a). No fresh sealed population exists in this repository, so nothing below can be validated in this flight.

**Question.** ROB-00B showed that the structural-depth boundary (K_R = 24) carries most of the joint headroom, but only with oracle ordering (`DO` +4, `DO_ANTI` −93). This flight asks whether any non-gold ordering of the admitted prefix, computed inside the native path, recovers relevant pairs at K_R = 24.

## 1. Fixed identity (unchanged from ROB-00B)

W1-H V3-AB: continuous admission γ = 0.25, K_A = ExactLimit 150, K_R = 24, Original delivery, `FrozenProfile::Gen` base (menu λ = 0.25, pack α = 0.10, β = 0.25). Budgets 24 items, 32,768 bytes, 1,500 tokens. Native scoring function, native admission score, menu and native packer are not changed. Only the ordering of the admitted prefix before K_R truncation is changed, and in the coupled arm, the tier-ineligible admission set.

## 2. Non-gold ordering keys (the candidates)

Each key is computed from native state at the point of truncation (`v3_build_pool`). No key reads grades. Ties: native admission score descending, then external id ascending.

| Key | Definition | Expected direction |
|---|---|---|
| `K_COV` | coverage `cov_weight` (clipped to 1) descending | Prefer documents covering more query groups |
| `K_LEX` | raw lexical score descending | Prefer strong lexical matches regardless of coverage |
| `K_RARE` | min-df ratio ascending (more specific matched groups first) | Prefer documents whose matches are rare across the candidate set |

Each key is one candidate. There is no weighted combination in this flight.

## 3. Controls

| Control | Definition | Must do |
|---|---|---|
| `C_REV` | native admission score ascending (reverse of native order) | Must lose relevant pairs versus N if the metric is sensitive to ordering |
| `C_COV_ANTI` | coverage ascending, then score ascending | Must not gain over `K_COV`; reported as a misordering probe |

## 4. Arms

| Arm | Overlay | Gold used by the overlay |
|---|---|---|
| `N` | none | none |
| `N_EMPTY` | empty overlay | none (plumbing control, must equal N) |
| `D_COV` | `K_COV` | none |
| `D_LEX` | `K_LEX` | none |
| `D_RARE` | `K_RARE` | none |
| `C_REV` | control | none |
| `C_COV_ANTI` | control | none |
| `EO_OPEN_D_COV` | coupled: all touched tier-ineligible documents with cov > 0 admitted (the ROB-00B non-gold `EO_OPEN` set), then `K_COV` | none |
| `DO_REF` | ROB-00B oracle depth ordering, reference only | oracle (ceiling for comparison) |

The non-gold arms are run without the gold map. The flight harness reads grades only to score results after the run, and to build the `DO_REF` reference.

## 5. Measures (descriptive)

Per arm: relevant delivered (strong / contextual), recovered and lost pairs versus N, native pairs displaced from the scored set, structural evaluations, items / bytes / tokens. Interaction with `EO_OPEN` for the coupled arm, using the ROB-00B definition.

## 6. Decision rules (descriptive, pre-registered)

1. A key is a **feasible depth lever on S01** only if it recovers at least one relevant pair over N with zero relevant losses. Otherwise it is reported as **no headroom**.
2. A key counts as **sensitive** only if its wrong-direction control loses relevant pairs versus N.
3. Any key that is best among the three after seeing results is **developmental selection**. It may not be stated as validated. Its status can move beyond "developmental candidate" only after a fresh population with the same controls.
4. Results are reported whichever way they fall, including nulls.

## 7. Integrity and budget

- Golden verify on the isolated build must remain 7,120 checked, 0 mismatches.
- `N` and `N_EMPTY` must match ROB-00B `N` on all 6,000 pairs (menu, delivered, scored, inventory).
- Budget assertions as in ROB-00B.
- No change to K_R, K_A, admission score, scoring function, menu, packer, or identity credit. The engine change is inert when no key is set.

## 8. Not in scope

No new production scoring operator. No capacity-128. No index optimisation. No latency claim. No neural assistance. No protected evaluation access. No canonical promotion. No fresh population is generated in this flight; the lack of one is a stated limit.
