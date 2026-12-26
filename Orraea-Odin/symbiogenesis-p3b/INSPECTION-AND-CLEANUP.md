# `SYMBIOGENESIS-P3B` — Inspection & Cleanup Receipt

## What Was Inspected
- **Live donors (read-only, untouched):**
  - `palindromia/src/{pal_types,pal_engine,pal_retrodict,pal_store}.odin`: verified `Palindromia_Cell_128` (`128 B`), `Planes` (`32 B`), `VAULT_4X4`, `ORIGIN_MASS=8`, `MAX_ERASED=14`, `evolve_planes`, `reverse_planes`, `pal_retrodict`, and `journal_replay`.
  - `kintsugi-fano/src`, `qst-v3/src`, `credit/src`: zero modifications.
- **Self-code (`symbiogenesis-p3b/src/*.odin`, `cli/main.odin`, `oracles/verify_p3b.py`):**
  - Verified zero oracle leakage inside `p3b_unpack_planes`, `pal_retrodict`, `p3b_sheet_sig16`, and Experiment C's `FANO_PAL_HYB_Q3` repair step.
  - Verified zero floats, zero `do`, zero `/` or `%` operators in `src/*.odin` (`STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`).
  - Verified `0` heap allocs, `0` leaks, `0` bad frees (`3/3` tests in `6.8419ms`).

## Defects Discovered & Repaired
1. **Build hygiene (`build.ps1`):** Added quoted-string stripping to static `/` scan (for import paths) and passed `-collection:kitsune=...` required transitively by `credit/src`.
2. **Experiment C unpaired RNG (adversarial self-review!):** Initial run included `arm_id` in `p3b_run_stream`'s RNG seed, giving `FANO_ONLY` (`41/48`) and `FANO_PLUS_Q3` (`43/48`) different shock sequences. Removed `arm_id` from `rng` so all 4 arms are strictly paired (`FANO_ONLY == FANO_PLUS_Q3 == 44/48` `HPP`, `47/48` `FEISTEL2X2`).
3. **Detector scope conflation (`p3b_run_hybrid`):** Initial run counted `QST-V3` alarms on background-damaged sheets (`fwhole=0, fplane=16`, e.g., `HOLE 22×22`) as `q3_false_alm`, causing oracle failure. Scoped `q3_false_alm` strictly to trials where the entire `1,024`-cell sheet is exact (`0` false alarms on both `PAL` and `QST-V3` across all `33` rows!).
4. **Added `ERASE_SCAT 6/16` (`37.5%`)** to expose the honest `MAX_ERASED=14` refusal cliff.

## Reruns Executed
- Full `build.ps1` rerun: `3/3` tests (`6.8419ms`), `run1 == run2` SHA-256 `3305ee1c68a1f165e4059749ba821f9b1e386429b8eaa2b1841a80ef69e24517` (`21,092 B`), `FINAL_RECEIPT_ROOT=0xf74260827d38f1c9`, `P3B_ORACLE_OK=True` (`8/8`).

## Unresolved / Out-of-Scope
- Valid-donor `FOREIGN 32×32` replacement evades `PALINDROMIA` (`0/16`) and still requires `QST-V3` (`16/16`).
- `MAX_ERASED=14` limits single-cell `pal_retrodict` rescue to at most `1` open byte (14 bits) in `Planes`; bit-level (channel-independent) erasure flags instead of byte-level `c.gone & 1` could double resilience and remain future work.
- Frozen/donor trees untouched; zero git commits/pushes; build outputs strictly under `C:\orraea-odin-target\symbiogenesis-p3b\`.
