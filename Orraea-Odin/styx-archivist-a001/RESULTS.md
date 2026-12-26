# STYX-ARCHIVIST-A001 · Results Receipt
## Live 5-Tile Reaction: `NTT` × `FERRYMAN` × `ENTROPIA` × `ANAMNESIS_KODI` × `HEPAR`

**Campaign:** `physis-mycelium-v01`  
**Attempt:** `styx-archivist-a001` (strictly standalone under `Orraea-Odin/styx-archivist-a001/`; all five donor trees imported directly and untouched)  
**Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Direct Donor Imports (zero local substitutes):** `../../ntt/src`, `../../ferryman/src`, `../../entropia/src`, `../../anamnesis_kodi/src`, `../../hepar/src`  
**Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`  
**Verification:** `elapsed=6.67 ms`, `det_ok=true`, `origin_root=0xb4aed3de9d3a6661`, `STYX_ARCHIVIST_A001_ORACLE_OK=True`

---

## 1. End-to-End 5-Tile Reaction Scenarios

| Scenario | `NTT` → `FERRYMAN` | `ENTROPIA` | `ANAMNESIS_KODI` | `HEPAR` Tier | Wasted Pins (Gated vs Blind) |
| --- | --- | --- | --- | --- | ---: |
| **`SCEN_A` Clean Scrambled + Delayed** | `OK_EXACT`, **`8/8`** exact source+lag, `ambig=0x0` | `4` DFS-protected, `4` decohered | Skips `4/8` (`76` vs `152` ops = **`-50.0%`**), repairs `4/4` (`D0=1/1`); `fiber_uniq=1`, `fiber_open=1 (d=2)` | **`Pin_Active`** | `0` vs `0` |
| **`SCEN_B` Tied / Ambiguous Channels** | `OK_EXACT_MULTIPLE_OPTIMA`, **`6/8`** certified, `ambig=0x3 ({0,1})` | `3` protected, `3` decohered | Skips `3`, repairs `3` | **`Archive_Recipe`** | **`0` vs `2`** |
| **`SCEN_C` Hall-Infeasible Bus** | `REFUSED_INFEASIBLE`, `hall_L=0x7`, `hall_R=0x3` (`|N(U)|=2<3`) | Skipped (`0`) | Skipped (`0`) | **`Recycle`** | **`0` vs `8`** |

## 2. 64-Trial Mixed Stress Sweep (`32` Clean + `16` Ambiguous + `16` Hall-Infeasible)
- **Exact Certified Source+Lag Pairs:** **`352 / 352` (`100.0%`)**
- **Ambiguity Witness Recall:** **`16 / 16` (`100.0%`)**
- **Hall Infeasibility Witness Recall:** **`16 / 16` (`100.0%`)**
- **Purity-Gated `ANAMNESIS_KODI` Ops Saved:** **`3,344` ops (`-50.0%` vs blind ECC with `0` fidelity loss)**
- **Wasted Residency Pins:** **`0` gated vs `160` blind (`-100.0%` waste)**
- **`HEPAR` Structural Closure (`hepar_echo_assay`):** `best_root = 0`

## 3. Artifact Integrity (Client-Computed SHA-256)

| Artifact | Bytes | Client-Computed SHA-256 |
| --- | ---: | --- |
| `Orraea-Odin/styx-archivist-a001/src/styx_reaction.odin` | `9,717` | `627e17c5a6372645f49ccfdc24dfe42a901bbb0a43afb659d1847e1de886614a` |
| `Orraea-Odin/styx-archivist-a001/cli/main.odin` | `4,863` | `fe910b98129990e3a38bdd514e2a96db983ddb1c887297295a9ced4794f49381` |
| `Orraea-Odin/styx-archivist-a001/oracles/verify_styx.py` | `1,917` | `f89e0a90b3f4f3b8ce398e96fa79fc4eceb03063181bf39972178fa40d3fa7fd` |
| `Orraea-Odin/styx-archivist-a001/build_and_run.ps1` | `1,528` | `0711d9322d5e0bcf32c1a48c275f4e07318b3cf822bd733ce7c6067b7766a2fe` |
| `C:/orraea-odin-target/styx-archivist-a001/styx_results.json` | `724` | `128f6b00d17f722d368a6aa174ead02bc78d94228c81f024843e7fc76d06ea5f` |
