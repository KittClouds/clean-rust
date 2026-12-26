# EPIGENESIS-A001 · Inspection & Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Run:** `epigenesis-a001`  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## A. Preflight Inspection

- Inspected read-only donors (`cap-frozen/src`, `walshveil/src`, `yggdrasil/src`, `credit/src`, `qst-v3/src`, `palindromia/src`) and verified live APIs: `cap.cap_factor_eval`, `wv.fwht_column`, `ygg.depth_bin`, `crd.crd_clamp`, `crd.PINS6_Schmitt_32` (`crd_pins6_get_i4`/`set_i4`), `q3.Tracker` (`.ONE_HOT`), `q3.Chain`, `q3.step`, `pal.Planes`, `pal.evolve_planes`, `pal.even_sublattice_parity`.
- Confirmed zero modifications to frozen predecessors (`meiosis-a001`, `morphogen-evo`, `morphogen-evo-a002`, `Tile-Tech`, and all donor packages).

## B. Post-Implementation Inspection & Defects Discovered

1. **Static hygiene (`src/epi_test.odin:48`):** Earlier draft contained `t3.ret_tot / 4` (`src_div_hits=1`). Replaced with `>> 2`. Re-verified `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`.
2. **Stale noise-rate comments (`epi_field.odin`, `epi_transform.odin`):** Comments stated `15%` corruption while code applies `(epi_sm64(&rng) & 7) == 0` = `12.5%`. Corrected both comments to `12.5%`.
3. **Pointwise-union novelty suppression (`epi_field.odin`, `A5_EPI_GROW`):** Measuring `max_g(score[g]) < 4` allowed unrelated frozen genes (especially `G3` `ULTRA_2ADIC` emitting `±3` on half the grid) to collide with `NOVEL_D` (`57–76/128` accidental hits on seeds `2, 7, 8, 9, 11, 13`), suppressing birth attempts (`10/16` births, `NovEx = 41.97%`, oracle `6/7`). Replaced with **expressed-regulator mismatch** (`scores[chosen_g] < 4`, `sel_miss_ewma >= 160`) plus relative-advantage gate (`ex_ok >= best_old_ok + (cnt >> 2)`).
4. **Retroactive chromatin credit on birth (`epi_field.odin`, `A5_EPI_GROW`):** Earlier draft set `reg.cond_ev[f][p][gi] = reg.cond_cnt[f][p]` on newborn `G4`, retroactively treating `G4` as 100% accurate over pre-birth history. Replaced with clean reset (`reg.cond_ev = {}; reg.cond_cnt = {}`), `glob_ev[gi] = 256`, and stale-`glob_ev` cap at `200` (zero mutations to `G0..G3`).
5. **Cold-discovery vs return conflation (`E5_NOVEL_D`):** Added `nov_ret_ok` / `nov_ret_tot` (`ep == 5`) separately from pooled `nov_ok` / `nov_tot` (`ep == 2 + ep == 5`), and strengthened `verify_epi.py` to require `nov_ret > 80%` AND `0` spurious births across `E0..E4`.
6. **`final_genes` tracking (`epi_field.odin`):** Changed per-seed overwrite to max across seeds (`if u32(genome.count) > row.final_genes`).
7. **Baseline transparency:** Left `A1_HARD_SW` `bi=0` tie-break intact rather than altering a baseline after seeing `T1_NOIS_CYC`, and disclosed the artifact in `NEGATIVE-RESULTS.md`.

## C. Execution & Verification Summary

- `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- `odin test src` (bounds ON, `-vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`): `3/3` passed in `8.1282ms` (`0` warm allocs, `0` leaks, `0` bad frees)
- Dual-pass determinism: `run1 == run2` SHA-256 `9f18037ff9340418625142808ae1e53468183625b972c7feedf2cc45dc9a89f9` (`14,131 B`), `FINAL_RECEIPT_ROOT=0x4ea0b821edaa0ed7`
- Independent Python 3 stdlib oracle (`verify_epi.py`): `EPI_ORACLE_OK=True` (`7/7` checks passed)
- Re-ran full `build.ps1` after all edits above.

## D. What Remains Unresolved

- `Epi_Regulator` resident size (`960 B`) exceeds `Epi_Genome` (`284 B`) by `3.38x`.
- Transient promoter-confusion tax (`-2.93` to `-5.40 pp`) on purely temporal shifts (`E1`, `E2`, `T1`).
- `A5_EPI_GROW` fits only `RANK1` (`scale 1..6`); multi-family gene birth and de novo promoter synthesis remain open.
- Chromatin-reset-on-birth slightly lowered `E5` `RetEx` (`90.38% -> 88.18%`).
- `E3/T2/T3` rely on promoter selection within a generic 12-feature Boolean basis.
- Scientific qualification remains `HOLD` (`ai_only_self_audit`).
