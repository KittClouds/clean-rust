# EPISTEME · A003 (`The Unannounced World`) — Results

- **Campaign:** `seven-law-minds-episteme-v01`
- **Attempt:** `a003` (`Orraea-Odin/episteme-a003/`)
- **Standing:** `proposed`
- **Scientific Qualification:** `HOLD`
- **Review Status:** `ai_only_self_audit`
- **Predecessor Custody:** `seven-law-minds-a002/` and all 19 donor directories (`1,043` files) verified byte-identical pre-run and post-run (`missing=0, mismatches=0`).

## 1. Executed Build, Test & Oracle Gates

| Check | Outcome | Observed Value |
| --- | --- | --- |
| Static Hygiene Scan (`episteme-a003/src/*.odin`, `cli/*.odin`) | PASS | `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` |
| Odin Unit Test + Tracking Allocator (`odin test`) | PASS | `1/1` passed in `516.7628ms`, `0` leaked bytes |
| Dual-Pass Determinism (`episteme_a003.exe`, `-o:speed`) | PASS | `run1/report.json == run2/report.json` (`sha256: ef89d936dca36fa769caa61704b765acdfce1f45bfcea0ed19af5ed3bd3d9d43`) |
| Companion Eye Dual-Pass (`epi_eye_a003.exe`, `-o:speed`) | PASS | `run1/eye.json == run2/eye.json` (`sha256: d478d12d33cb36d2b07c5a488dd4c03f8999cdc7444fb938c28d69d9458d1a0d`) |
| Python 3 Independent Oracle (`verify_episteme.py`) | PASS | `EPISTEME_A003_ORACLE_PASS=True` across all 7 N-tile configs |
| Post-Run Donor Custody Check (`19` dirs, `1,043` files) | PASS | `checked=1043 missing=0 mismatches=0` |

Total executed ecology operations across all 7 configurations: **`745,170` ops**.

## 2. Seven N-Tile Placement & Ablation Matrix (`CFG_0`–`CFG_6`)

| Config | Tiles | CBWAs | Dyn Budget | Poison Leaked | ACT A1/B/A2 L1 | GW A1/B/A2 (‰) | Empty Court Abstain / False Locks | CBWA Percept / Court 6v / Same-J SAT / Strat 12v | Credit Corr -> Rep L1 | Post Verify | Overall Pass |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `CFG_0_A002_BASELINE` | 7 | 1 (`Court`) | 64 | 0 | `357 / 0 / 357` | `1000 / 1000 / 914` | `false / 1` | `0 / 8 / false / 0` | `0 -> 0` (`built_ok=false`) | `false` | `false` |
| `CFG_1_CBWA_PERCEPT_ONLY` | 12 | 1 (`Percept`) | 88 | 0 | `0 / 0 / 0` | `1000 / 1000 / 914` | `true / 0` | `4 / 0 / false / 0` | `658 -> 0` | `true` | `false` |
| `CFG_2_CBWA_COURT_ONLY` | 12 | 1 (`Court`) | 88 | 0 | `0 / 0 / 0` | `1000 / 1000 / 914` | `true / 0` | `0 / 8 / false / 64` | `658 -> 0` | `true` | `true` |
| `CFG_3_DUAL_CBWA_PERCEPT_COURT` | 13 | 2 (`P+C`) | 88 | 0 | `0 / 0 / 0` | `1000 / 1000 / 914` | `true / 0` | `4 / 8 / false / 64` | `658 -> 0` | `true` | `true` |
| `CFG_4_ABLATE_FORAGE_QUAR` | 14 | 3 (`P+C+Cr`) | 88 | **`26`** | **`357 / 292 / 357`** | `1000 / 1000 / 914` | `true / 0` | `4 / 8 / false / 64` | `0 -> 0` (`built_ok=false`) | `false` | `false` |
| `CFG_5_ABLATE_EMPTY_COURT` | 14 | 3 (`P+C+Cr`) | 88 | 0 | `0 / 0 / 0` | `1000 / 1000 / 914` | **`false / 1`** | `4 / 8 / false / 64` | `658 -> 0` | `true` | `false` |
| `CFG_6_FULL_EPISTEME_ECOLOGY` | **15** | **3 (`P+C+Cr`)** | **88** | **0** | **`0 / 0 / 0`** | `1000 / 1000 / 914` | **`true / 0`** | **`4 / 8 / false / 64`** | **`658 -> 0`** | **`true`** | **`true`** |

Exact integer Shapley attributions (`shapley_credit_exact_int`) in `CFG_6`: `phi_act=12264`, `phi_for=8168`, `phi_gw=3056`, `phi_mm=4592`.

## 3. Live 6-Variable `Mx ^ y = c` Quantum Mind Eye Handoff (`epi_eye_a003.exe`)

Written live by `episteme_a003.exe` to `handoff.txt` (`n_vars = 6`: bits `0..2` = `x`, bits `3..5` = `y`):
- `A` relations: `11 -> 0 (hist 1)`, `22 -> 0 (hist 1)`, `37 -> 0 (hist 1)`
- `M` mixed relations: `11 -> 0 (hist 1)`, `22 -> 0 (hist 1)`, `37 -> 0 (hist 1)`, `37 -> 1 (hist 2)`

Companion `epi_eye_a003.exe` verdicts:
- `reg_a_verdict`: `0` (`Classical_Consistent`)
- `same_j_verdict`: `5` (`Impossible_Tapestry_Certified`, `same_j_dual = 12`)
- `strat_verdict`: `3` (`Hidden_History_Stratified`)
- `eqm_all_ok`: `true`, `eqm_betti1`: `2`, `eqm_snap0`: `0x0dd05d7b8e19844b`
