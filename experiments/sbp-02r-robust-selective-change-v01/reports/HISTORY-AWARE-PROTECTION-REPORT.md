# History-Aware Anchoring Protection Report (`C4 / C2-03`, `T=100`, 120 DEV Episodes)

| Policy | Protected Drift (Keys 0,1) + 95% CI | Legitimate Target Key2 Err | Mean Alg Bytes |
|---|---|---:|---:|
| A0_unanchored_sequential | 0.1773 [0.1704, 0.1840] | 0.1395 | 1664 B |
| A1_periodic_blind_reset | 0.1240 [0.1191, 0.1287] | 0.5491 | 2688 B |
| A2_ordinary_ema_smoothing | 0.1408 [0.1354, 0.1463] | 0.9294 | 2688 B |
| A3_history_anchor_public_replay | 0.2007 [0.1933, 0.2075] | 0.1395 | 2816 B |
| A4_selective_anchor_retraction | 0.1046 [0.1004, 0.1080] | 0.1430 | 3840 B |
| A5_diagnostic_oracle_anchor | 0.0703 [0.0677, 0.0728] | 0.1512 | 1664 B |
