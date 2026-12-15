# RECOVERY-REDUNDANCY-FRONTIER · FIREFLY XI (`SBP-09 Stage E4`)

Complete overhead accounting at `K=4, p=0.10` (`480` episodes/control). No free oracle repair; stale replicas blocked from restoring invalidated authority.

| Control | Total B | Overhead B | Recovery Cov | Silent Corrupt | Detected Unknown | Stale Resurrect | Prot Exposure | Latency |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `no_recovery_shared` | 128 | 0 | 0.9250 | 0.0750 | 0.0000 | 0 | 0.0750 | 0.000 |
| `duplicated_no_checksum` | 512 | 384 | 0.9750 | 0.0250 | 0.0000 | 10 | 0.1000 | 0.100 |
| `dup_stale_replica_bug` | 512 | 384 | 0.9771 | 0.0229 | 0.0000 | 11 | 0.0833 | 0.083 |
| `checksum_detect_only` | 144 | 16 | 0.8979 | 0.0000 | 0.1021 | 0 | 0.1021 | 0.000 |
| `fixed_tmr_3copies_versioned` | 432 | 304 | 0.9812 | 0.0000 | 0.0187 | 0 | 0.1042 | 0.208 |
| `trusted_ref_restore_monotone` | 288 | 160 | 0.9729 | 0.0000 | 0.0271 | 0 | 0.1104 | 0.221 |
| `independent_protected_anchors` | 208 | 80 | 0.9083 | 0.0000 | 0.0917 | 0 | 0.0917 | 0.092 |
