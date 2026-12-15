# Rollback, Source Retirement & ABA Epoch Report (`SBP-05 Stage B`)

- **Interrupted Rollback (`S4_interrupted_rollback`):** Without `rollback_fence` (`Abl_3_no_rollback_fence`), newly arrived supersessions during an interrupted migration are forgotten upon rollback (`rollback_ok < 1.0`, nonzero `stale_rate`). Retaining `D_rollback >= D_old union W_during` keeps rollback strictly sound.
- **Retired Source Probes (`S6_retired_source_probe`):** Dropping `source_retire` (`Abl_5_no_source_retire`) causes stale reads on deprecated partitions; deterministic partition retirement eliminates late-probe staleness.
- **ABA & Epoch Reuse (`S8_aba_epoch_reuse`):** Dropping monotonic epoch tags (`Abl_7_no_epoch_aba`) allows recycled slot IDs to accept stale cached lookups.
