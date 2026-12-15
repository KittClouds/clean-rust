# COMPLETE RESOURCE FRONTIER (`SBP-14 · FIREFLY XVI`)

- **Host Constraints:** CPU-only (`CUDA_VISIBLE_DEVICES=-1`), `2` threads, serialized execution, `Min Host Avail = 6247.4 MiB >= 2048 MiB`, `Monitor Breaches = 0`, EVAL elapsed `155.908s <= 7200s`.

## Physical Arena Footprint Comparison
- **Stage B Optimizer State (`d=16`):** `fp64_resident` `264 B`, `fp32_dormant` `136 B`, `block8_quant_dormant` `64 B` (`75.8%` reduction), `cold_reload` `528 B` I/O.
- **Stage C Acquisition (`d=8`):** `supplied_rule` `160 B`, `base_ridge` `768 B`, `full_dict_ridge` `2560 B`, `trainable_residual_branch` `4608 B`.
- **Stage D3 Continuity Budget (`4096 B`):** `5 x 708 B + 160 B = 3700 B` (`packed_bank` misses 6th context), `packed_with_map_compact` admits 6th (`3796 B`), `lawful_retire` admits 6th (`3700 B`).
- **Stage E Hot Arena (`512 B / 1024 B`):** `7 x 64 B + 16 B = 464 B <= 512 B`; `E2` peak hot persist across arms `464 B`, `violations = 0`.
