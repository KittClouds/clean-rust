# CHIASMA BCI-02 · Terminal Reconciliation Addendum V07

**Campaign:** `abyss-chiasma-bci-02-receipt-calculus-v01`  
**Qualification:** `HOLD` (Terminal scientific review boundary; no production promotion or BCI-03 advancement)  
**Canonical Crosswalk Source:** [`abyss-chiasma-bci02-canonical-hypothesis-crosswalk-v01`](r02://notebook/abyss-chiasma-bci02-canonical-hypothesis-crosswalk-v01) @ `r-orraenix-6fcf48ab71a45619b5f2a1ad0775f89a85793bce84582bb26fc6e89afec6e427` (SHA-256 `18eb90a13b65b2a80316c85b82889d62d0a70cd1fb1447b5da03c0c097bc167c`, verified exact readback)

## 1. Preserved History & Pre-Repair Recoverability Audit

- **Preserved Unchanged:** V05 crosswalk ([PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-G-HYPOTHESIS-DISPOSITIONS-V05.json)), V06 retraction ([PHASE-G-CROSSWALK-RECONCILIATION-V06.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-G-CROSSWALK-RECONCILIATION-V06.json), [PHASE-G-RECONCILIATION-ADDENDUM-V06.md](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/reports/PHASE-G-RECONCILIATION-ADDENDUM-V06.md)), and all frozen `foundation-v04/` baselines remain untouched.
- **V05 Pre-Repair Results:** Independently recoverable in [PHASE-F-RESULT-V05.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-F-RESULT-V05.json) (byte-identical SHA-256 `cbfb9dc1f95062bdb03737cb1583873d7657b2d06cb8e5753d17ae787f409a01`, though `phase-f-continuity-20261215T093630Z` rewrote the file timestamp) and ORRÆNIX R02 `research-run-abyss-chiasma-bci02-phases-bg-v05-a001` (`r-orraenix-4184e611dc699bd391b19b70949a0576ecc6c2a1d5675b2d5bc4cb8782332c43`).
- **V06 Failed-Selector (`7,085`) Evidence Disclosure & Recovery:** The initial failed run (`runs/phase-f-h10-audit`, journal SHA-256 `c9753b7a...`) had its `PHASE-F-H10-AUDIT-V06.json` output overwritten in place when `phase-f-h10-audit-20261215T093631Z` re-ran after the `min B` repair. Rather than silently hiding this overwrite, the exact pre-repair JSON from `transcript.jsonl` (`step_index=738`, `enclosure_mismatches: 7085`, `strict_non_preferred_switches: 3648`) is archived untouched-side at [PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json](file:///C:/code%20land/clean-rust/experiments/abyss-chiasma-bci-02-receipt-calculus-v01/native/results/PHASE-F-H10-AUDIT-V06-PRE-REPAIR-RECOVERED-V07.json).

## 2. Canonical `RC-H01..RC-H10` Disposition Matrix

| ID | Phase | Disposition | Key Evidence & Scope / Limitations |
| --- | --- | --- | --- |
| `RC-H01` | B | `SUPPORTED_BOUNDED_WITH_SCOPE_NOTE` | `64` models, `16,384` contexts, `4,096` toggles, `0` oracle/cert mismatches, `8` named/`6` clean rejections; initial `THREAD_CAP_EXCEEDED` failure preserved. Note: Phase B re-scans 16 ancestors without historical replay (stateful blocker tracking resides in Phase C); `invalid_empty_count=0` on `finite.jsonl` (`masks[0]==0`), tested via named/empty-set controls. |
| `RC-H02` | B/C/F | `SUPPORTED_WITH_TELEMETRY_GRANULARITY_NOTE` | Phase C `4,096` steps (`1,133` resurrections, `595` unchanged-output invalidated proofs -> immediate `build_packet()` replacement `DerivedFinitePacket`, `0` mismatches, `4` negative controls) + Phase F alternative baselines. Note: V05 JSON did not break out a separate unchanged-output packet-rebuild counter. |
| `RC-H03` | C (opt) | `SUPPORTED_SCOPED_2D_BOX` | `48` models, `1,536` polygons, `690` restorations, `142` deletions, `0` mismatches after fixing `Rat::cmp` (`199` prior failed mismatches preserved). Fixed `[-2, 2]^2` box only. |
| `RC-H04` | D | `SUPPORTED` | `4,096` compositions, `1,048,576` context checks, `4,095` associativity checks, `4` named (`cancelled-world-movement`), `3` typed `AlgebraError` rejections, `0` mismatches. Distinct from `BCI-01 H04`. |
| `RC-H05` | D | `SUPPORTED` | `45,281` minimal antichain terms vs `65,536` raw (`4,090` reductions), `2,845` omitted-term rejections, `UnsupportedAncestralIdentityAfterRebase` refusal, `0 / 1,048,576` context mismatches. Distinct from `BCI-01 H05` (`380/760` derived). |
| `RC-H06` | E | `SUPPORTED` | `12,288` multi-limb $2^{-149}/2^{-298}$ records, `8,192` histories, exact realized-bit/signed-zero/zero-drift/simultaneous controls, `0` mismatches (prior `rounding-jump` test typo preserved). Distinct from `BCI-01 H06`. |
| `RC-H07` | E | `SUPPORTED` | Direct once-rounded RN32 (`11,903` finite intervals, `385` overflow refusals, `wide-enclosure`, `double-rounding`, `subnormal-midpoint`, `overflow-midpoint`), `0` mismatches. |
| `RC-H08` | F | `SUPPORTED_WITH_CONTROL_FORM_NOTE` | `8,192` transactions, `3,398` image changes, `8,192` idempotent duplicates, `6` named cursor/semantic controls, `0` mismatches. |
| `RC-H09` | F | `SUPPORTED_TWO_TIER_SEPARATED` | **Static fixtures (`5/5` V05):** `before-stage`, `after-stage`, `after-pub`, `corrupt`, `semantic`. **Genuine Win32 `TerminateJobObject` crash kills (`3/3` V06):** live sync writers killed mid-flight (`INTERRUPTION_AT_BOUNDARY`) + fresh recovery (`old`, `old`, `new`). |
| `RC-H10` | F | `SUPPORTED_AFTER_MIN_B_REPAIR__PRE_REPAIR_FAILURES_PRESERVED` | Pre-repair `7,085` bound-suboptimality mismatches preserved; post-repair `8,192` steps (`7,936` pool continuations = `720` slot-0 + `7,216` non-slot-0 switches; `6,976/6,976` multi-candidate `min B` optimal; `960` single-candidate continuations; `256` `NeedsAcquisition` fallbacks; `0` mismatches). |

## 3. `RC-H10` Objective Semantics & Oracle Isolation

- **Minimum `B` vs. Interval Width vs. Global Acquisition:** `autonomous_select_baseline` minimizes exact $2^{-298}$ transport radius `bound` across applicable finite slots (`min B`, tie-breaking toward `preferred_idx`). This differs from minimizing binary32 quantized interval width `f32(hi) - f32(lo)` (since ULP rounding granularity depends on each baseline's anchor magnitude `old_dot`), and differs from globally optimal multi-step acquisition scheduling (selection is greedy per transaction over the 4-slot FIFO checkpoint ring).
- **Oracle Isolation:** Inside `#![forbid(unsafe_code)]`, `autonomous_select_baseline` takes only `(baselines, preferred_idx, cur_q, cur_x)`; `exp_deliv` from `integrated-expected.jsonl` is consumed exclusively after `sel` returns for independent post-hoc enclosure/acquisition checking (`zero_oracle_leakage: true`).

## 4. Inherited Unavailable Evidence & Resources

- **Unavailable / Deferred (unchanged):** `Pass I` executable replay deferred; `Living Eye V02` unavailable; `BCI-01 H05` historical executable responses unavailable (`380/760` derived preserved); `BCI-01 H06` historical autonomous selector unavailable.
- **Resources & Journals:** `1,862.49975` CPU-s used (`1,737.50025` remaining of `3,600.0`), `315.582903` wall-s used (`6,884.417097` remaining of `7,200.0`), `27/27` hash-chained journals valid, `G:` untouched.
