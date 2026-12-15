# Camp II: revised Search Physics opportunity atlas, interaction matrix, arms, criteria, principles and exit specification (V01)

**Status:** research and experimental design for scientific disposition. No implementation authority, no operator dispatch, no protected evaluation access, no canonical promotion, no deployment. Companion analysis: `CAMP_II_RESEARCH_ANALYSIS_V01.md` (derivations and the evidence labels E, P, I, Q, S). Census record: `CAMP_II_CENSUS_SUMMARY_V01.json`. Projection record: `CAMP_II_PROJECTION_V01.json`.

**Parent:** W1-H. **Alternative:** W1-E. **References:** O1 (fixed-width compact), O-SEL-1 (historical cumulative).

---

## 1. Revised opportunity atlas

Ranked by **engine-level** share of live memory at 100K mixed (the scale where the index dominates) and by whether the mechanism is still open. The rank deliberately differs from S1c, which ranked computational opportunities before the representation work.

| Rank | Candidate | Status | Engine-level share (100K mixed, width 8) | Evidence | Disposition proposed |
|---|---|---|---|---|---|
| 1 | Lossless index representation (position term lists, postings, positions) | open; not one of the three Camp II questions | index 249.7 MB = **96.8%** of index plus W1-H query state (258 MB); listed components: lexical position term lists 36.5%, lexical positions 27.4%, lexical postings 24.2%; **unlisted residual 25% of index** | E (census §2; FOB cross-check 249.84 MB) | carry forward as the primary memory frontier; its own camp |
| 2 | Windowed block-local query state | open; Camp II question 3 | query-scoped state 8.3 MB → 0.26 MB bounded at W = 2,048 (saving 3.1% of total) | P (§4.3); E for inputs | experiment WIN-A |
| 3 | O2 group-local hot state + exact replay | open; Camp II question 2 | winner state 4.0 MB → 1.3 MB + survivor rows (saving 1.1% of total) | P (§3); E | experiment O2-A, as the enabler of rank 2 |
| 4 | Touched-only (W2) storage | open; Camp II question 3 | at most 0.36 MB (10K rare) and 6% (100K mixed) of winner state; projected 3.5 MB only for 100K rare, not measured | P (§4.1); E | park |
| 5 | Exact top-K selection with lazy inventory (O-SEL-1) | **accepted** (parent comparator) | historical cumulative reference | E (O-SEL-1 records) | keep as comparator |
| 6 | Min-df fold | **exact; rejected as optimization** (O-MDF-1: regressed time 37–62%) | — | E | keep the fold only as the O2 hot-state component, with time unmeasured for that use |
| 7 | DFG existential rarity gate | **not adopted** (O-DFG-1) | — | E | keep negative |
| 8 | W1-H active-width storage | **adopted parent** | winner state 16.0 MB (R0) → 4.0 MB (W1-H at width 8), 1.6% of total | E | parent |
| 9 | W1-E reclaiming allocation | retained alternative | about 230 KB extra allocation per width change at 10K | E | alternative |
| 10 | Singleton specialization (S1c rank 3) | open; not run | singleton traversal 25–67% of acquisition, interval includes posting reads and writes | E (S1c); time unmeasured for the fast path | park until traversal costs are split (MEAS-A) |
| 11 | Pruning by bounds (S1c rank 4) | open; no proof | unknown | — | park; requires a per-candidate bound with proof |
| 12 | Late materialization of inventory (S1c rank 7, "O2" in that record) | superseded by lazy inventory (rank 5) | 0.3–1.1% of acquisition | E | close; name collision recorded |

**Changed from the earlier record:** the index, not winner state, is the dominant memory term once W1-H exists. The S1c ranking placed computational work first; under the memory model, the dominant physical limit is representation, and the computational opportunities are unmeasured for time.

---

## 2. Interaction matrix

Rows and columns: O2 (group-local hot state with replay), W2 (touched-only storage), WIN (windowing), W1-H, W1-E, LI (lazy inventory).

