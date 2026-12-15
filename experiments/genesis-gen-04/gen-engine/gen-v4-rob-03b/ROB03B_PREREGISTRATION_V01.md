# ROB-03B Preregistration V01: Geometry of Finite Computational Attention (capacity pass)

Status: frozen before any ROB-03B measurement. Items marked POST-HOC are disclosed where they arise.

## 0. Disclosure carried from ROB-03A

ROB-03A's harness was built with no crate features, so its native traces came from the historical fixed-width path, although its contract called the parent "W1-H". A W1-H (`--features w1_active`) replay on the identical instrument reproduced the registered raw traces byte-for-byte (fresh and shared arms). See `gen-v4-rob-03a/CORRECTION_BUILD_FEATURES_V01.md`. ROB-03B measures the W1-H build (`w1_active`) and states the build for every arm.

## 1. Question

What happens when GENESIS represents more query information without receiving more structural computational attention?

Capacities: input B (raw tokens accepted), representational G (active prepared groups), acquisition K_A = 150, structural K_R = 24, menu 24, item/byte/token delivery budget unchanged (24 items, 32,768 bytes, 1,500 normalized tokens).

Primary controlled intervention: B and G change together from 32 to 128. K_A, K_R, delivery, scoring, token protection and admission are unchanged.

## 2. Arms

| Arm | Build | Configuration |
|---|---|---|
| P32 | parent crate, `--features w1_active` | unchanged W1-H, MAX_GROUPS 32 |
| C128 | candidate crate `gen-engine-scale-w1-c128`, `--features w1_active` | MAX_GROUPS 128, u128 group masks, input limit 128 |
| C64 | candidate, same binary | input limit 64 (configured, not a separate implementation) |
| C128-E | candidate, `--features w1_active,w1_e` | reclaiming policy (resource stage only) |
| D-* | candidate with one defect feature | verification controls only; never authoritative |
| V4-01A | historical reference | cited, not re-run |

The candidate changes only the constant, the input-limit mechanism and the group-mask width. Its source differs from the parent in the enumerated sites of the B0 ledger. Source hashes for both crates are recorded before any run.

## 3. Hypotheses

| ID | Statement | Type |
|---|---|---|
| H1 | W1-H representation supports 128 active groups without changing common-domain native behaviour. | exactness |
| H2 | Every active group is independently addressable across the 64-bit word boundary and up to group 127. | exactness |
| H3 | Compact winner storage scales with 5·N·g (plus fallback and auxiliary state). | empirical |
| H4 | Wide-query workloads amplify retained allocation differently under high-water and reclaiming policies. | empirical |
| H5 | Query width and posting density interact to determine work. | empirical |
| H6 | Wider input acceptance recovers useful evidence for genuinely wide information needs. | empirical |
| H7 | Wider queries increase structural-depth competition even when required evidence is accessible. | empirical |
| H8 | Explicit refusal remains correct at the declared input boundary (B = 128 accepted; 129 refused with `QueryTooLarge`; 0 refused with `EmptyQuery`). | exactness |

H1, H2 and H8 are exactness requirements. Any failure blocks qualification of the affected candidate (directive section 12). H3–H7 are empirical.

## 4. Stages and gates

### B0 · Dependency ledger (done)
`ROB03B_CAPACITY_DEPENDENCY_LEDGER_V01.md`. Gate: every width-sensitive site classified.

### B1.1 · Boundary battery
Raw tokens 0, 1, 31, 32, 33, 63, 64, 65, 127, 128, 129, plus a duplicate-token 128-query, a compound-merge query whose raw count is 129 but whose prepared groups are fewer than 128 (must still be refused), an OOV-heavy 128-token query, and a valid query after refusals. Recorded per case: requested raw tokens, prepared groups, visible groups, OOV groups, refusal or execution, full observation state.
Gate (H8): acceptance exactly for 1–128 raw tokens; refusal for 0 (EmptyQuery) and 129 (QueryTooLarge), including the compound-merge case.

### B1.2 · High-bit group-coordinate oracle
Independent oracle: documents are generated to match an explicit set of actual group positions. Observation is read through `winner_positions_into` (group index exact per document) and compared to the expected set per (document, group). Matched-count alone is not accepted.
Group positions: 0, 31, 32, 63, 64, 65, 126, 127 (128-group query), plus pairwise combinations across the word boundary, plus a 33-group and a 65-group query.
Gate (H2): zero coordinate mismatches; each (document, group) observed equals expected.

### B1.3 · Defect sensitivity
Verification controls, not authoritative:
- D-TRUNC64 (new): group bit computed as `g & 63` in the mask constructors. Expected to alias groups g and g+64.
- D-OFF (existing `w1_defect_off`): decodes the next group's descriptor.
- D-REM (existing `w1_defect_rem`): recovers the group by slot remainder (correct only at stride 32).
Gate: each defect is detected by the B1.2 oracle or by a named downstream observable (score bits, pool features, menu). A defect that the oracle cannot detect is reported as a weak instrument, and the oracle is extended before B1.4 is reported.

