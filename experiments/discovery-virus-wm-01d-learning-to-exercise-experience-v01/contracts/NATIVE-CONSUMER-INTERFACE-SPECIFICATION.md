# Native Consumer Interface Specification (`DV-WM-01D`)

## 1. Immutable Research Generation Container (`.wm01dgen`)
- **Path:** `D:\Kinetic-Kammi\Research-Banks\DV-WM-01D\generations\wm01d_cand.wm01dgen` (`5,479` bytes)
- **Header:** Magic `WM1D` (`4B`) | `format_version = 1` (`u32 LE`) | `payload_len` (`u32 LE`) | `payload` | `sha256(payload)` (`32B`)
- **Bound Identity:** `policy_id = "wm01d.phase_d_learned_exercise_v1"`, `parent_generation_id = "DVRVGEN2"`, `parent_generation_sha256 = "91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb"`, `feature_schema_id = "wm01d.features.base34_sit20_pair22/v1"`.
- **Inner Payload SHA-256:** `97a28ff03dde5eab661f5503360ff095025bb851d183fb748e58c99034c09f33` (file SHA-256: `6cf6247936c94b3ab99a0b8d2aba0c44a5bcdfd5703699d3284ae149ee15fcc4`).

## 2. Lifecycle State Machine (`Wm01dGenerationManager`)
`Unloaded -> Located -> Validated -> Bound -> ActiveResearchOnly <-> DisabledFrozenParity | Retired -> Released`.
- **Fail-Closed Checks:** Bad magic, SHA-256 mismatch, non-finite (`NaN`/`Inf`) weights, `rank > 16`, mismatched `parent_generation_sha256`, or `is_production_consumer == true` reject execution cleanly.
- **Disabled Parity:** `mgr.active_if_enabled()` returns `None` when disabled, yielding bit-exact frozen `DVRVGEN2` output.

## 3. Closed-Loop Evaluator (`wm01d_d4_d5::evaluate_doc_closed_loop`)
- **Offline mode (`ExecutionMode::OfflineSymmetric`):** Symmetric candidate witness writes + `evaluate_regime_hook(Rg3)` + configurable `(use_l1_rel, use_l2_compat, use_l3_recruit, l4_mode)`.
- **Strict causal mode (`ExecutionMode::CausalPrefixOnly`):** Interleaved sequential `0..M` stream (`read c_i -> write c_i`) with online prefix-only regime telemetry (`0` future leakage verified on `163/163` `DA-CAL` docs).
- **Zero-evidence contract:** `mask_zero_evidence == true` or empty `override_edges = Some(&[])` short-circuits directly to `c.frozen_disposition` (`0` diffs).
