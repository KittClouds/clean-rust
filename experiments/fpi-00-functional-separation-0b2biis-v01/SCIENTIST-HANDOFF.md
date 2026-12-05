# FPI-00 Stage 0B.2B-II-S — Scientist Handoff (`FPI-00-0B2BII-SEPARATION-V01`)

- **Disposition:** **`Decision A`** (`P-only` functional sufficiency confirmed on **both seeds** across `Pop_K`, `Pop_G`, and strict `Pop_G_Novel`) + **`Decision D`** (`R-Soft` `60 B` reproduces `S111`/`S001` query execution to `0.0` with `0 B` neural weights; `R-Hard` `5 B` preserves hard accuracy but explodes log-loss to `>10` nats) | **`Qualification: HOLD`**
- **Authorization Executed:** `BOUNDED_FROZEN_FUNCTIONAL_SEPARATION_DIAGNOSTIC_ONLY` (`0` fits, `2` principal `K_M11` checkpoints evaluated unchanged + `16/16` verified intact, `54` `DEV_CONFIRM` rules unmaterialized)
- **Resource Compliance (`PASS`, `0.25 s` Periodic + Boundary Watchdog):** **`19.2188 / 300.0 CPU-s`** (incl. `2.0 s` billed dev setup fixes, `280.7812 s` unused), `max_inc_rss = 28.707 MiB`, **`min_avail_ram = 8,599.54 MiB >= 2,048 MiB`** across `23` samples.

## 1. Central Scientific Answer Across `Gates 00–11`

1. **Gate 00–02 Custody, Census & Native Replay Parity:** Verified `16/16` `u300` hashes, reconciled `"384 state"` as `64 (h) + 64 (M_payload) + 256 (P_ctx0) = 384 floats` (distinct from `32`-float `M_meta` init `-1.0` and `256`-float inactive `P_ctx1 = 0.0`; `416` active / `672` allocated floats), reconciled `14` original vs `13` `G1`-transformed rules in `Pop_G_Novel` (`18` eps), and verified **`0.0` replay parity diff** against `0B.2B-I-CM` and `0B.2B-I-G`.
2. **Gate 03 `2×2×2` Factorial & ABI Completeness:** `S101 (h+P) == S111 (Native)` and `S010 (M-only) == S000 (Empty)` bitwise (`0.0` diff), proving the declared `C_omega(h, P)` query ABI is complete (without implying `M` was unused during support acquisition). **`h-only` (`S100`) collapses to chance (`0.302–0.359`, `0` exact ops)** and `h×P` interaction overlaps zero everywhere.
3. **Gates 04–05 Clean `P-only` Sufficiency, Reattachment & Sham Specificity:**
   - Clean `P-only` (`S001`: reset `h=0, M_payload=0, M_meta=-1.0`) achieves **`0.6238 / 0.5625`** (`Pop_K`), **`0.5791 / 0.5601`** (`Pop_G`), and **`0.6146 / 0.6042`** on **`Pop_G_Novel` (`+28.35 pp [+13.61, +43.08]` & `+24.11 pp [+7.59, +41.07]` cluster gains over Empty, `96%–107.5%` retained native utility)**, passing BOTH prospective screens on both seeds.
   - Self-reattachment & clean replay parity = **`0.0`**; norm/spectrum-preserving `Sham_P` (`<= 1.19e-6` SVD diff), `A2`, and `ZeroP_Throughout` all collapse to chance (`0.314–0.361`).
4. **Gates 06–09 Compact Payloads & `7/18` Conditional Subset:** `R-Soft` (`60 B`) matches `S001`/`S111` to `0.0` (`243`-pushforward diff `<= 2.12e-7`); `R-Hard` (`5 B`) blows up CLL (`10.15–12.39`). On the `7/18` native exact `G-Novel` subsets, **`P-only` preserves `7/7` (`1.0000`) in both seeds**, revealing **`0/14` (`Jaccard = 0.0`) seed overlap**.

## 2. All `18` Deliverables (`experiments/fpi-00-functional-separation-0b2biis-v01/`)

1. `FUNCTIONAL-SEPARATION-EXECUTION-CONTRACT.md`
2. `COORDINATE-PREDECESSOR-RECONCILIATION.md`
3. `SEPARATION-POPULATION-LOCK.json`
4. `FROZEN-CHECKPOINT-INTEGRITY.json`
5. `SUPPORT-END-STATE-CENSUS.json`
6. `NATIVE-ACQUISITION-PARITY-RECEIPTS.json`
7. `STATE-SEPARATION-FACTORIAL-RESULTS.json`
8. `P-ONLY-FUNCTIONAL-SUFFICIENCY-ATLAS.md`
9. `SELF-REATTACHMENT-AND-SHAM-RECEIPTS.json`
10. `HP-COMPLEMENTARITY-ATLAS.md`
11. `COMPACT-OPERATION-REPRESENTATION-ATLAS.md`
12. `FUNCTIONAL-INTERFACE-COMPATIBILITY.md`
13. `SEPARATION-LIFECYCLE-RESOURCE-FRONTIER.md`
14. `RESOURCE-LEDGER.jsonl`
15. `NEGATIVE-DATA-LEDGER.md`
16. `FUNCTIONAL-SEPARATION-DISPOSITION.json`
17. `PROPOSED-NEXT-EXPEDITION.md` (`DESIGN_ONLY`, `HOLD`)
18. `SCIENTIST-HANDOFF.md`
