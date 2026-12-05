# FPI-00 Stage 0B.2B-III-T0 — Scientist Handoff (`FPI-00-0B2BIII-TRANSPLANT-V01`)

- **Dispositions:** **`Decision A`** (Positive Same-Checkpoint `H0` Functional Transplantation across **both seeds**, **both pair classes**, and strict unseen `Pair_G_Incompat_Novel`) + **`Decision D`** (`R-Soft` `60 B` exact `H0` serialized readback with `0 B` NN weights; `R-Hard` `5 B` CLL blowup preserved) | **`Qualification: HOLD`**
- **Authorization Executed:** `BOUNDED_SAME_CHECKPOINT_H0_FUNCTIONAL_TRANSPLANT_ONLY` (`0` fits, `2` frozen `K_M11` checkpoints unchanged, `216` pairs = `432` independent instances, `0` cross-seed/cross-frame raw exchange, `54` `DEV_CONFIRM` rules sealed)
- **Resource Compliance (`PASS`, `0.25 s` Periodic + Boundary Watchdog):** **`10.25 / 300.0 CPU-s`** (`289.75 s` unused), `max_inc_rss = 16.3047 MiB`, **`min_avail_ram = 8,302.60 MiB >= 2,048 MiB`** across `16` samples.

## 1. Central Scientific Answer Across `Gates 00–10`

1. **Gate 00 Predecessor Setup Audit & Custody:** Verified principal `K_M11` checkpoints + code SHAs cleanly. Reconciled `0B.2B-II-S` failed setup count without rerunning predecessor: exact transcript holds **`6` failed `run_0b2biis_gate00_02.py` invocations (`32 s` wall)** + `1` inline print `SyntaxError` vs `3` recorded (`SEPARATION-PREDECESSOR-RECONCILIATION.md`); clean measured `17.2188 s` kept strictly separate from estimated `2.0 s`.
2. **Gates 01–06 Compatible Hosts, Pair Lock, Independent Acquisition & Clean Reset:** Pre-locked `Pair_K_Compat (54)`, `Pair_K_Incompat (54, 598 dis-q)`, `Pair_G_Compat (54, 27 Novel)`, `Pair_G_Incompat (54, 28 Novel / 300 dis-q)`. Independent acquisitions ran cleanly; clean recipient reset (`h=0, M=0/-1, P=0`, queues/caches cleared) preserved donor SHA-256 identically, achieving **`0.0` source-vs-transplanted parity**, **`0.0` recipient restoration diff**, **`0.0` `T5 M-only vs T1` diff**, and **`0.0` isolated sentinel `ctx=1` storage diff** (explicitly labeled storage-only).
3. **Gate 07 Bidirectional Directional Donor-Function Witness (`Pair Class B`, `Q_disagree`):**
   - **`Pair_K_Incompat (598 dis-q)`:** `T3` Donor acc **`0.6405 / 0.5518`** (`T0` `0.1722 / 0.2341`, `T4_Sham` `0.3227 / 0.3043`), Recip acc drops to **`0.1722 / 0.2341`**, margin **`+0.3123 / +0.2237`**, `T3 - Sham` cluster CI **`+0.3259 [+0.234, +0.418]`** & **`+0.2537 [+0.158, +0.353]`** (`dir_disp = 80.3% / 67.6%`).
   - **`Pair_G_Incompat_Novel (300 strict unseen dis-q)`:** `T3` Donor acc **`0.5133 / 0.6133`** (`T0` `0.2167 / 0.1933`, `T4_Sham` `0.3133 / 0.3300`), margin **`+0.1616 / +0.2909`**, `T3 - Sham` cluster CI **`+0.1895 [+0.037, +0.355]`** & **`+0.2984 [+0.152, +0.448]`** (`CLL gain = +0.184 / +0.382` nats). Conditional donor-exact subset (`6/28`, `13/28`, `24/54`, `17/54`): **`1.0000` (`100%`) donor acc, `0.0%` recip**. Optional `T3 + Retain_Recip_hM` still flips execution to Donor (`0.6271 / 0.5585` `PK`; `0.4867 / 0.6300` `PG_Nov`).
4. **Pair Class A (`Compat`, `T2`) & Compact Payloads (`Gates 09–10`):** Same-op donor `P` differs geometrically from recipient `P` (`0.0%` bitwise match, cosine `0.834–0.854`), yet preserves recipient function cleanly (`+22.3 pp to +31.9 pp` over Empty). `R-Soft` (`60 B` + `36 B` frame) serializes/deserializes to **`0.0` parity**; exact streaming `GF(3)` solves raw inputs in `0.0156 s` (`1.0000` acc).

## 2. All `17` Deliverables (`experiments/fpi-00-transplantation-0b2biii-v01/`)

1. `TRANSPLANTATION-EXECUTION-CONTRACT.md`
2. `SEPARATION-PREDECESSOR-RECONCILIATION.md`
3. `DONOR-RECIPIENT-POPULATION-LOCK.json`
4. `COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json`
5. `INDEPENDENT-ACQUISITION-ATLAS.md`
6. `PAYLOAD-INTEGRITY-AND-RESET-RECEIPTS.json`
7. `T0-T5-MATCHED-RESULTS.json`
8. `DONOR-FUNCTION-DIRECTIONAL-ATLAS.md`
9. `COMPATIBLE-FUNCTION-PRESERVATION.md`
10. `RESTORATION-AND-STATE-ISOLATION-RECEIPTS.json`
11. `COMPACT-EXECUTION-TRANSFER-ATLAS.md`
12. `TRANSPLANTATION-LIFECYCLE-RESOURCE-FRONTIER.md`
13. `RESOURCE-LEDGER.jsonl`
14. `NEGATIVE-DATA-LEDGER.md`
15. `TRANSPLANTATION-DISPOSITION.json`
16. `PROPOSED-NEXT-EXPEDITION.md` (`DESIGN_ONLY`, `HOLD`)
17. `SCIENTIST-HANDOFF.md`
