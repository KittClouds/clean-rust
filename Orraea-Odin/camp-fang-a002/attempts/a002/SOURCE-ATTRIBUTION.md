# CAMP FANG-Ω · `a002` · Source Attribution & Custody Record

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `camp-fang-omega-a002`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Behavioral Passing Gates:** `NONE`

## 1. Strict Observatory Wall & Zero-Float Hygiene

- **Behind the glass (Python only):** `py_observatory/gen_fg2_traces.py` generated real `float64` dynamics (`G1A`: `GDA`, `ExtraGradient`, `OptimisticAdam`, `Symplectic`; `G2B`: `AdamW`, `Lion`, `RMSProp`, `Sophia_Clip`) and wrote strictly unlabeled shuffled `Q16` trajectories to `C:/orraea-odin-target/camp-fang-a002/fixture/fg2_foreign_traces_q16.bin` (`35,782,688 B`, `sha256: c0969e3e5781e0190bb3f48b60bdfee49fb5cd38ca00d0a74949080d22aab6a1`).
- **Python-only key:** `fg2_foreign_traces_key.json` (`sha256: 479859e28390eb258f2caf74add99e9fd97323ad6255df2075ec01701bad3af2`) — never read by Odin.
- **Odin hygiene (`FG2-G0`):** `float=0`, `do=0`, `gf257_divmod=0`, `sibling_tile_imports=0`, `ocellus=0`, `MEM leaks=0 bad_frees=0`.
- **Immutable Mother Anchor (`221,184/221,184` + Cold-H fail-closed check):** `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8` (from `ml.ml_make_mother()`).

## 2. Read-Only References

- `Orraea-Odin/victy/` (`victy_bus`, `tile_w3_child`) — Cold-H `0x00020500` bundle writer/loader only. Zero `tile_w0_spine`/`tile_w1_brood`/`tile_w2_jester` imports.
- `Orraea-Odin/mallabor/src/` — `ml_make_mother()` anchor only.
- `Orraea-Odin/seeker-tiles/` (`sk_00_jester_echo`, `sk_08_crown_dialectic`) — conceptual witness-splitting reference only (`sibling_tile_imports = 0`, `73/73` source files untouched).

## 3. Frozen Custody Verification (`17/17` Manifests, `269` Files, `bad = 0`)

| Manifest | Files | Bad |
|---|---:|---:|
| `mallabor-a001` | 10 | 0 |
| `mallabor-a002` | 9 | 0 |
| `fang-of-victory` | 15 | 0 |
| `uni-a001` | 8 | 0 |
| `victy-a001` | 8 | 0 |
| `fp-source` | 45 | 0 |
| `fp-artifact` | 6 | 0 |
| `prism-a001` | 17 | 0 |
| `ml3-source` | 12 | 0 |
| `ml3-artifact` | 17 | 0 |
| `ml4-source` | 8 | 0 |
| `ml4-artifact` | 11 | 0 |
| `fg1-source` | 12 | 0 |
| `fg1-artifact` | 14 | 0 |
| `fg1-fixture` | 2 | 0 |
| `seeker-tiles` | 73 | 0 |
| `fg2-fixture` (`FG2-TRACES-MANIFEST.json`) | 2 | 0 |
| **Total** | **269** | **0** |

- `G:\camp-fang-a002-target` existence check: `False` (`0` writes to `G:`).
- Git commits / pushes: `0`.
