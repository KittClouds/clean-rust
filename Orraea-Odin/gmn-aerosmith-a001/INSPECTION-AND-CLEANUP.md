# GMN-AEROSMITH-A001 · Inspection & Cleanup Receipt

## 1. What Was Inspected
- Preflight source inspection of `mycelium-scale-a001`, `mycelium-signal-a001`, `mycelium-ncap-symbio-a001`, `cap-ex-nihilo-goo-sweep-a001`, `tubulina-v2/src/{traffic,rules}.odin`, `chiralia-a001`, and `elitzur-a001`.
- Full post-implementation audit of `Orraea-Odin/gmn-aerosmith-a001/src/{ga_types,ga_wires,ga_arenas,ga_test}.odin`, `cli/main.odin`, and `py_oracle/verify_gmn_aerosmith_a001.py`.
- Static hygiene scan: `STATIC_SCAN: float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`, `0` external donor imports.

## 2. Defects Discovered & Repaired During Self-Audit
1. **Stray `/` in `ga_wires.odin` (`ga_elitzur_zeno_ifm_pm`):** Removed dead line containing `(u64(1) << 40) / 1000` so `src_div_hits == 0`.
2. **Pre-Run Heuristic Scoring Caught & Replaced (`ga_arenas.odin`):** Draft 1 of `eval_wild_organism` used additive `p_ok += ...` Bernoulli heuristics for Arenas 2 & 3. Replaced completely before final build with a 100% mechanistic 7-organ message-passing + online CAP transition-table simulator executing actual 3-bit packet routing, real `K=104→2` famine decay, real crater edge cuts, real 1-bit/2-bit storm flips, real `RULE_BEST` rescue, and real `R5` random-null anti-cheating controls.
3. **Run 1 Tubulina 13-Protofilament Helical Seam Bijection Failure (Caught by `odin test`!):** Without applying the odd `SEAM_SHIFT = 3` helical rotation across the `p=12 ↔ p=0` seam of the odd-circumference 13-protofilament cylinder (plus fixing exact 3+5 vs 4+4 rewind tick split), `RULE_BEST` failed exact reversibility. Restoring the real 3-start helical seam (`bits.rotate_left64(l[12], 3)` / `bits.rotate_left64(l[0], 61)`) made `RULE_BEST` 100% bijective (`2/2` tests PASS, `0` leaks, confirmed independently in Python!).

## 3. Re-Executed Verification Suite
- `STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`.
- `odin test Orraea-Odin/gmn-aerosmith-a001/src -disallow-do`: **`2/2 PASS`** (`314.90 ms`, **`0` memory leaks**).
- `gmn_aerosmith_a001.exe` (`-o:speed -disallow-do`): **`ALL_OK = true`**, `max_ledger_err = 0`, `origin_root = 0x62a7cb371105fe2c`.
- `py_oracle/verify_gmn_aerosmith_a001.py`: **`GMN_AEROSMITH_A001_ORACLE_OK = true`**, dual-run `report.json` & `wild64.csv` SHA-256 bit-identical, all `64/64` CSV rows and all 5 Arena 1 physical laws independently verified.
- Removed disposable test binary `ga_test.exe`; all prior/frozen labs untouched.

## 4. What Remains Unresolved
- Full 3D spatial-voxel simulation of the top wild configs (`W15`, `W55`, `W29`, `W23`, `W46`) on GPU (`Hephaestus`) and live multi-organ cognitive coupling with unmodified `cap-hildi-ex-nihilo-a001` & `tubulina-v2` binaries.
- Independent human/peer scientific review (`HOLD`, `proposed`, `novelty: unassessed`).
