# NEGATIVE DATA LEDGER (`SBP-14 · FIREFLY XVI`)

- **N-01 (`Stage D2 Selective Renewal Net Value`):** Under 16 active tasks followed by mixed novelty (`d=8`), `selective_renewal` net advantage vs `native` was `-0.001196` (`95% CI [-0.020072, +0.017681]`), failing `Gate_D_Renewal_Net_Value` honestly while `Gate_D_Exact_Retraction` passed (`max_fp64=4.88e-15`).
- **N-02 (`Stage C2 Base Readout`):** Fixed 8-dim readout cannot express orthogonal `extra_span` targets (`base_ridge MSE = 1.16931`, `qual = 0.0000`).
- **N-03 (`Stage C2/C3 1-Pass Online Neural Branch vs Full-Dict Ridge`):** `full_dict_ridge` solves `C2`/`C3` to `0.000000` MSE (`2,560 B`), whereas 1-pass `128`-step neural `trainable_residual_branch` reaches `0.774197` (`C2`, `4,608 B`) and `trainable_shared_trunk` degrades `A` (`d_old_A=0.00046`).
- **N-04 (`Stage C5 Information Blindness`):** Zero-signal coupled twins remain at `BA = 0.5000` regardless of optimizer or readout.
- **N-05 (`Stage D3 Capacity Denial`):** Uncompacted `packed_bank` (`3,700 B / 4,096 B`) cannot admit a 6th context without compaction or lawful retirement.
- **N-06 (`Stage E3/E4 Caching Overhead`):** Standard `lru`/`lfu` caching incurs excess hot rent on uniform/round-robin workloads compared to selective opportunity admission (`E4 lru = 0.34511` vs `controller = 0.32329`).