| | O2 | W2 | WIN | W1-H | W1-E | LI |
|---|---|---|---|---|---|---|
| **O2** | — | redundant (dense hot array over a window already bounds state) | **complementary**: hot state becomes `13W`; replay for survivors | enabler: replaces persistent winner state (for width ≥ 3) | not needed once WIN bounds state | neutral |
| **W2** | | — | redundant and counterproductive: windowing bounds state without a map and without per-visit indirection | conditionally useful only at f < 1 − 4/(5g) | counterproductive for the same reason | neutral |
| **WIN** | | | — | subsumes the high-water question: state becomes `5gW` | subsumes the reclaim question | **complementary**: removes the `12E` term; bound becomes `58W + 8S` |
| **W1-H** | | | | — | alternative policy; retained for the parent | neutral |
| **W1-E** | | | | | — | neutral |
| **LI** | | | | | | — |

Conditions for the complementary pairs:

- **O2 with WIN** is exact only if per-document arithmetic order is preserved (P3, §3.3 of the analysis) and survivor replay uses the stored `(k, posting)` order.
- **WIN with tier-2 backfill** is exact only with the streamed top-`bound` heap (analysis §4.4). A two-pass design is exact but doubles traversal.
- **WIN with the complete inventory observation** is exact only if the inventory is retained (`12E`) or recomputed on request, and the contract says which.

Counterproductive combinations (do not build): **W2 with WIN** (added map and indirection with no state bound gained); **W2 with O2** at dense densities (`f ≥ 0.69`).

Interaction with observation requirements: the borrowed group strengths (`doc_winners_scores`) become survivor-only under O2 (declared contract change); the touched-coverage diagnostic needs per-window export or retained per-document coverage (4 B per touched document); the complete inventory needs `12E` or on-demand recomputation.

---

## 3. Unified mathematical model (summary)

Per query, with `N` documents, width `g`, touched fraction `f`, eligibles `E`, survivors `S`, window `W`:

- **Retained:** `R = I(N) + Q`, where `I(N) ≈ 2.5 kB × N` (measured, mixed corpus) and `Q` is the query-scoped state of the representation in use:
  - W1-H: `Q = (5g + 43)N`;
  - O2 (+ survivors): `Q = (13 + 43)N + 5gS`;
  - WIN: `Q = 58W + 12E + 8S` (drop `12E` with lazy inventory);
  - W2 (persistent): `Q = 4N + 5gfN + 43fN`.
- **Active:** `A = Q` at the peak of traversal; for WIN, `A = 58W` per block.
- **Reconstruction work:** `C_r = S·g·L·log2 d̄` (O2); `C_b = (N/W)·L_q` boundary checks (WIN, cursors).
- **Temporal exposure:** `T = ∫ live state dt`. Windowing lowers the peak; the integral is comparable because each document is live for its block's duration.

**Share law (P7):** a representation change affects the engine by at most the share of its target state, `s = Q_target / (I + Q_target)`. At 100K mixed, width 8, with the index at 249.7 MB: winner state is 1.6% of the total (4.0 of 258 MB); the W1-H query state including per-document scalars is 3.2% (8.3 MB); the index is 96.8%. O2 removes at most 2.7 MB (1.0% of the total); WIN removes at most 8.0 MB (3.1%).

---

## 4. Experimental arms (design only; not executed)

| Arm | Mechanism | Authoritative? | Controls and defect instruments | Pre-registered observables and thresholds |
|---|---|---|---|---|
| O2-A | group-local hot array, min-df fold, survivor replay | yes, if parity holds | defect: replay in reversed `k` order; defect: min-df not recomputed on replacement; defect: group reset omitted | digest parity 0 against W1-H on SCALE and the width schedule; bit equality of replayed survivor rows; hot and survivor bytes |
| O2-B | additive replay without historical fallback | yes, if parity holds | defect: additive order reversed; historical fallback retained as reference | additive digest parity on the compound lifecycle fixture |
| WIN-A | block-local windows, monotone cursors, streamed top-K | yes, if parity holds | defect: window boundary off by one; defect: cursors not reset per list; block sizes W ∈ {256, 2048, 16384} | digest parity 0; peak query bytes against `58W + 8S (+12E)`; boundary-check count against `(N/W)·L_q` |
| WIN-B | Tiered admission with streamed top-`bound` backfill | yes, if parity holds | reference: naive two-pass; defect: backfill truncation before the total-order sort | Tiered digest parity 0 on the four 10K populations |
| W2-A | touched-only persistent storage | no (parked) | defect: map omitted; defect: touched order used as a key | state bytes against the census densities only |
| MEAS-A | per-stage cost split (posting read, winner update, min-df, structural) | diagnostic only | per-stage counters; no per-posting timers, per the directive's measurement rules | share of acquisition, not total time |

