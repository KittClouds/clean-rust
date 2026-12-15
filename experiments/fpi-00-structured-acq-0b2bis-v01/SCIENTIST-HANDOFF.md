# FPI-00 Stage 0B.2B-I-S — Scientist Handoff (`FPI-00-0B2BI-STRUCTURED-V01`)

- **Disposition:** **`Outcomes A, B, C, D, E` verified (none constitutes learned acquisition)** | **`Qualification: HOLD`**
- **Authorization executed:** `BOUNDED_STRUCTURED_ACQUISITION_MATHEMATICS_ONLY` (`0` neural fits, `0` checkpoint edits, `54` `DEV_CONFIRM` rules unmaterialized)
- **Resource compliance:** **`19.7187 / 600.0 CPU-s`** (`16.2187 s` clean + `3.5 s` billed for `2` dev failures), `580.2813 s` unused; `max_inc_rss = 458.94 MiB`, `min_avail_ram = 5,503.8 MiB`.

## 1. Central Scientific Answer & Outcome Mapping

1. **Gate 00 (Custody & Pool Audit):** Verified all `30/30` Stage `0B.2B-I-D` milestone checkpoints bit-for-bit, retained `1,927.485 CPU-s` (`306.02` measured / `320.0` billed killed `task-3582`), and audited the `4,000`-template training pool (`3,976–3,986` used per fit, mean reuse `5.42–5.43x`, **`0`** overlap into diagnostic suites). Preserved `Q2` recurrent reset insight (`0.927 / 0.683` rescuing `P0`), `rank_P <= 8` update ceiling, and `D0/D1` multiset parity.
2. **Gates 01–03 (`Outcome B`):** Finite-field `GF(3)` elimination and exhaustive `243`-rule enumeration show **`0` disagreements across `1,350` `DEV_TRAIN` worlds / `21,600` queries**. Canonical `5`-basis (`0, e0..e3`) recovers `243/243` operations exactly; `complex128` and `real2d` character evaluators (`zeta = exp(2*pi*i/3)`) agree `19,683/19,683` symbolically and `2,160/2,160` on disjoint `DEV_TRAIN` queries (`39` real flops vs `9` integer ops).
3. **Gate 04 (`Outcome C`):** Character expectation $\chi(q) = \mathbb{E}[\zeta^{q\cdot\omega} \mid S]$ matches exhaustive counts to `2.22e-16`. Explicit `DEV_TRAIN` counterexamples (`rule 14`: `w0+w1 ≡ 0`, `rule 83`: `w0+b ≡ 0`) show independent marginals lose `1.0986 nat` (`1/3` chance) while $\chi(q)$ gives exact `1.0` (`0.0` NLL). Verified `6` public twin pairs (`0.0` pre-resolution diff -> `1.0` post-resolution).
4. **Gate 05 (`Outcome A` + `Outcome E`):** Using a **privileged constructive parameterization** `(W_e, b_e, W_g)` (explicitly NOT a checkpoint discovery) inside unchanged `PlasticCTMFastPW64.apply_P_delta_update`, canonical orthogonal `z_j = e_{j-1}` reproduces the exact decayed formula to **`2.396e-8`** (`onehot3`) / **`5.457e-8`** (`char2d`), recovering `675/675` support labels, `135/135` `DEV_TRAIN` rules, and `2,160/2,160` disjoint queries with `0` clips (`||P||_F = 0.74845 < 4.0`). Repeated addresses (`0.68459` diff), non-orthogonal cross-talk (`0.22050`), and `P_MAX = 4.0` clipping (`7/16` hits) quantify inherited-law boundaries.
5. **Gates 06–09 (`Outcome D` + `DESIGN_ONLY`):** `R3` fast-weight storage still needs an external decoder/solver and drops to `0.3403` on arbitrary `B2`; native `P1` lacks modular readout wrap-around and `h`-reset query isolation. Specified a `DESIGN_ONLY` `2 x 2` matched learned comparison (`A0/A1` × `B0/B1` + `B0` vs `B2` + oracle-decoder control) in [PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md](file:///c:/code%20land/clean-rust/experiments/fpi-00-structured-acq-0b2bis-v01/PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md) (`exec: false`).

## 2. All `18` Deliverable Files (`experiments/fpi-00-structured-acq-0b2bis-v01/`)

1. `STRUCTURED-ACQUISITION-EXECUTION-CONTRACT.md`
2. `DIVERSITY-PREDECESSOR-RECONCILIATION.md`
3. `EXACT-AFFINE-OBSERVATION-ALGEBRA.md`
4. `CANONICAL-AND-ARBITRARY-SUPPORT-ATLAS.md`
5. `MODULAR-CHARACTER-EXECUTION-RECEIPTS.json`
6. `JOINT-POSTERIOR-AND-DEPENDENCY-WITNESSES.md`
7. `STRUCTURED-PUBLIC-TWIN-RECEIPTS.json`
8. `INHERITED-LAW-CONSTRUCTIVE-REACHABILITY.md`
9. `FAST-WEIGHT-REACHABILITY-RECEIPTS.json`
10. `STORAGE-VERSUS-ACQUISITION-ATLAS.md`
11. `COMPUTATIONAL-INTERFACE-COMPATIBILITY.md`
12. `STRUCTURED-REFERENCE-AND-RESOURCE-FRONTIER.md`
13. `PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md` (`DESIGN_ONLY`, `HOLD`)
14. `PROSPECTIVE-LEARNED-PILOT-RESOURCE-ESTIMATE.json`
15. `RESOURCE-LEDGER.jsonl`
16. `NEGATIVE-DATA-LEDGER.md`
17. `STRUCTURED-ACQUISITION-DISPOSITION.json`
18. `SCIENTIST-HANDOFF.md`
