# SELECTIVE-MEMBRANE-A001 · Inspection & Cleanup Receipt

## 1. Preflight Design Inspection
- Designed directly from Luz's Section II–VIII synthesis (*Structure vs. Relevance vs. Economy*, *Epistemic Symbiosis $\sim_A \cap \sim_B$*, *Access $\neq$ Authority*, *B02 Wall*, and *Acquired Selective Permeability*).
- Caught and prevented a subtle preflight trap before coding: a *fixed* Byzantine permutation `x_L ^ 3` is bijective and can be re-learned by any static lookup table as a renamed symbol. Used a genuinely contradictory non-bijective Byzantine poison `(xl + ((t & 3) + 1)) & 3` that destroys mutual information on `ch0` while keeping `ch3` clean.

## 2. Defects Discovered & Repaired During Post-Implementation Audit
1. **Low-Sample Lag-2 Noise in `ARM2_STRUCT_TRAP` (`src/sm_engine.odin`):** Initial draft checked lag-2 deviation only once at `t == 24` (`22` samples, `< 1` std dev separation between `1/3` and `1/4`), causing `ARM2` to pick `ch0` by luck in `R0`/`R1`. Upgraded `ARM2` to evaluate true Markov transition non-uniformity (lag-1 forbidden repeats + lag-2 excess) across rolling 32-tick epochs -> `ARM2` now cleanly detects and chases the Luz Decoy (`885 pm` decoy leak, `270 pm` mean acc, `230 pm` late acc).
2. **Spurious Warm-up Veto in `ARM4_PROV_STATIC` (`src/sm_engine.odin`):** Run 1 showed `ARM4` firing `veto=1` during clean `R0`/`R1` warm-up (`t < 16`) before its 16-entry lookup table finished filling. Added a `t >= 24` warm-up grace -> `ARM4` now fires `veto=0` on `R0`/`R1` (`open=2.00`) and `veto=1` only when `ch0` genuinely fails (`R2`/`R3`/`R4`).

## 3. Verification & Cleanup
- Static hygiene (`verify_selective_membrane_a001.py`): `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `ext_imp_hits=0`.
- `odin test src -disallow-do`: **`2/2 PASS`** (`9.18 ms`, **`0` memory leaks**); disposable `sm_test.exe` removed.
- Release build (`-o:speed -disallow-do`) + independent Python oracle: **`SELECTIVE_MEMBRANE_A001_ORACLE_OK = true`**, dual-run SHA-256 bit-identical on `report.json`, `matrix42.csv`, `econ5.csv`; exact Python gel bridge parity (`1ch_rx=78, 1ch_e=372, 4ch_e=1488, err=0`).
- **Unresolved / Open Boundaries:** Multi-hop (>2 island) acquired modularity and non-stationary concurrent multi-channel dependencies remain future work; qualification remains `HOLD` pending independent review.
