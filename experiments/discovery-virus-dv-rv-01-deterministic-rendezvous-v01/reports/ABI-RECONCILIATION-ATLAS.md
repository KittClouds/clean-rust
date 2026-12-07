# ABI-RECONCILIATION-ATLAS · Exact 600-Byte Reconciliation & Binary Layout Atlas

**Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`  
**Scope:** Exact byte-level reconciliation of `DV7-FROZEN-GENERATION.dv7cap` (`877,512` bytes) vs DV VII's `STATE-EXPENDITURE-LEDGER.json` (`878,112` bytes), plus full wire-format comparison against `DVEKGEN1` (`552,717` bytes) and `DVRVGEN2`.

---

## 1. Exact Reconciliation of the 600-Byte Difference (`878,112` vs `877,512`)

`ComposedCapsule::state_accounting()` in `src/head_abi.rs` (lines 439–498) and `capsule_bytes_only()` (lines 1091–1112) compute a **nominal budget** for the serialized capsule totaling `878,112` bytes, whereas `ComposedCapsule::serialize_binary()` (lines 819–871) emits the compact wire format `DV7CAP01` totaling **`877,512` bytes**.

The difference is **exact: `-600` bytes (`877,512 - 878,112 = -600`)**, arising from three fixed-overhead terms (all variable key and weight arrays match to the exact byte):

| Component | `STATE-EXPENDITURE-LEDGER.json` Formula & Bytes | Actual `DV7CAP01` Wire Bytes | Delta (`Actual - Ledger`) | Exact Root Cause |
|---|---:|---:|---:|---|
| `base_key_table_bytes` | `15,343 × 8 = 122,744` | `122,744` | `0` | Exact `u64` LE array |
| `rf3_key_table_bytes` | `10,465 × 8 = 83,720` | `83,720` | `0` | Exact `u64` LE array |
| `rf1_key_table_bytes` | `9,315 × 8 = 74,520` | `74,520` | `0` | Exact `u64` LE array (`typ_rf1 \|\| onto_rf1`) |
| `w_e_adm_f32_bytes` | `25,808 × 4 + 4 = 103,236` | `103,236` | `0` | `25,808` `f32` weights + `b_e` (`4`B `f32`) |
| `w_t_typ_f32_bytes` | `24,658 × 16 + 16 = 394,544` | `394,544` | `0` | `24,658` `[f32; 4]` rows + `b_t` (`16`B `[f32; 4]`) |
| `w_u_onto_f32_bytes` | `24,658 × 4 + 12 = 98,644` | `24,658 × 4 + 4 = 98,636` | **`-8`** | Ledger added `+12`B (`b_u: 4B + tau_u: 8B`), whereas wire format puts `b_u` (`4`B `f32`) here and `tau_u` (`8`B `f64`) in the calibration/threshold tail |
| `boundary_and_cal_bytes` | `64 + 128 = 192` | `5 × 8 = 40` | **`-152`** | Ledger used nominal `64 + 128 = 192`B; wire format packs the 5 `f64` scalars (`cal_scale`, `cal_shift`, `tau_exist`, `tau_u`, `tau_defer`) in `40`B (`BC1` constants `4` tokens & `0.08` margin are compiled policy constants) |
| `provenance_bytes` | `512` | `40 + 32 = 72` | **`-440`** | Ledger used nominal `512`B; wire format uses `8`B magic (`DV7CAP01`) + `32`B (`8 × u32` header) + `32`B raw SHA-256 trailer = `72`B |
| **Serialized Capsule Total** | **`878,112`** | **`877,512`** | **`-600`** | **`-8 + (-152) + (-440) = -600` bytes exact** |

### Runtime Active Execution Memory Reconciliation
Adding the runtime lookup tables, candidate generator, and activation scratch (`StateAccounting`):
- `open_hash_base_bytes`: `32,768 × (8 + 4) = 393,216` bytes (`(15,343 * 2 + 1).next_power_of_two() = 32,768`)
- `open_hash_rf3_bytes`: `32,768 × (8 + 4) = 393,216` bytes (`(10,465 * 2 + 1).next_power_of_two() = 32,768`)
- `open_hash_rf1_bytes`: `32,768 × (8 + 4) = 393,216` bytes (`(9,315 * 2 + 1).next_power_of_two() = 32,768`)
- `candidate_gen_p6_bytes`: `131,072 + 8,192 + 1,100 × 32 = 174,464` bytes
- `activation_scratch_bytes`: `65,536` bytes
- **Ledger Active Total:** `878,112 + 1,179,648 + 174,464 + 65,536 = 2,297,760` bytes
- **Capsule-Backed Actual Active Total:** `877,512 + 1,179,648 + 174,464 + 65,536 = 2,297,160` bytes (`-600` bytes)

This reconciliation is verified programmatically by `Dv7CapsuleV1::capsule_byte_breakdown()` and asserted in `abi::tests` and `generation::tests`.

---

## 2. Wire-Format Comparison (`DV7CAP01` vs `DVEKGEN1` vs `DVRVGEN2`)

| Property | `DV7CAP01` (`DV VII`) | `DVEKGEN1` (`DV-EK-01`) | `DVRVGEN2` (`DV-RV-01`) |
|---|---|---|---|
| Magic (8B) | `b"DV7CAP01"` | `b"DVEKGEN1"` | `b"DVRVGEN2"` |
| Version / Feature ABI | Implicit v1 | `version=1`, `feature_abi_version=1` | `format_version=2`, `feature_abi_version=2` |
| Provenance | None in file | `origin_tag` + untrusted `parity_verified: u8` | `origin_pipeline: u8`, `origin_tag`, `generation_sha256` (no trusted parity bit serialized) |
| Feature Namespaces | 3 sorted disjoint (`U_base`, `L_RF3`, `L_RF1`) | 1 unsorted (`U_base`, `15,343` keys) | 3 namespaces (`U_base` + optional `L_RF3`, `L_RF1`) + `keys_sorted` flag |
| `w_u` & Biases Precision | `f32` (`w_u`, `b_e`, `b_t`, `b_u`) | `f64` (`w_u`, `bias_e`, `bias_t`, `bias_u`) | `w_u_precision` (`F32` or `F64`) + `f64` biases (`b_e`, `b_t`, `b_u`) |
| Calibration | `cal_scale`, `cal_shift`, `tau_exist` | Full `CalibratedPolicy` (incl. `group_taus`, `group_counts`) | Full `CalibratedPolicy` |
| Boundary Policy | `use_bc1` flag (`BC1`: len >= 4, margin 0.08) | `PairwiseBoundaryCompat` (`BC3`: 7 weights + bias + threshold) | Tagged `BoundaryPolicySpec` (`Bc0`, `Bc1`, `Bc3`) |
| Deferral | `use_deferral` flag + `tau_defer` (`0.40`) | Disabled | Explicit `DeferralPolicy { enabled, tau_defer }` |
| Integrity Trailer | Raw `32`-byte SHA-256 | `64`-byte ASCII lowercase hex SHA-256 | Raw `32`-byte SHA-256 |
| Frozen Artifact Bytes | `877,512` | `552,717` | Variable (lossless for both) |
| Verified File SHA-256 | `4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a` | `875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277` | Computed on serialization |
