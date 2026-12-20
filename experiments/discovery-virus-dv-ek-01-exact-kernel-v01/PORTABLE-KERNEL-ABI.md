# Portable Kernel ABI & Generation Contract (`PORTABLE-KERNEL-ABI.md`)

- **Binary Format ID:** `DVEKGEN1` (`version = 1`, `feature_abi_version = 1`)
- **Integrity Verification:** Little-endian payload + trailing 64-byte ASCII lowercase SHA-256 checksum verified fail-closed in `PortableRecognitionGenerationV1::deserialize_bytes`.
- **Frozen K3 Reference SHA-256:** `875f8916534eafac027e06913b4e0ab815d993f0b8fbd97190c40234f99d6277` (`15343` features, `base_vocab_len = 1100`)

## 1. Exact Structural Fields (`PortableRecognitionGenerationV1`)

1. Header & Provenance: `version: u32`, `feature_abi_version: u32`, `origin_tag: String`, `parity_verified: bool`, `base_vocab_len: u32`, `lane_mask_bits: u16`, `ext_cfg_flags: u8`.
2. Feature Inventory & Split Weights (`0..N`):
   - `keys[fid]: u64` (exact 64-bit feature key; never merged or truncated)
   - `w_e[fid]: f32` (hot admission channel `0`, 4 bytes/feature for tight L1/L2 cache line packing)
   - `w_t[fid]: [f32; 4]` (cold conditional type channels `1..4`)
   - `w_u[fid]: f64` (cold 6th-channel `U4` ontology support weights)
3. Bias, Calibration & Boundary Policy:
   - `bias_e`, `bias_t[4]`, `bias_u`, `tau_u`
   - `CalibratedPolicy` (`scale`, `shift`, `tau_exist`, `tau_type`, `min_feature_support_ratio`, `group_taus[4]`, `group_counts[4]`)
   - `PairwiseBoundaryCompat` (`w_pair[7]`, `bias`, `suppress_threshold`)

## 2. Explicit Intake Rule for Future `DV VII` Composed Generations

- Any future `DV VII` composed generation is accepted ONLY through `PortableRecognitionGenerationV1::deserialize_bytes` with explicit `feature_abi_version == 1` validation and SHA-256 verification.
- `parity_verified` MUST remain `false` on any newly ingested `DV VII` generation until independent semantic parity (`EK4`) passes directly on that `DV VII` artifact. **Exact kernel execution never implies unverified semantic parity transfer across model generations.**
