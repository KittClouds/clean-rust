# FPI-00 Stage 0B.2B-I-CM — Oracle Versus Acquired Execution Report (`Gate 10`)

Clean separation of execution (`O0`, `O1`, `O2`, `O3`) on `TUNE_K` (`1,728` queries) & `TUNE_R` (`1,728` queries):
- **`O0` (Exact oracle `(w, b)` -> isolated `compose_modular_probs`):** **`1.000000`** acc (`0.000000` CLL) across all `108` `DEV_TUNE` episodes. Zero execution deficit inside `conv3` when supplied exact coefficients.
- **`O1` (Soft acquired `C_omega(s_end)` -> `compose_modular_probs`):** `K_M11` native soft probability execution.
- **`O2` (Hard argmax modal `(w_hat, b_hat)` -> deterministic `conv3`):** Matches exact `0/1` class of modal operation (`cll` explodes `10–18` due to zero-probability wrong predictions).
- **`O3` (Native `out_head` sequential & independent fork readout):** For `M00` & `M01`.

| Fit (`TUNE_K`) | `O0` Oracle | `O1` Acquired Soft | `O2` Acquired Hard Modal | `O3` Native Indep (`Seq`) | Coeff Recovery `mean / joint` |
|---|---:|---:|---:|---:|---|
| `K_M00_s20261204` | `1.0000` | N/A | N/A | `0.3160` (`0.3200`) | N/A |
| `K_M01_s20261204` | `1.0000` | `0.32697*` | `0.32697` | **`0.3947`** (`0.3461`) | `0.5148 / 0.0093` |
| `K_M10_s20261204` | `1.0000` | **`0.41493`** | `0.40104` | N/A | `0.2815 / 0.1019` |
| **`K_M11_s20261204`** | `1.0000` | **`0.63426`** | **`0.63252`** | N/A | **`0.6296 / 0.4444`** |
| `K_M00_s20261205` | `1.0000` | N/A | N/A | `0.3160` (`0.3287`) | N/A |
| `K_M01_s20261205` | `1.0000` | `0.33044*` | `0.33044` | **`0.3941`** (`0.3715`) | `0.4963 / 0.0093` |
| `K_M10_s20261205` | `1.0000` | `0.32523` | `0.34433` | N/A | `0.2815 / 0.0000` |
| **`K_M11_s20261205`** | `1.0000` | **`0.55151`** | **`0.55151`** | N/A | **`0.5741 / 0.3333`** |

*\*Notice on `K_M01`: its auxiliary `C_omega` head learned `96–100%` of intercept `b` (`mean = 0.515/0.496`), yet its native `out_head` reached only `0.3947 / 0.3941` (`Decision D`: native non-modular readout only partially accesses extracted rule structure, and `Q0_native_seq` loses another `2–5` points over `indep_forks`!). Conversely, for `K_M11`, the `36.6–44.8%` gap between `O0` (`1.0000`) and `O1` (`0.6343 / 0.5515`) sits completely upstream in coefficient identification (`44.4% / 33.3%` exact joint vector) rather than compositional execution (`O2 == O1` within `0.17%`).*
