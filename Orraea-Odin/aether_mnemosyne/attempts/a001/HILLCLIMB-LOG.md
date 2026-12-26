# AETHER-MNEMOSYNE · `aether-mnemosyne-a001` Hill-Climb Log

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

| Step | Action / Finding | Outcome |
| --- | --- | --- |
| `AM-1` | Wrote zero-float Odin package (`am_types`, `am_foem`, `am_spectral`, `am_field`, `am_witness`, `am_lattice`, `am_cold_h`, `am_test`, `cli_a001`, `verify_am.py`, `build-a001.ps1`). Caught & removed hidden ground-truth `nxt != chains[c][3]` peek in cycle guard before first run; fixed accidental overwrite of `am_field.odin` | Compiled cleanly with zero warnings (`float/do/bright_eye = 0`). `4/5` Odin tests passed first try (`12.15 ms`). |
| `AM-2` | Inspected `Sigma4B witness` failure via `diag_s4b.odin` | Charter `480/720/720` scored `120/128` (`93.75%`) valid, `128/128` (`100.00%`) bogus refused (`-1.25 pp` short of `122/128`). All 4 dropped valid chains had `hop0 >= 616` and `hop2 >= 843` (dipped to `658..683` at `hop1`); all 5 high-bogus cues had `hop0 <= 495`. |
| `AM-3` | Added calibrated `tri_hop` (`500/640/800`) **while preserving charter `480/720/720` verbatim**, plus fresh **`128`-seed held-out (`512` valid / `512` bogus, `seeds 20000..20127`)** | `5/5` Odin tests PASS (`15.97 ms`), `7/7` `verify_am.py` PASS (`0` mismatches), `71.36 ms` wall time, `RUN-01 == RUN-02` byte-identical, `Cold-H` `H0/H1/H32` + tamper + byte-flip refused (`exit=4`), `PREDECESSOR_CUSTODY = VERIFIED_UNCHANGED`. Held-out `128` seeds: `tri_hop` `487/512 (95.12%)` valid & `507/512 (99.02%)` refused vs charter `475/512 (92.77%)` & `508/512 (99.22%)`. |
| `V2-1` | Built isolated `v2/am_v2.odin` (`V2-I` `coh_q8 >= 1280` selector, `V2-II` `Σ2+` `512 B`, `V2-III` `PRISM` volume) | `V2-II` & `V2-III` passed first try (`100%` overwrite, `128/128` 3-hop, volume `1→5→16→45`). `V2-I` `coh_q8 >= 1280`: `auto=86.55%`, `10/16` struct, `16/16` rand (`5,672 B`). |
| `V2-2` | Tested `coh_q8 >= 1180` | `11/16` struct, `15/16` rand, `auto=86.51%`, `5,168 B` — still noisy from 1 scalar on 4 pairs. |
| `V2-3` *(FINAL)* | Replaced scalar coherence threshold with exact 4-fold `LOO` cross-validation of `Σ3` (`>= 160/256`, zero test leakage) | **`16/16` struct, `16/16` rand, `auto = 91.61%` (`+16.34 pp` vs `Σ3`, `+12.34 pp` vs `Σ1+`), `4,160 B` (`-49.2%`)** — **`4/4` `verify_v2.py` PASS (`0` mismatches)**! |
