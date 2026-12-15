# Counterexample Ledger (`SBP-05` — All 20 Section 15 Cases)

| ID | Regime / Failure Mode | Verified Empirical / Structural Result |
|---|---|---|
| `CE1` | Controller Overhead Tax on Stationary | `W01_stationary_uniform` (`B=4096`): `C03 ARC (256B)` `L_T=12.47` vs `C02 Fixed` `L_T=10.94`. |
| `CE2` | Adaptive Shift Lag vs Clairvoyant | `W05_abrupt_zipf_to_scan`: `C08` `L_T=20.55` vs `C10 Clairvoyant` `L_T=11.51`. |
| `CE3` | Naive Instant Switch Thrashing (H < H*) | `W07_oscillating_fast_H10` (`T=1000`): `C05` switches `199.0`x (`L_T=937.08`) vs `C08` `10.1`x (`L_T=220.73`). |
| `CE4` | Peak Working Cap Exclusion (`1x` Cap) | `CFG_7_DENSE_DUAL_GROUP_OR` requires `6,800 B` peak (`2,704 B` persistent); strictly excluded at `1x B <= 4,096 B` (`0` cap breaches). |
| `CE5` | ABA Version/Epoch Reuse | `Abl_7_no_epoch_aba` suffers `aba_err_rate = 0.0111` vs `M6 = 0.0000`. |
| `CE6` | Heuristic Candidate Shrinking Breaks Safety | Stage A (`N=32, sigma=0.16`): `A05_adaptive_shrinking_heur` `stale = 0.0002` vs `A04 = 0.0001`. |
| `CE7` | Safeguard Ablations (`Abl_4/5/6`) Separated in Stage B | `Abl_4 no_inval_fence` stale=`0.0111`, `Abl_5 no_source_retire` stale=`0.0444`, `Abl_6 no_prot_check` prot_viol=`0.0222` (all `0.0000` in `M6`). |
| `CE8` | Interrupted Rollback Drops Concurrent Inval | `Abl_3_no_rollback_fence`: `rollback_ok = 0.7778` vs `M6 = 1.0000`. |
| `CE9` | Un-Gated Lossy Write-Back (`M4` vs `M4q`) | `M4_version_writeback` (`400 B`) suffers `corrupt_rate = 0.0444` vs `M4q_quality_writeback` (`448 B`) `corrupt_rate = 0.0000`. |
| `CE10` | Point-ID Alias Stale Leak | Deterministic fixture `cross_group_point_stale = True`, Stage A `A00` stale = `0.0003`. |
| `CE11` | Optimistic `groupOR -> exact` State Collapse Violation | `op1b_groupOR_to_exact_UNSOUND_optimistic`: passes only `4/256` states (`2^4 - 1 = 15` states collapsed). |
| `CE12` | Naive Sparse Overflow Truncation | `op6b_sparse_overflow_UNSOUND_truncate`: passes `37/256` vs conservative `256/256`. |
| `CE13` | Un-Revoked Anchor Conflict Against Valid Revision | `D5_revoked_anchor_reissue`: legacy `AN3` un-revoked conflict = `1.4500` vs version-revoked `AN4 = 0.0000`. |
| `CE14` | GroupOR Monotone Cumulative Saturation (`T=500`) | `A04_calibrated_cand_groupor` final saturation rises `0.5257` (`T=100`) -> `0.6536` (`T=500`). |
| `CE15` | Asymmetric Oscillating Regime (`W08`) | `W08_oscillating_asym` (`B=4096`): `C05 Naive = 27.12` vs `C08 = 27.31`. |
| `CE16` | Unretired Source Partition Stale Serve | `S6_retired_source_probe` / `Abl_5_no_source_retire`: nonzero `stale_rate` when source partition stays readable. |
| `CE17` | Bloom Saturation Without Fallback | `op7_bloom_saturated_to_exact_conservative`: maintains `256/256` invariant via saturated fallback vs false negatives upon naive resize. |
| `CE18` | Unavailable Feedback Blocks Online Threshold Adaptation | When `feedback == 'unavailable'`, `A04` freezes conservative `DEV` cosine threshold cleanly with zero oracle feedback. |
| `CE19` | Direct Snapshot Beats Task-Weighted SVD at Matched Bytes | `B=2,048 B`, `k=2`: `AN4_direct_prot_snapshots` (`320 B`, drift `0.0000`, aux `0.6250`) dominates `AN3_task_weighted_svd_r4` (`1,088 B`, drift `0.0000`, aux `0.3750`). |
| `CE20` | Weighted Anchor Compression Hurts Orthogonal Unseen Directions | `D3_novel_unseen_dir`: `AN3` novel error = `0.4950` vs `AN5/AN4 = 0.0468`. |