**Timing rule:** none of these arms is a timing claim. Any time comparison uses the W1 classifier and a quiet-machine repeat, and only after parity closes.

---

## 5. Adoption, rejection and parking criteria

**O2 (group-local hot state with replay).**
- *Adopt* only as the enabler of WIN, and only if: digest parity 0 on every arm; survivor replay bit-exact; replay overhead ≤ 5% of `V` (predicted 2%); the borrowed-score contract is declared survivor-only; the additive path passes without historical fallback, or the fallback is kept.
- *Reject* if the target workload is dominated by width 1–2 queries (O2 is larger there: `13N` vs `5gN`), or if replay overhead exceeds 5% of `V`.
- *Park* if WIN is parked and the engine-level saving stays below 2% of live memory.

**Windowing (WIN).**
- *Adopt* if: digest parity 0 on every arm including Tiered; peak query state bounded by `58W + 8S (+12E)` at every tested `N`; boundary-check overhead ≤ 1% of `V` with monotone cursors; the inventory contract is declared (retained or recomputed).
- *Park* if the boundary-check overhead exceeds 5% of `V` with cursors, or if any digest mismatch is unexplained after the defect instruments are in place.
- *Reject* if an arm needs a second full traversal to be exact.

**Touched-only storage (W2).**
- *Park* now. Revisit only if: windowing is rejected; the target regime's measured touched fraction is below `f* = 1 − 4/(5g)` (persistent) or `0.69` (hot); and the saving exceeds 5% of engine live memory. The census shows the saving is below 0.6 MB at 10K and 6% of winner state at 100K mixed, so the last condition cannot be met on current corpora.
- *Reject* for ubiquitous and wide-mixed workloads (`f ≥ 0.87` at width 8).

**Index representation (frontier).**
- Not adjudicated here. Recorded as the dominant memory term with an open representation question. Its criteria belong to its own camp.

---

## 6. Transferable mathematical principles (for the GENESIS Mathematical Atlas)

Each principle has a status: **[P]** proved here with the premise named; **[E]** supported by measurement; **[S]** speculative.

**P1. Lifetime is determined by readers, not by writers [P].** A state value must be retained until its last reader; the reader map (analysis §1.2) defines the lifetime. Writers are not enough: winner score is written in the loop and read after it by pool, menu and evidence.

**P2. Total-order selection commutes with partitioning [P].** For a strict total order and disjoint partitions `B_j` of the candidate set, the global top-k of `D` equals the top-k of the union of the partition-local top-k sets. The key must include a tie-breaking identity; without it the claim fails (ties). Applies to continuous and streamed tier-2 selection.

**P3. Replay equivalence for deterministic recurrences [P].** A recurrence `x ← f(x, a_i)` over a fixed sequence of inputs, where the sequence and the operations are fixed, can be reconstructed from the inputs and their order, bit for bit, including NaN, signed zero and ties, provided the comparison rule is strict and the input order is stored.

**P4. Crossover law for sparse versus dense storage [P].** For dense per-slot cost `c` (bytes per slot), slots per document `g`, and a per-document map cost `m`, sparse storage over touched documents (fraction `f`) is smaller iff `f < 1 − m/(c·g)`. Applies to W2: `f* = 1 − 4/(5g)` for persistent winner state, `1 − 4/13` for the hot state.

**P5. Bounded-window law [P].** Live state over a window of `W` documents is `O(W)` independent of `N`, plus global terms (heap `8S`, retained inventory `12E`). Windowing is smaller than dense state iff `N > (window bound)/(dense per-document cost)`.

