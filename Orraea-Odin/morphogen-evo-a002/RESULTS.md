# `MORPHOGEN-EVO-A002` — Results (Cross-State `(org, rep)` Transaction Atomicity & Exact Primitive Op Accounting)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` · `morphogen-evo-a002` · Tag: `Tempest`
- **Predecessor (frozen, untouched):** `morphogen-evo-a001` (`research:run:ginger-kitsune-odin-lab-v01:morphogen-evo-a001:77f9aa29670fc31a7903`, `me_raw.json` SHA-256 `635bfa6e652db69b242f080eebd8cafc07202c1d5cef662f1ca1545b2180f334`).
- **Build & verification:** Odin `dev-2026-12` (`-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`, bounds ON); `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`; **`6/6` tests in `454.5113ms`** (`0` warm allocs, `0` leaks, `0` bad frees); **`0` drifts, `0` unexpected rollbacks across all 23 run rows**; `exact_parity_with_frozen_a001 = true`.
- **Determinism & oracle:** `run1 == run2` SHA-256 `9bc5f32f951c1d06a745ac7af94212520aedda8a8df95c1992c178c4b0d29d89` (`10,684 B`), `FINAL_RECEIPT_ROOT = 0xd70b9a6d07f30494`, `ME2_ORACLE_OK=True failed=[]` (`9/9`).
- **Authority & qualification:** `proposed` / `HOLD` / `ai_only_self_audit`.

## 1. Engineering Seam #1: Cross-State Transaction Rollback (`org` + `rep`)

In frozen `morphogen-evo-a001` (`me_repro.odin:560-565`), `me_evolve_step` called `me_rep_register(rep, best_gene)` **before** `me_absorb_organ(org, &best_cand)` without rolling back `rep` on absorption failure (orphaning an unabsorbed gene and returning `new_species_born = true` with `born = false`), and could silently overwrite `gene_idx = 0xFF` when `rep` was full.

`morphogen-evo-a002` routes commit through `me_commit_gene_and_absorb` (backing up `rep^`, refusing `gid == 0xFF` via `tx_refusals_rep_full`, and rolling back BOTH `org` and `rep` on any absorption failure while incrementing `org.rep_rollbacks`). All 3 new seam tests passed:
- `test_me2_tx_rollback_full_slots_after_admission`: real `W5_R1_MASK_2A` Stage-2 admission passed `Ω_B`, `me_rep_register` mutated `rep`, `me_absorb_organ` failed (all `6` organ slots occupied) → `born=false`, `is_new=false`, `org` and `rep` (`count=4`) bitwise unchanged, `rep_rollbacks=1`.
- `test_me2_tx_rollback_overflow_after_admission`: real `W5_R1_MASK_2A` Stage-2 admission passed `Ω_B` with one `Ω_A` cell poisoned at `-32768`/`+32767` opposing `-ptarget`, `me_absorb_organ` hit real `i16` overflow → `born=false`, `is_new=false`, `org` and `rep` (`count=4`) bitwise unchanged, `rollback_count=1`, `rep_rollbacks=1`.
- `test_me2_tx_refuses_when_repertoire_full`: `rep.count == 12` (`ME_MAX_GENES`) → refused cleanly without `0xFF` corruption, `tx_refusals_rep_full=1`, `org` and `rep` bitwise unchanged.

## 2. Engineering Seam #2: Equivalent Primitive-Operation Speedup vs `cand_evals`

Uniform `12.85×` `cand_evals` in `a001` **masked a `~20×` spread in actual inner cell operations** (`prim_cell_ops` counts every `(a, b)` cell visit inside `me_fit_prim_on_mask`, `me_fill_wmask`, `me_update_mod_em`, `me_fit_l2_drop`, `me_score_mdl`, and Stage-2 `rem_l1`, plus `64` butterfly ops for `wv.fwht_column(16)` and exact `me_trimmed_mean_i8` sort/sum ops; excludes the single post-admission `me_absorb_organ` write pass).

| Comparison (`EVO_DENOVO / EVO_HERIT`) | `cand_evals` | `fit_prim_calls` | `mod_em_calls` | `mdl_score_calls` | **`prim_cell_ops` (actual!)** | Why it diverges |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| **`W5_R1x2A` (`EP2_TR`)** | `12.85×` (`257.0` vs `20.0`) | `17.31×` (`865.5` vs `50.0`) | `20.28×` (`608.5` vs `30.0`) | `5.06×` | **`5.79×`** (`12,449,980` vs `2,149,045`) | Inherited gene runs `RANK1` (`16×5×5` sweeps)! |
| **`W6_XOxCI` (`EP2_TR`)** | `12.85×` (`257.0` vs `20.0`) | `13.95×` (`907.0` vs `65.0`) | `14.44×` (`650.0` vs `45.0`) | `4.89×` | **`101.63×`** (`13,941,276` vs `137,179`) | Inherited `GATE_SGN(XOR,CIRC)` skips `RANK1` entirely! |
| **`W7_R1xXO` (`EP2_TR`)** | `12.85×` (`257.0` vs `20.0`) | `16.01×` (`896.5` vs `56.0`) | `17.76×` (`639.5` vs `36.0`) | `4.83×` | **`5.13×`** (`14,082,860` vs `2,743,489`) | Inherited gene runs `RANK1`! |
| **`W8_GEN2` (`GEN2`)** | `2.13×` (`296.5` vs `139.1`) | `2.05×` (`955.9` vs `465.7`) | `1.63×` (`659.4` vs `404.8`) | `1.68×` | **`1.28×`** (`13,031,345` vs `10,177,985`) | Heavy `RANK1` Stage-2 search shrinks net win! |

Notice that on `W6_XOxCI`, running `EVO_HERIT` (`137,179` ops/seed) actually used **slightly fewer `prim_cell_ops`** than `STATIC_4` (`137,399` ops/seed) while jumping from `40.70%` to `92.98%`!

## 3. Exact `W8_GEN2` `gen=2` Gene Captured

`W8_GEN2_SAMP gene[5] gen=2 GATE_SGN(p1=4, p2=0) pack=20 B` — the sole `1/12` `gen=2` birth gated `W5`'s `PROMOTE(RANK1, XOR)` (`gene[4]`) with a **second `RANK1` sign-gate (`p2=0`)**, confirming it was **not** a genuine 3-group interaction involving `CIRCULANT` or `2ADIC`.
