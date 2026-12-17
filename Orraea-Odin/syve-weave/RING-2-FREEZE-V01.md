# OWNER FREEZE · `Orraea-Odin/syve-weave` v0.1 (`a020`) — Ring 2 Query-Execution & Composition Layer

- **Status:** `RING_2_ENGINEERING_FREEZE` (`proposed` / `HOLD` — locked baseline for Ring 3 composition; not production-promoted)
- **Package / Attempt:** `Orraea-Odin/syve-weave` (`package syve_weave`, Odin `dev-2026-12`) · `ginger-kitsune-odin-lab-v01` / `syve-weave` / `a020`
- **Freeze Date:** `2026-12-17`
- **Immutable Ring 1 Bedrock:** `Orraea-Odin/syve` v1.3 (`a018`, frozen via `a019`, `RING-1-FREEZE-V13.md` `sha256: f04c9efeb1b659e8320bb421ba1cc5de43523c87bef9cc0132465b71344f3740`)

## Pinned Receipts & Digests (Client-Computed)

- **Ring 1 Pinned Bake-Off Receipt (Unchanged):** `Orraea-Odin/syve/SYVE-BAKEOFF-RECEIPT.json` (`377,523` B, `sha256: e9dc07147fd4a27e7ceaf81c9077b11394152e909b0004cab7f6d8de72ee2c34`)
- **Ring 1 Pinned Source Manifest (Unchanged):** `Orraea-Odin/syve/results/SYVE-SOURCE-MANIFEST-V01.json` (`4,180` B, `sha256: 42f179335cb16b96ae703b173987f9a551967a3537bcfa0efc7453c538864f79`)
- **Ring 2 Bake-Off Receipt:** `Orraea-Odin/syve-weave/SYVE-WEAVE-RECEIPT.json` (`301,648` B, `sha256: 822768886c239060c01479b4c0162f1e4be4529f54ab50ce063bfbea2214eed1`)
- **Ring 2 Source Manifest:** `Orraea-Odin/syve-weave/results/SYVE-WEAVE-SOURCE-MANIFEST-V01.json` (`2,476` B, `sha256: 7350c6bd7d53dcd7177fcf565c21718e71e14c3bd90e0c54affc8528d413b624`)
- **Ring 2 Bench Binary:** `syve_weave_bench.exe` (`sha256: 80a9370d934dfd1f0a536ce5a4cefc479d108f0daaccdfda5c270504f8158f6f`, `-o:speed -microarch:native -vet -vet-packages:syve_weave`, bounds checks ON)

## Locked Ring 2 Contract (Six Catches Sealed)

1. **Frozen Composition Profiles (Strict Ring 1 Substrate Reuse):**
   - **Default Linear Coverage Profile (`R2_B` / `R2_E_RIDF`):**
     - `R2_B_OLXQ` / `R2_B_ZFBXQ`: `I_doc` coverage mass + linear coverage multiplier (`gamma = 0.50`, `p = 1.0`) over Ring 1 `V13_O_LXQ_Plus` and `V13_ZF_BXQ_Plus`.
     - `R2_E_OLXQ_RIDF` / `R2_E_ZFBXQ_RIDF`: `RIDF` coverage mass (`I_doc - I_poisson`, cancellation-free `lam*(1 - 0.5*lam)` for small `lam`) + linear coverage (`gamma = 0.50`, `p = 1.0`). Strongest overall Ring 2 profile across NEON S01 (`0.8034` nDCG@10, beating FTS5 `0.797`) and least-regression on Gate 4 R2.3 (`0.8687`, `-0.0093` vs Ring 1).
   - **Empirically Retired from Default:** Quadratic coverage (`R2_C`, `gamma = 0.25, p = 2.0`) and `I_ctf` control (`R2_D`) are retained for regression/diagnostic visibility only; quadratic coverage suffered a `-0.0478` nDCG@10 / `-0.1303` Recall@10 collapse on long multi-concept Gate 4 R2.3 queries.
   - **Quarantined Diagnostic (`DIAG_R2H`):** Query-side alpha-hyphen splitting (`NEON S01`: `0.8103` OLXQ / `0.8112` ZFBXQ, beating `GEN-ACQ-v02` `0.808`) remains strictly quarantined as a diagnostic toggle (`diagnostic_only_r2h`), not active in default Ring 2 arms.

