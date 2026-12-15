# GENERATION-SEMANTIC-CONTRACT · DV VII & DV-EK-01 Exact Semantic and Numerical Contracts

**Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`  
**Scope:** Wave 1 (Stages RV1–RV2) — Exact semantic, feature-geometry, and numerical contracts extracted from `src/head_abi.rs`, `src/stage_c6_c8.rs`, `src/kernel_m2.rs`, `src/stage_r3_r4_r5.rs`, `DV7-FROZEN-GENERATION.dv7cap`, and `frozen_gen_k3_v1.bin`.

---

## 1. Disjoint Feature Namespace Geometry (`DV7CAP01`)

`DV7-FROZEN-GENERATION.dv7cap` partitions its `35,123` frozen `u64` feature keys into **three strictly sorted, pairwise-disjoint** namespaces built exclusively from `acq_4096` (`min_df_ext = 6` for extension lanes):

| Namespace | Key Count | Index Range (in Head Vectors) | Key Encoding & Provenance | SHA-256 of Packed `u64` LE Keys | Head Allocations |
|---|---:|---|---|---|---|
| `U_base` (`RF0_PARENT_ABI`) | `15,343` | `0 .. 15,343` | `pack_key(lane 0..5, kind 0..15, a: 28b, b: 28b)` across `C0Shape`, `C0Surface`, `C1Window`, `C2Frame`, `C3Sentence`, `C4Section` | `28e9a7987f43f4a8e0011f68bdac2a18879b54bea39f39e0e67a98749cb50029` | `w_e` (`1×f32`), `W_t` (`4×f32`), `w_u` (`1×f32`) |
| `L_RF3` (Admission-Only) | `10,465` | `15,343 .. 25,808` (in `w_e` only) | `fnv1a_tag(0xA301..0xA305, ...)` directional context backoff (`ls/fs`, `es/rs`, `ls/fs/es/rs`, `lt|fs`, `rt|es`), `df >= 6`, excluded if in `U_base` | `5e62212131e3780f9e36f9629fb4dd1f25eed019320ecc63cfcf5644d448dea7` | `w_e` (`1×f32`) **only**; `0` bytes in `W_t` and `w_u` |
| `L_RF1` (Typing / Optional `U4`) | `9,315` | `15,343 .. 24,658` (in `W_t` and `w_u` when `onto_rf1 = true`) | `fnv1a_tag(0xA101..0xA105, ...)` case-lowered first/last word prefix (2, 3) & suffix (2, 3, 4), `df >= 6`, excluded if in `U_base` | `3335a2ad6fbb36f090a809e9d729aef06ff65e8ec2a95e30f1232031b49051a1` | `W_t` (`4×f32`), `w_u` (`1×f32` when `onto_rf1 = true`); `0` bytes in `w_e` |
| **Total Disjoint Keys** | **`35,123`** | — | Verified pairwise overlaps: `U_base ∩ L_RF3 = 0`, `U_base ∩ L_RF1 = 0`, `L_RF3 ∩ L_RF1 = 0` | — | `dim_adm = 25,808`, `dim_typ = 24,658`, `dim_onto = 24,658` |

> **Important Frozen Capsule Flag Fact (`flags = 63 = 0b111111`):**  
> While `HeadSpecificConfig::DV7_COMPOSED_DEFAULT` in `src/head_abi.rs` sets `onto_rf1 = false`, the frozen artifact `DV7-FROZEN-GENERATION.dv7cap` (and `FROZEN-GENERATION-MANIFEST.json`) has **`onto_rf1 = true`** (`flags = 63`), `dim_onto = 24,658`, and `w_u.len() = 24,658`. Both `Dv7CapsuleV1` and `PortableRendezvousGenV2` preserve the exact `flags` bitmask from the binary header (`adm_rf3=true`, `typ_rf1=true`, `onto_rf1=true`, `use_bc1=true`, `use_u4=true`, `use_deferral=true`).

### `DVEKGEN1` (`frozen_gen_k3_v1.bin`) Feature Geometry Contrast
`frozen_gen_k3_v1.bin` (`EK-01` 6-channel) uses only the `15,343` `U_base` keys (`rf3_keys = []`, `rf1_keys = []`). Its key set is **identical** to `DV7CAP01`'s `base_keys` (`15,343` keys, 100% set equality), stored in unsorted native `fid` order (`0..15,343`) rather than sorted order.

---

## 2. Exact Numerical Accumulation, Calibration & Decision Contracts

### 2.1 Storage Precision vs Accumulation Precision
- **`DV7CAP01` Weights & Biases:**
  - `w_e: Vec<f32>` (`25,808`), `b_e: f32` (`-2.154876947402954`)
  - `w_t: Vec<[f32; 4]>` (`24,658`), `b_t: [f32; 4]` (`[-0.27397018671035767, 0.07375486940145493, 0.08208782225847244, 0.1181274950504303]`)
  - `w_u: Vec<f32>` (`24,658`), `b_u: f32` (`-0.48578593134880066`)
  - **Accumulation rule:** Every `f32` weight and `f32` feature value is widened to `f64` **prior to multiplication**, and biases initialize `f64` accumulators:
    - `z_e = (b_e as f64) + Σ (w_e[fid] as f64) * (v as f64)`
    - `z_t[c] = (b_t[c] as f64) + Σ (w_t[fid][c] as f64) * (v as f64)` for `c in 0..4`
    - `z_u = (b_u as f64) + Σ (w_u[fid] as f64) * (v as f64)`
- **`DVEKGEN1` Weights & Biases:**
  - `w_e: Vec<f32>`, `w_t: Vec<[f32; 4]>` (same `f32` widened to `f64` at accumulation)
  - `w_u: Vec<f64>`, `bias_e: f64` (`-1.9296637199695852`), `bias_t: [f64; 4]`, `bias_u: f64` (`-0.47188365500839796`) stored directly in IEEE-754 `f64`.
  - `PortableRendezvousGenV2` stores `w_u` in `Vec<f64>` with `w_u_precision: OntologyWeightPrecision` (`F32` vs `F64`) and `b_e, b_t, b_u` in `f64` so both `DV7CAP01` and `DVEKGEN1` are represented with **zero** precision loss.

### 2.2 Platt Calibration, `U4`, Softmax-4, and Deferral (`DV7CAP01` Frozen Constants)
1. **Admission Probability (`q`):**
   $$q(x) = \sigma(\text{cal\_scale} \cdot z_e + \text{cal\_shift})$$
   - `cal_scale = 1.332344900214122` (`f64`)
   - `cal_shift = -0.40384650180051956` (`f64`)
   - `tau_exist = 0.24` (`f64`)
   - Computed via numerically stable `stable_sigmoid` (split on `z >= 0.0` vs `z < 0.0`, returning `Err` on non-finite input).
   - Candidates with `q < tau_exist` are rejected (`NonEntity`); in deferred execution (`execute_flat_deferred`), `W_t`, `L_RF1`, and `U4` are never evaluated for rejected candidates.
2. **Ontology Support Head (`U4`):**
   $$u(x) = \sigma(z_u) \quad (\text{or } 1.0 \text{ if } \neg\text{use\_u4})$$
   - `tau_u = 0.50` (`f64`)
   - If `use_u4 && u < tau_u`, disposition is `RecognitionDisposition::EntityOutOfOntology`.
3. **4-Way Conditional Type Head (`W_t` + `L_RF1`):**
   - `r = stable_log_softmax_4(z_t).0` (`[f64; 4]` over `[Person, Org, Place, NamedArtifact]`).
   - `best_t` selected by `max_by(|a, b| a.1.total_cmp(&b.1))` with max probability `best_tp = r[best_t]`.
4. **Ambiguity Deferral (`use_deferral = true`, `tau_defer = 0.40`):**
   - Operational exact policy: if `use_deferral && best_tp < tau_defer`, disposition is `RecognitionDisposition::EntityTypeUnknown`. Otherwise `RecognitionDisposition::EntityTyped(EntityClass::from_index(best_t))`.
   - Note: `OA10`-style no-deferral diagnostic comparator sets `deferral.enabled = false` (`use_deferral = false`) while leaving all weights, calibration, `BC1`, and `U4` untouched.

### 2.3 Boundary Policy (`BC1` in `DV7CAP01` vs `BC3` in `DVEKGEN1`)
- **`DV7CAP01` (`BC1` Unary Containment Suppression):**
  Applied post-admission over admitted spans `outs`:
  - A candidate `i` is suppressed (`active[i] = false`) if:
    1. Its token span length `(tok_end - tok_start) >= 4`, AND
    2. There exists another active admitted candidate `j != i` contained inside `i` (`outs[i].start_byte <= outs[j].start_byte && outs[j].end_byte <= outs[i].end_byte`) with `outs[j].q > outs[i].q + 0.08`.
  - Because `BC1` depends strictly on `(q, start_byte, end_byte, tok_start, tok_end)`, running `BC1` after deferred `W_t`/`U4` scoring is mathematically invariant with respect to running `W_t`/`U4` before `BC1` (`0` output differences).
- **`DVEKGEN1` (`BC3` Pairwise Compatibility):**
  Uses `PairwiseBoundaryCompat` (`w_pair: [f64; 7]`, `bias: f64`, `suppress_threshold: f64 = 0.65`).

---

## 3. Cryptographic Integrity Trailer Contract
- **`DV7CAP01`:** Raw `32`-byte FIPS 180-4 SHA-256 digest of `bytes[..len - 32]`.
- **`DVEKGEN1`:** `64`-byte lowercase ASCII hexadecimal UTF-8 string of the FIPS 180-4 SHA-256 digest of `bytes[..len - 64]`.
- **`DVRVGEN2`:** Raw `32`-byte FIPS 180-4 SHA-256 digest of `bytes[..len - 32]`, plus explicit `generation_sha256` source provenance string and strictly non-serialized `parity_verified_against_ref: Option<String>` (always `None` upon deserialization).
