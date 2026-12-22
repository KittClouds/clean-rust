# PRISM a001 Hillclimb & Bug-Catch Log (Tag: Tempest)

| Rung | Change / Catch | Outcome | Disposition |
| --- | --- | --- | --- |
| `iter1` | First compile of `prism/src/` (`6,272 B`, `10/10` custody, `float=do=bright=0`). | Odin caught `..<=` range typo (use `..=`) and keyword `distinct` -> `distinct_cnt`. | FIXED |
| `iter2` | First full `odin test prism`. | `p02`, `p4`, `p56`, `live`, `0` warm allocs (`128` sweeps) all passed immediately; `p3` caught denominator swap `(a.den / g1) * (b.den / g2)` in `pr_rat_mul` (gave `125/62` instead of `1176251/158720`). | **CAUGHT BY EXACT RATIONAL ASSERT & FIXED** (`(a.den / g2) * (b.den / g1)`) |
| `iter3` | Clean-room Python oracle `verify_prism.py` run against `a001` outputs. | `ORACLE_P3=0 ORACLE_P4=0 ORACLE_P5_P6=0`; caught `verify_prism.py` line 32 adding `cw` to `vfr` on `w <= b` instead of `lf <= b` (`23/26`). | FIXED (`verify_prism.py`) |
| `iter4` (final `a001`) | Re-run full `build-a001.ps1`. | **`all_gates_ok=true`, `total_mismatches=0` (`0/26, 0, 0, 0`), `Cold-H 0x00020500` PASS, `6/6` byte-identical `RUN-01==RUN-02`, `9 ms`!** | **ADOPTED** |
| `v2-iter1` | Isolated `v2/` (`phase diagram`, `n=8 A->B->C->A LRU-2`, `P4-ext 3-state`). | `float=do=0`, `3/3` byte-identical `RUN-01==RUN-02`, `4/36` strict Lens dominance, `LRU-2` eviction tax spike `1 -> 6 -> 1 -> 4`, `1,876/4,096` irreducible Tier-3 Mealy (`mod3_tier=3`). | **ADOPTED (`v2`)** |
