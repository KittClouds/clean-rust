# LEARNING GEOMETRY CONTINUITY ATLAS (`Stage C1–C3 · d=16`)

- **C1 Matched Initial Mapping Verification:** max initial diff across representations = `5.55e-17 <= 1e-10`.

| Cell | Arm | Pre-e2 MSE | K=1 | K=4 | K=16 | K=32 |
|---|---|---:|---:|---:|---:|---:|
| C3_stationary_corrupt_p025 | no_forget_stats | 0.0000 | 0.0063 | 0.0188 | 0.0568 | 0.0731 |
| C3_stationary_corrupt_p025 | uniform_forget | 0.0000 | 0.0221 | 0.0621 | 0.1446 | 0.1470 |
| C3_stationary_corrupt_p025 | block_selective_forget | 0.0000 | 0.0068 | 0.0222 | 0.0887 | 0.1334 |
| C3_stationary_corrupt_p025 | reset_on_supersede | 0.0000 | 0.0063 | 0.0188 | 0.0568 | 0.0731 |
| C3_stationary_corrupt_p025 | map_only_H0 | 0.0000 | 0.1114 | 0.5150 | 0.5625 | 0.2572 |
| C3_stationary_corrupt_p025 | raw_replay_exact | 0.0000 | 0.0063 | 0.0188 | 0.0568 | 0.0731 |
| C3_authorized_shift | no_forget_stats | 0.0000 | 1.4175 | 1.1999 | 0.6763 | 0.3457 |
| C3_authorized_shift | uniform_forget | 0.0000 | 1.3748 | 1.0262 | 0.3403 | 0.0947 |
| C3_authorized_shift | block_selective_forget | 0.0000 | 1.4153 | 1.1777 | 0.5265 | 0.1316 |
| C3_authorized_shift | reset_on_supersede | 0.0000 | 0.8654 | 0.4993 | 0.0000 | 0.0000 |
| C3_authorized_shift | map_only_H0 | 0.0000 | 1.3235 | 0.7586 | 0.0000 | 0.0000 |
| C3_authorized_shift | raw_replay_exact | 0.0000 | 1.4175 | 1.1999 | 0.6763 | 0.3457 |
| C3_unannounced_shift | no_forget_stats | 0.0000 | 1.4175 | 1.1999 | 0.6763 | 0.3457 |
| C3_unannounced_shift | uniform_forget | 0.0000 | 1.3748 | 1.0262 | 0.3403 | 0.0947 |
| C3_unannounced_shift | block_selective_forget | 0.0000 | 1.4153 | 1.1777 | 0.5265 | 0.1316 |
| C3_unannounced_shift | reset_on_supersede | 0.0000 | 1.4175 | 1.1999 | 0.6763 | 0.3457 |
| C3_unannounced_shift | map_only_H0 | 0.0000 | 1.3235 | 0.7586 | 0.0000 | 0.0000 |
| C3_unannounced_shift | raw_replay_exact | 0.0000 | 1.4175 | 1.1999 | 0.6763 | 0.3457 |
| C3_rotated_correlated_shift | no_forget_stats | 0.0000 | 1.4254 | 1.1934 | 0.7032 | 0.3911 |
| C3_rotated_correlated_shift | uniform_forget | 0.0000 | 1.4124 | 1.0797 | 0.4122 | 0.1359 |
| C3_rotated_correlated_shift | block_selective_forget | 23794.2907 | 219.0485 | 169.9243 | 208.8853 | 32935.3557 |
| C3_rotated_correlated_shift | reset_on_supersede | 0.0000 | 1.4254 | 1.1934 | 0.7032 | 0.3911 |
| C3_rotated_correlated_shift | map_only_H0 | 0.0000 | 1.3231 | 0.7584 | 0.0000 | 0.0000 |
| C3_rotated_correlated_shift | raw_replay_exact | 0.0000 | 1.4254 | 1.1934 | 0.7032 | 0.3911 |
