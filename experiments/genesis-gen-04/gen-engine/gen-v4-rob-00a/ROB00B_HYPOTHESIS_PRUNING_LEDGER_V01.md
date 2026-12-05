# ROB-00B · Hypothesis pruning ledger (V01)

Continues `D6_HYPOTHESIS_PRUNING_LEDGER_V01.md` (ROB-00A). Statuses are descriptive, as in D6: **supported**, **rejected**, **parked** (untestable or unresolved on the available surface). No threshold is applied. All evidence is from S01, one developmental population, single run, AI-only review.

## A. ROB-00A carry-over (status changes only where ROB-00B bears on them)

| Hypothesis | ROB-00A status | ROB-00B status | Basis in ROB-00B |
|---|---|---|---|
| H1 collapse | Supported (descriptive), calibrated cells | Unchanged | Not re-tested. |
| H2 positional separation | Parked | Unchanged | Positional export not used in ROB-00B. |
| H3 source-backed separation | Rejected as realised | Unchanged | Not re-tested. |
| H4 underdetermination | Parked | Unchanged | No sufficiency oracle is used in ROB-00B. |
| H5 fragmentation | Supported (descriptive); no harm shown | Supported (descriptive), with a new bearing | Untouched relevant pairs are split from their query by surface form. Compact-span matching separates them (§B, B-A2). Harm to retrieval is still not shown. |

## B. ROB-00B hypotheses

| ID | Hypothesis | Status | Decisive evidence | Why this status | Not decided here |
|---|---|---|---|---|---|
| **B-A1** | Accessibility is the largest recoverable residual on S01 | **Supported** | 15 of 36 native failures are untouched (3 strong, 12 contextual). Under the oracle E + D + P arm, these are the only failures left. | Every other boundary is recovered by the oracle arms with 0 losses. | Whether an acquisition operator can reach these pairs without oracle information. |
| **B-A2** | Notation-compact acquisition: a compact match between a query span and a passage separates relevant from non-relevant untouched pairs | **Parked** (post hoc, same population) | Compact span match: 7 of 15 relevant untouched pairs (2 of 3 strong), 1 of 3,169 grade-0 untouched pairs. | Strong contrast, but found on the population used to see it (T2a and ROB-00B). Not validated. | Any acquisition rule. Requires a pre-registered test on fresh material with the T2b stop rule (V4-07R-T2a §8). |
| **B-A3** | Scoring replay can recover untouched pairs | **Parked (not executable in scope)** | The native path visits touched documents only. No winner state exists for untouched documents. | Infeasible without a new operator. | Any replay design. |
| **B-E1** | Tier-eligibility gates exclude relevant pairs | **Supported** (oracle ceiling); feasible relaxation weak | 16 relevant touched-ineligible pairs. Oracle admission recovers 7 alone and 21 jointly. Open admission (no gold) recovers 2 and displaces 34 native candidates, none relevant. | The gates do exclude relevant pairs, but relaxing them alone is weak because of the K_R cap. | Which gate to relax, and under what ordering. Needs B-D1. |
| **B-D1** | Structural depth K_R = 24 excludes relevant pairs | **Supported** (oracle ceiling); feasible ordering untested | 5 relevant pairs at ranks 25 to 35. Oracle depth ordering recovers 4 alone (5 with the packing order). Wrong-direction control loses 93. | Depth limits relevant pairs, and ordering carries most of the lever. No feasible ordering signal was tested. | Whether any non-gold ordering inside K_R reproduces the oracle. Recommended as ROB-00C target 1. |
| **B-P1** | Menu and packing lose relevant pairs | **Rejected** as a native loss; **supported** as a joint effect | Native relevant loss at menu or packing: 0. After depth is opened, the density packer excludes one gold pair (Q10/P46). Gold-first packing recovers it (+1 strong). | No native loss exists. The effect appears only once depth is opened, and it is one pair. | Whether a packing rule beyond the oracle would matter. |
| **B-C1** | Acquisition capacity K_A binds and excludes relevant pairs | **Rejected** (null on S01) | Max eligible per query 61, below K_A = 150. K_A binds on 0 queries. | No headroom by construction. | Other populations where K_A binds. |
| **B-J1** | Eligibility and depth interact (complementary, not additive) | **Supported** (descriptive) | I = +9 (oracle E with D and P) and +14 (open E with D and P). E alone is capped by K_R. | The interaction is positive and holds on both E variants. | Whether the interaction survives a non-gold ordering. |
| **B-M1** | Measurement is sensitive to ordering (validity control) | **Supported** | Wrong-direction depth ordering (DO_ANTI) loses 93 relevant pairs. Wrong-direction eligibility (EO_ANTI) recovers 0. Identity with ROB-00A: 0 of 6,000 mismatches. | The harness responds to misordering and reproduces the native baseline. | Not a substantive hypothesis. Recorded as a control. |
| **B-Q29** | The Q29 accessibility witnesses from V4-07R-T2a are scoreable by the native path | **Rejected** (as observed) | The six named witnesses are untouched natively (A boundary). Observation does not give scoring. Three further Q29 failures are touched-ineligible and are recovered only with eligibility plus depth. | T2a's accessibility is an observation result. The native path has no route for these six. | Whether a new touch operator would reach them. This is B-A3. |

## C. Notes

- Statuses are descriptive. No status is a retrieval-improvement claim. The feasible headroom in this flight is 2 relevant pairs (`EO_OPEN`), and no feasible ordering was tested.
- B-A2 is the only hypothesis that would change the design of a next flight. It needs a fresh, sealed population before any status can move from parked.
- The oracle arms give ceilings for E and D. They do not show that a method exists.
- No canonical promotion. No protected evaluation access.
