# CAMP FANG-Ω · `a001` · Source Attribution & Custody Record

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `camp-fang-omega-a001`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Behavioral Passing Gates:** `NONE`

## 1. Strict Observatory Wall & Zero-Float Boundary

- **Behind the glass (Python only):** `py_observatory/gen_foreign_traces.py` executed authentic `float64` backpropagation (`TP_Binding`, `RGCN_4Rel`, `QK_Attn`, `Ravine_Diag` × `SGD`, `Momentum`, `Adam`, `12,288` shuffled unlabeled trajectories, `T=24`, `D=4`).
- **Sealed handoff:** `C:/orraea-odin-target/camp-fang-a001/fixture/foreign_traces_q16.bin` (`15,335,456 B`, `sha256: 5a649bcb7348695783fb5632a424114ee50d73715fd34d8ca01a03a3b744db4d`) carries **zero optimizer labels or equations**. Ground-truth labels live solely in `foreign_traces_key.json` (`sha256: 4701fa8f7b0a58ba720ffd905145c10e15776938ee86644d024ea3f9dd82b593`), read exclusively by `py_oracle/verify_fg1.py`.
- **Odin hygiene (`FG1-G0`):** `float=0`, `do=0`, `sibling_tile_imports=0`, `ocellus=0`, `MEM leaks=0 bad_frees=0`.

## 2. Read-Only Imports

| Frozen Package | Usage | Access |
|---|---|---|
| `Orraea-Odin/victy/` (`victy_bus`, `backplane`, `tile_w3_child`) | Primary `Victy` chassis (`F0`) and `Cold-H 0x00020500` bundle writer/loader (`w3_cold_write`/`w3_cold_load`). Zero imports of `tile_w0_spine`, `tile_w1_brood`, or `tile_w2_jester`. | Read-only |
| `Orraea-Odin/mallabor/src/` | Matched world builders (`ml_build_garden_4th`, `ml_build_nullarbor_cave`) and mother anchor (`e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`) | Read-only |
| `Orraea-Odin/frozen-python/` (`victy`, `seeker`) | Invoked strictly via `python -I -B` in `py_oracle/verify_f0_parity.py` (`Pool(16)`, `0/16,384` mismatches) | Read-only |

## 3. Frozen Custody Verification (`13/13` Manifests, `168` Files, `bad = 0` Pre & Post)

| Manifest | Files Checked | Bad |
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
| `fg1-fixture` (`FOREIGN-TRACES-MANIFEST.json`) | 2 | 0 |
| **Total** | **168** | **0** |

- `G:\camp-fang-a001-target` existence check: `False` (`0` writes to `G:`).
- Git commits / pushes: `0`.
