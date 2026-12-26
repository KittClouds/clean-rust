# EPIGENESIS-A001 · Negative Results, Tradeoffs & Honest Boundaries

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `epigenesis-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. Falsified Boundary: Regulation Alone Cannot Solve Absent DNA (`E5_NOVEL_D`)

When `NOVEL_D` (`scale=3` `RANK1` outside `G0..G3`) appeared with zero cues, every frozen-only epigenetic arm failed on `NOVEL_D`:
- `A3_EPI_GLOB`: `NovEx = 17.24%` (`706/4096`), `NovRet = 18.07%` (`370/2048`)
- `A4_EPI_COND`: `NovEx = 17.87%` (`732/4096`), `NovRet = 19.09%` (`391/2048`)

Regulation prevents forgetting of what is already encoded; it **cannot synthesize missing computational DNA**. Only adding structural gene birth (`A5_EPI_GROW`) rescued `E5_NOVEL_D` (`NovEx 69.34%`, `NovRet 80.86%`, `16/16` births).

## 2. Initial Defect Caught & Preserved: Pointwise-Union Novelty Suppression

The initial `A5_EPI_GROW` draft measured novelty as `max_g(score[g]) < 4` (pointwise union across all 4 frozen genes). Because `G3` (`ULTRA_2ADIC`) outputs `±3` on `50%` of the grid (`d=0`) and `NOVEL_D` outputs `±3`, random collisions plus `G1`/`G2` hits caused **57–76/128 accidental exact matches** on `6/16` seeds (`2, 7, 8, 9, 11, 13`), capping `miss_ewma` at `150–177 < 180` and preventing even a single birth attempt:
- **Initial run (before fix):** `10/16` births, `AllEx = 74.84%`, `NovEx = 41.97%`, `A5_RET = 90.38%`, oracle `6/7` (`EPI_ORACLE_OK=False`).
- **Root-cause fix:** Track mismatch of the **expressed gene/promoter** (`scores[chosen_g] < 4`) instead of the pointwise union, require `ex_ok >= best_old_ok + (cnt >> 2)` alongside `ex_ok >= 80%`, and remove retroactive chromatin credit on birth (`cond_ev = {}; cond_cnt = {}`).
- **Post-fix run:** `16/16` births, `0` spurious births on `E0..E4`, `AllEx = 83.58%`, `NovEx = 69.34%`, `NovRet = 80.86%`, `A5_RET = 88.18%`, oracle `7/7` (`EPI_ORACLE_OK=True`).

## 3. Transient Lineage-Confusion Tax on Pure Temporal Shifts (`E1`, `E2`, `T1`)

`A4_EPI_COND` pays a measurable switching tax whenever an environment undergoes purely **temporal** shifts with no spatial promoter:
- `E1_TEMP_CYC`: `A4` `89.63%` vs `A3` `92.63%` (`-3.00 pp`, `CLck = 5.8/seed`, `16.6` vs `6.0` switches)
- `E2_NOIS_CYC`: `A4` `89.79%` vs `A3` `92.72%` (`-2.93 pp`, `CLck = 4.6/seed`, `13.6` vs `5.0` switches)
- `T1_NOIS_CYC`: `A4` `83.65%` vs `A3` `89.05%` (`-5.40 pp`, `CLck = 5.4/seed`, `14.8` vs `5.0` switches)

During unannounced shift boundaries, `A4`'s decayed `cond_ev` temporarily mixes old and new regime observations and briefly misattributes time to a spatial bit before unlocking. This is the exact cost paid for `+42.95 pp` (`E3`) and `+48.52 pp` (`T2`) on simultaneous chimeras.

## 4. `T1_NOIS_CYC` & `E1/E2/E5` `A1_HARD_SW` `bi=0` Tie-Break Artifact

On `T1_NOIS_CYC`, jittery `A1_HARD_SW` scored `91.12%` all / `98.96%` `RetEx` vs `A3_EPI_GLOB`'s `89.05%` / `87.07%`, despite making `84.2` switches/seed (`1010` total vs `60`). Two factors explain this cleanly:
1. On deterministic 256-bit transforms (`pal.Planes`), clean ticks yield zero lag (`1`-tick instant switch on regime change).
2. In `epi_run_tr_row`, `A1_HARD_SW` initializes `bi := 0` and only replaces on strict `>`. When `12.5%` corrupted `y_obs` matches **zero** of `{HPP, BBM, ROT90, CRITTERS}`, all scores tie at `0`, snapping `A1` to index `0` (`HPP`), which happens to be the `RetEx` target! We left `A1` unmodified to avoid changing a baseline post hoc to flatter `A3`.

Similarly, on clean `E1_TEMP_CYC` and `E5_NOVEL_D`, `A1_HARD_SW` hits `99.54%` / `99.51%` `RetEx` (instant 1-tick return at `161.4` / `236.8` switches/seed) while collapsing on `E3_CHIM_XOR` (`56.90%`) and `T2_CTX_BRCH` (`50.26%`).

## 5. `A0_PLASTIC1` Wins Against `A3` on Stationary Spatial Chimera (`E3_CHIM_XOR`)

Because `E3_CHIM_XOR` is a **stationary** spatial partition `(a ^ b) & 1`, a mutable `16x16` table (`A0_PLASTIC1`, `81.58%` / `ChiEx 86.87%`) outperforms global-only switching arms (`A1/A2/A3`: `56.90%–60.29%`). Only conditional epigenetic regulation (`A4_EPI_COND`: `97.77%` / `ChiEx 100.00%`) beats `A0`.

## 6. Regulator Memory Overhead (`3.38x` Genome Size) & Generic Feature-Basis Scope

- **SRAM cost:** `sizeof(Epi_Regulator) = 960 B` vs `sizeof(Epi_Genome) = 284 B` (`cond_ev: [12][2][6]i32` alone occupies `576 B`). Future `epigenesis-a002` work can test saturating `i16`/`i8` chromatin counters and sparse promoter allocation.
- **Feature basis, not feature synthesis:** `epi_field_feat` and `epi_tr_feats` provide a fixed generic 12-feature Boolean basis (`a, b` bits, XOR/sum parity, `ygg_depth>=1`; `pal.even_sublattice_parity`, pop counts, LSBs, `x[0]^x[3]` parity). Winning promoters (`(a^b)&1`, `a>=8`, `even_sublattice_parity`, `tot>=128`) are **selected** from this basis rather than synthesized de novo.
- **Chromatin-reset-on-birth nuance:** In `A5_EPI_GROW`, birthing `G4` clears `cond_ev`/`cond_cnt`, sets `glob_ev[gi] = 256`, and caps older `glob_ev[g]` at `200` (zero edits to `G0..G3` DNA, `FrzE=0`). This slightly reduced `E5` `RetEx` from `90.38%` (prior draft) to `88.18%` while raising `NovRet` to `80.86%`.
- **Single-scale newborn repertoire:** `epi_grow_rank1_from_buf` only fits `RANK1` (`scale in 1..6`). Novel `XOR_DYADIC`, `CIRCULANT`, or higher-order laws remain untested in `a001`.
- **Scope:** Small synthetic `16x16` integer fields and 256-bit reversible cellular transforms (`16`/`12` seeds); AI-only self-audit (`proposed` / `HOLD`).
