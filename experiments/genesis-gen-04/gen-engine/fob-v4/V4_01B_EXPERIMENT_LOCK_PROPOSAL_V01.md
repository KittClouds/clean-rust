# V4-01B experiment lock proposal (V01)

**Status:** PROPOSAL ONLY. Pending separate authorization. Not executed. No bound is implemented. Derivation: `V4_01B_BOUND_DERIVATION_V01.json`. Physics spec: `GENESIS_ENGINE_PHYSICS_SPEC_V01.md`.

## 1. Question

Does exact competitive structural evaluation, with an envelope proven from source (D3, E30), return the same exact scalar top-k as exhaustive evaluation while evaluating fewer structural candidates?

Keep separate: corpus-derived normalization bounds (E27), candidate-specific structural bounds (E31), competitive scheduling (E33) and block-level posting skipping. Do not bundle normalization changes into this experiment.

## 2. Arms (frozen inventory, scoring formula and tie behaviour)

| Arm | Definition | Role |
|---|---|---|
| A0 | Fixed V3-A, structural depth 10 | Historical reference |
| A1 | Fixed V3-AB, structural depth 24 | Historical reference |
| A2 | Exhaustive structural evaluation of the frozen eligible inventory | Exact reference for A3 and A4 |
| A3 | Exact competitive top-10 | Proposed |
| A4 | Exact competitive top-24 | Proposed |

A2 supplies the exact top-10 and top-24 references from the same exhaustively evaluated inventory. Acquisition eligibility, inventory identity, scoring formula and tie behaviour are frozen across all arms. The Tier-2 acquisition target is held fixed wherever a menu control would otherwise change it.

## 3. Equivalence measured separately

1. **Scalar ranking:** ordered exact top-k of final structural scores, identical to A2 (including ties by document identifier).
2. **Menu behaviour:** identical menus under the same menu depth.
3. **Evidence delivery:** only with explicitly matched menu, item, byte and token budgets (24 / 32,768 / 1,500 unless the budget arm states otherwise). Reported as a separate result.

## 4. Matched budgets and inventory

- Inventory: frozen eligible set per query (V3 `v3_inventory`), identical across arms.
- Budgets: as above; no budget varies within a comparison.
- Structural evaluation counts are reported as work, separately from wall time.

## 5. Populations

- S01 (exposed diagnostic), exposed R23 (60 questions), GEN-V02 (1,200 items, registered), G-E (144 items), and the V4-BENCH-DEV instruments (SCALE-DEV and LONGPROSE-DEV). None is a qualification population.
- No G0-T2 access. No unopened evaluation access.

## 6. Negative controls

- Adversarial envelope test: for each evaluated candidate, verify `S ≤ U_i'`; any violation is a hard failure (zero tolerated).
- Tie controls: equal-score candidates at the k-th boundary, with the document-identifier rule.
- Empty and single-candidate inventories, and zero-score candidates (E32 unsupported states).
- Zero-visible-query handling (unchanged behaviour required).
- Beta attachment instrument: identical records must not gain selection through envelope ordering.
- Entropy arms: excluded (no envelope declared); they must be run in A0/A1 only if the authorization names them.

## 7. Acceptance measurements (future, not yet executed)

- Source-supported envelope validity: zero observed violations on the battery.
- Exact ordered scalar top-k parity with A2 (zero differences).
- Exact tie handling.
- Number of structural evaluations saved against A2 (per query and total).
- Bound-computation overhead (wall time and allocations), reported separately from scoring.
- End-to-end latency with warm p50, p95, p99 (single host, descriptive).
- Worst-case behaviour: exhaustive evaluation count when the envelope is loose.
- Delivery results (§3.3), reported separately.

## 8. Known risks recorded before authorization

- The global envelope is loose on the recorded populations (observed maximum final-to-key ratio 1.7, against the bound 2). Pruning may save few evaluations (D4). This is a finding to measure, not a reason to change the envelope.
- The f32 accumulation chain is not proven (E32 constants open); a bound violation from rounding is possible in principle and would be a hard failure under §6.
- Competitive termination guarantees exact scalar top-k over the eligible inventory, not exact corpus-wide top-k and not complete witness delivery.

## 9. Authorization

Requested: one separate OWNER:GO for the five-arm comparison on the exposed battery listed in §5, with the controls in §6. Not requested: any change to canonical source, any index field (M_e), any threshold, any fresh population.
