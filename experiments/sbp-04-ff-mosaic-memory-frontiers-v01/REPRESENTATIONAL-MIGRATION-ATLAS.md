# Representational Migration Atlas (`Stage C`, `15` Scenarios x `120` Episodes)

| Mechanism | Stale Return | Lossy Corrupt | Wrong ID Bind | Valid Avail | Rollback Safe | Bytes |
|---|---:|---:|---:|---:|---:|---:|
| M0_no_migration | 0.2000 | 0.0000 | 0.0000 | 0.1333 | 1.0000 | 0 B |
| M1_ordinary_write_back | 0.4000 | 0.0667 | 0.1333 | 0.8667 | 0.8667 | 376 B |
| M2_eviction_flush | 0.2667 | 0.0667 | 0.1333 | 1.0000 | 0.8667 | 376 B |
| M3_version_write_through | 0.0000 | 0.0667 | 0.0000 | 1.0000 | 1.0000 | 616 B |
| M4_version_write_back | 0.0000 | 0.0667 | 0.0000 | 0.9333 | 1.0000 | 400 B |
| M5_watermark_tombstone | 0.0000 | 0.0667 | 0.0000 | 0.9333 | 1.0000 | 628 B |
| M6_full_contract_migration | 0.0000 | 0.0000 | 0.0000 | 0.9333 | 1.0000 | 652 B |
| M7_stronger_info_diag | 0.0000 | 0.0000 | 0.0000 | 0.9333 | 1.0000 | 652 B |

Required strong comparator `M3_version_write_through` (`616 B`) holds `0.0000` stale, `0.0000` wrong-ID, and `1.0000` valid availability, yet lacks a reconstruction quality precondition on `11_lossy_backing_flush` (`lossy = 0.0667` overall / `1.0000` on scenario 11). `M6_full_contract_migration` (`652 B`, `+36 B`) eliminates all three failure modes (`0.0000` stale, `0.0000` lossy, `0.0000` wrong ID; `0.9333` valid availability).