### B1.4 · Common-domain parity
Compare P32 and C128 (and C64) on queries accepted by both, and require exact equality of: refusal, group count, touched and coverage bits, scored ext and score bits, eligible inventory (ordered), menu, delivered identities.
Instruments: the ROB-03A replay (984 queries, fresh and shared arms; common accepted domain), and the B1.1 queries of ≤ 32 raw tokens.
Historical golden set (`gen-golden verify`) reported for each candidate build that it runs under; any build for which golden is not applicable is stated.
Intentional availability changes (queries of 33–128 raw tokens accepted by C128 and refused by P32) are reported separately, not as parity failures.

### B1.5 · Acquisition-cap closure (K_A = 8)
Plan: K_A = 8, K_R = 24, |E| > 8. Verify the admitted set I = C = prefix_8(E) (ordered), including a cutoff tie where one exists in the instrument. Run on P32 and C128.

### B2 · Physical capacity and allocation lifecycle
Corpus: the Camp II 10K generator (`w2_census.rs`), regimes rare, mixed and ubiquitous, one fixed seed per regime. Queries: 12 deterministic per cell. Cells: 3 regimes × widths 8, 32, 64, 128 = 144 queries per arm. Widths are the prepared query widths generated by `queries(corp, groups, n, seed)`.
Arms: C128 (`w1_active`), P32 (`w1_active`), and C128-E (`w1_active,w1_e`) for the lifecycle schedules.
Measured per query: posting visits and touched population (counters build), eligible population, scored candidates, delivered items; allocation calls and bytes (counting allocator, timing build); winner-array length and capacity (`w1_storage`); W1 counters (`w1_counters`); paired latency on the uninstrumented build with interleaved repetition and recorded host state.
Schedules (directive section 8.3): 8→32→8; 8→128→8; 32→64→32; 128→16→128; 128→refusal→8; repeated 128.
Multi-workspace: measured single-workspace; four-workspace retention measured where feasible; larger populations modelled and labelled as modelled.
Resource envelope: 10K corpus is small relative to available memory; no cell is expected to be blocked. A cell that cannot run is recorded as blocked.
Gate: none beyond exactness. Cost frontier is the result.

### B3 · Functional capacity
Four information-width classes: W1 compact necessary (reference); W2 wide redundant (same need, unnecessary wording); W3 wide necessary (genuinely additional obligations); W4 wide misleading (additional irrelevant material).
Population (controlled only, this flight): synthetic need roots with explicit obligations and witness bundles, sized so that K_R = 24 is binding (eligible candidates > 24). Per root: 4 needs at widths 33, 48, 64 and 96 raw tokens for W3; matched W1/W2/W4 variants.
Natural-source roots: not run in this flight (see deviations).
Reference judgments: obligation → witness set is fixed by construction before running. Obligation coverage is the proportion of the need's obligations for which some delivered item is a designated witness.
Analysis: root is the independent unit. Descriptive per class; no pass/fail threshold on utility. Pre-specified contrasts: (a) W3 at 128 vs W1 at 32 on obligation coverage; (b) W3 at 128 vs W3 at 32 (where accepted at 32, otherwise recorded as availability only); (c) W2 vs W1 at 128 (repetition effect); (d) W4 vs W1 at 128 (interference).
Availability (accepted vs refused) is reported separately from usefulness (section 9.4).
Evidence-feasibility: b(q) (minimum distinct items needed for full obligation coverage) is computed per need; cases with b(q) > 24 are labelled infeasible under the item budget.

## 5. Analysis rules
- Exactness results are reported before any empirical result, with counts (not rates).
- Common-domain parity is reported per instrument.
- All dispositions follow directive section 12. Any unresolved exactness failure blocks qualification.
- No population-level claim.

## 6. Deviations from the directive's planning targets (declared before running)
- Natural-source functional roots (B3) are not run. Writing 33–128-group natural needs is curator authorship outside this flight; the controlled population carries B3.
- The 100K targeted follow-up is not run unless the 10K matrix completes with margin. It is noted as not done otherwise.
- Latency is measured on a single host with interleaved repetitions. It is descriptive, not a portable benchmark.
- Posting visits require the counters build; latency and allocation are measured on the uninstrumented build (directive section 8.6). These are different builds and are labelled as such.
- The defect controls D-TRUNC64 is new; D-OFF and D-REM are existing parent controls ported unchanged.

## 7. Post-hoc disclosures (to be filled if they arise)
- None at preregistration.

## 8. Instrument hashes
Recorded in `receipts/ROB03B_PREREG_HASHES_V01.txt` at freeze time.