**P6. Peak is not exposure [P].** Windowing reduces peak live state, not the integral of live state over the traversal, because each document's state lives for its block's duration. Claims about memory must state which quantity they bound.

**P7. Share law [P].** The engine-level effect of a representation change is at most the share of its target state in total live memory: `Δ/M ≤ Q_target/(I + Q_target)`. Optimizing a component below its share yields at most that share, however large its local saving.

**P8. Overhead is compared with traversal work [P].** Replay and boundary costs must be compared with the posting visits `V`, not with the storage they save. A storage saving that costs more than `V` in extra work is not an optimization of the search machine.

**P9. Layout counts are not allocator counts [E].** Logical byte counts from layouts must be checked against live requested bytes; capacity may exceed length (high-water). The W1 measurements established this.

---

## 7. Corrections register (what this pass changes in the record)

1. Winner state is not dominant at the engine level after W1-H (1.6% of live at 100K width 8). It was dominant in the workspace.
2. Winner score and quality are not cold after accumulation; they have post-loop readers for pool and menu documents.
3. Winner kind is read by tier-1 eligibility over every touched document, not only by structural scoring.
4. The 16-byte winner slot is the historical layout. The parent uses 5 bytes per slot at width 8 (4 B score, 1 B ordinal), allocated by width.
5. The window bound in the synthesis (2,048 documents in 256 KiB) is wrong by its own formula (1,669).
6. The "O2" label in S1c (late materialization) is a different mechanism; this document's O2 is reconstructable state.
7. The "90% reduction in posting traversal" figure in third-party summaries of Broder et al. is not verified against the paper.
8. Touched order is not a sort key anywhere that selects documents; only the diagnostic output is order-dependent (analysis §1.3).

---

## 8. Camp II exit specification

Camp II closes when all of the following hold:

1. **Analysis accepted:** `CAMP_II_RESEARCH_ANALYSIS_V01.md` reviewed by Scientist 1 and concurred by Scientist 2, with the evidence labels intact.
2. **Dispositions recorded:**
   - O2: adopt-as-enabler, reject, or park, with the criteria in §5 evaluated against recorded evidence.
   - WIN: adopt, reject, or park, with the same treatment.
   - W2: parked, with the revisit condition recorded.
   - The index frontier handed to its own camp, with the 96.8% share (index against index plus W1-H query state) recorded.
3. **Interaction law recorded** (§2 and P1–P9), including the counterproductive combinations.
4. **Principles entered** into the Mathematical Atlas (P1–P9), each with its status.
5. **Corrections register** (§7) accepted into the record.
6. **Carried-forward boundaries recorded:**
   - `v3_score_hat` and `v3_selected_into` not separately digested;
   - 32-bit epoch wrap untested;
   - payload, attachment and adaptive-profile gaps inherited;
   - latency unresolved for W1-H, and for every Camp II arm;
   - the W1 execution lock absent from disk (directive governed);
   - the Library permission for registering this pass was denied at the time of writing.
7. **No canonical promotion,** no deployment, no operator dispatch.

**Camp III entry (Search Robustness, still Phase I):** conditional on items 1–7. Camp III begins from W1-H as the frozen experimental parent, with O1 and O-SEL-1 as reference comparators and W1-E as the alternative allocator. No Camp III work is started by this document.

---

## 9. Execution sequence if the experimental arms are authorized

This is a sequence for disposition, not a request for authority:

1. Implement the O2-A and WIN-A arms on separate trees from W1-H, with the defect instruments in place before any authoritative run.
2. Run the digest parity and bit-equality contracts (§4, §6 of the analysis) on SCALE, the width schedule, the boundary schedule and the compound lifecycle fixture.
3. Run the boundary and Tiered contracts (WIN-B).
4. Record state bytes and boundary-check counts against the projections. Record any unexplained mismatch as a negative result.
5. Only after parity closes: a quiet-machine timing repeat under the W1 classifier, if a time claim is to be made.
6. Scientific disposition by Scientists 1 and 2. No promotion.

Nothing in this sequence is authorized by this document.