2. **All Six Mathematical & Systems Catches Sealed (`weave_test.odin`):**
   - **Catch 1 (Negative-Prior Coverage Inversion):** Positive group gain `G_pos(d) >= 0` is strictly separated from negative document prior `prior^-(d) <= 0`; continuous coverage multiplies `G_pos(d)` only: `S_R2(d, q) = G_pos(d) * [gamma + (1 - gamma) * C_info(d)^p] + prior^-(d)`.
   - **Catch 2 (`IZ0` Coverage Invariance):** Coverage mass `w_g` uses document-level information `I_doc` (or `RIDF` over `df`), never `I_ctf`; `df == N` stopword groups yield `w_g == 0` regardless of `ctf` inflation.
   - **Catch 3 (`OP-02` Independent Group-Local Max-Pooling & `O(1)`-in-`G` Workspace):** Each group `g` maintains independent per-document max-pooling over its literal + stem/compound expansions (`grp_gain[d] = max_{e in g} gain_e(d)`), executing group-by-group so persistent workspace stays strictly `O(1)` in group count `G` (`ws_windowed = 837.3 KiB` constant across `10K / 100K / 500K` docs and `g = 8 / 32 / 128`).
   - **Catch 4 (No Expansion-Count Prior Inflation):** Document prior `prior^-(d)` counts visible concept groups once per group (never multiplied by expansion fan-out).
   - **Catch 5 (`M04.2b` Bidirectional Zero-Pollution Stemming + Singleton Aliasing):** Protected inflectional stemmer with exact-vs-stem literal dominance, zero cross-stem pollution, and singleton aliasing (`stem_aliases` / `compound_aliases` avoid redundant merged posting lists).
   - **Catch 6 (Exact Non-Linear `C_max(W)` Window & Group Pruning):** Exact upper-bound window/block pruning under monotone coverage `f(C) = gamma + (1 - gamma) * C^p` with 100% bit-exact parity across `Group_TAAT == Group_WTAAT == Group_BMM == Group_Adaptive` over `5,000` randomized 1–128 group queries.

3. **Verified Invariants (Do Not Regress):**
   - **Zero BM25 / Neural / LLM in `src/`:** Verified `0` BM25 references across `Orraea-Odin/syve-weave/src/*.odin`.
   - **Immutability & Hygiene:** `Orraea-Odin/syve` Ring 1 hashes unchanged (`6/6` tests pass, `0` leaks); `git status --short -- rust rust-native` is clean (empty).
   - **Tests & Safety:** `2/2` Ring 2 test suites pass (`-o:speed -microarch:native -vet -vet-packages:syve_weave`, bounds checks ON, `0` leaks, `0` warm steady-state heap allocations, `3/3` fault injections caught).
   - **Capacity & Refusal Elimination:** `MAX_WEAVE_GROUPS = 128` (`Gate 4 V02 R2.3` `Q43_visible_groups = 26`, zero 32-group refusals), `COMPOUND_V02` whole-identifier transport (`0%` sibling bleeding), `VisibleOnly` + Shannon OOV mass `U_OOV`.
   - **Scale & ACL Performance (`500K` docs, 5-rep medians):**
     - `g = 8`: `TAAT 81.150 ms` -> `W-TAAT Lin 61.214 ms`, `W-TAAT Quad 59.227 ms` (`1.37x`), `Adaptive 64.873 ms`, `1% ACL 1.275 ms` (`94.07%` block skips).
     - `g = 32`: `TAAT 566.551 ms` -> `W-TAAT Lin 452.647 ms`, `Adaptive 451.566 ms`, `1% ACL 6.812 ms` (`97.05%` skips).
     - `g = 128`: `TAAT 1,216.068 ms` -> `W-TAAT Lin 977.983 ms`, `Adaptive 1,021.360 ms`, `1% ACL 16.132 ms` (`95.12%` skips).
   - **Real-Corpus Gate R2-K3 Summary (10,000-resample paired bootstrap, seed `0x2202B00757A92026`):**
     - `NEON S01` (`40` q): `R2_E_ZFBXQ_RIDF = 0.8034` (`+0.0381` vs Ring 1 `0.7653`, `+0.0278` vs `Opp1` `0.7755`, `W/T/L = 17/15/8` vs Ring 1); `R2_B_ZFBXQ = 0.8024`; `R2_B_OLXQ = 0.8017` (MRR `0.9250`).
     - `GEN-00 ordinary_dev_v02` (`128` q): `0.9617 / 1.0000 / 0.9375` (`W/T/L = 0/128/0`, exact preservation).
     - `GEN-00 transfer_dev_v02` (`144` q): `0.6369 / 0.7778 / 0.5787` (`+0.1667` `[+0.1111, +0.2292]`, `W/T/L = 24/120/0` vs both `Opp1` and Ring 1).
     - `GEN-00 diagnostic_ge_v02` (`144` q): `0.8312 / 0.9444 / 0.8102` (`+0.2010` `[+0.1513, +0.2540]`, `W/T/L = 64/80/0` vs `Opp1`; `+0.1454` `[+0.1018, +0.1919]`, `W/T/L = 39/105/0` vs Ring 1).
     - `Gate 4 V02 R2.3` (`56` q, honest tradeoff): `R2_E_ZFBXQ_RIDF = 0.8687` (`-0.0093` `[-0.0186, -0.0006]` vs Ring 1 `0.8780`, `-0.0143` vs `Opp1` `0.8830`); `R2_B_ZFBXQ = 0.8647`.

4. **Ring 3 Composition Rule:**
   - Treat both `Orraea-Odin/syve` v1.3 (`a018`/`a019`) and `Orraea-Odin/syve-weave` v0.1 (`a020`) as immutable Ring 1 + Ring 2 bedrock.
   - Ring 3 (phrase/proximity/structural cues via `dragonfly-spanner`) binds through the preserved `Structural_Cue` and `token_pos` sockets without mutating Ring 1 unigram math or Ring 2 concept-group coverage math.
