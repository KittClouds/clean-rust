# Counterexample Ledger (`Section 14`: `CE4-01` through `CE4-15`)

All 15 required counterexamples from Section 14 verified cleanly across Stages A–D:

| # | Counterexample (Section 14) | Source Stage / Fixture | Observed Metric / Evidence | Failure Category |
|---:|---|---|---|---|
| 1 | Dense storage beats sparse under severe capacity starvation | Stage A `W2_zipf 1,024 B` | `A4_dense_int8_lowrank` (`800 B`) `cat_acc = 0.5996` vs `A1_sparse_LRU` `0.4154` (Uniform `1,024 B`: `0.3517` vs `0.2000`) | Capacity starvation |
| 2 | Sparse beats dense when exact capacity becomes sufficient | Stage A `W1_uniform 4,096 B` | `A1_sparse_LRU` (`3,280 B`) `0.9958` (`cont_err = 0.0057`) vs `A3_dense_delta` `0.6071` (`0.7790`) | Representational fidelity |
| 3 | Stronger dense-dual erases apparent hybrid advantage | Stage A `W2_zipf_k28 4,096 B` | `A5_dense_dual_solver` (`3,376 B` pers, `7,472 B` peak -> `0.9242` acc) beats both `A6_hybrid_25_75` (`0.7856`) and `A7_hybrid_50_50` (`0.8081`) | Comparator strength / temp memory |
| 4 | Grouped invalidation summary beats fixed individual tracking | Stage B `N=128, b/N=0.25, p=0.05` | `GroupOR` (`12 B`) recovers `0.8614` valid-old (`Bloom: 0.6777`) vs `FixedSlots` `0.2514` at `0.0000` stale | Sparsity / grouped structure |
| 5 | Grouped invalidation loses advantage under high saturation | Stage B `N=128, b/N=0.25, p=0.50` | `GroupOR` drops to `0.1196 < FixedSlots 0.2501` (`Bloom: 0.1046`), failing gate (`>= p* = 0.37004`) | Saturation crossover |
| 6 | Sparse invalidation list overflows allocated byte budget | Stage B `N=128, b/N=0.25, 12 B` | `sparse_list_eq_bytes` overflow hits `0.74` at `p=0.05` and `1.00` (`0.0000` recovery) at `p >= 0.20` | Finite list overflow -> safe unknown |
| 7 | Premature summary reset resurrects obsolete association | Stage C `M1/M2` / Stage B D3 reset | Dropping/resetting fence (`Abl_4`/ungated flush) causes stale backing `v1` return (`M1: 0.4000`, `M2: 0.2667` stale) | Premature invalidation reset |
| 8 | Identity aliasing bypasses otherwise correct invalidation filter | Stage B `noisy_id_on_compressed` (`N=32`) | Cross-group alias pair (`rho=0.95`, `sigma_id=0.24`) drops ID match `0.9130` -> injects **`0.0109`** stale return despite sound filter | Identity uncertainty |
| 9 | Version-aware yet lossy migration causes payload corruption | Stage C `11_lossy_backing_flush` | `M3_version_write_through` (`0.0` stale) & `Abl_3` suffer `lossy_corrupt = 1.0000` when flush skips `recon_tol` check | Missing quality precondition |
| 10 | Accurate payload migration retaining obsolete authority | Stage C `04_delayed_pkt` & `15_TOCTOU` | `Abl_2_no_version_precond` migrates clean payload while exposing obsolete `v1` (`stale_any = 0.2000` overall / `1.0` on races) | Missing version authority |
| 11 | Valid authority migration attaching payload to wrong identity | Stage C `09_reassign` & `10_alias` | `Abl_1_no_identity_precond` suffers `wrong_id = 0.1333` overall (`1.0000` on reassignment & alias scenarios) | Missing identity precondition |
| 12 | Eviction of both payload and authority metadata | Stage B `D3` / Stage B `cap < N` | When metadata & cache slots both evicted, optimistic return gives `0.50` stale (`cap=0`), sound gives `0.00` valid `v1` coverage | Information lower bound |
| 13 | Old anchor protecting a legitimately superseded association | Stage D `CE13` fixture | Unretracted old anchor pulls validly updated `v0_new` back toward stale `v0_old` (`err = 0.0 -> 1.5256`) | Anchor staleness |
| 14 | Anchor mechanism improving drift by displacing essential content | Stage D `D4_int8_2048B` | Cutting protected drift `0.1758 -> 0.1037` inside strict `2,048 B` consumes `384 B` (`2` slots), cutting `aux_content_retention` `1.00 -> 0.00` | Zero-sum memory displacement |
| 15 | Simple fixed representation matching/dominating elaborate hybrid | Stage A `W1_4096 B` & `W3_16384 B` | At `4,096 B` (`W1`), simple `A1_sparse_LRU` (`0.9958`, `cont=0.0057`) beats both `A6_hybrid_25_75` (`0.8337`) and `A7_hybrid_50_50` (`0.9708`, `0.1834`) | Fixed-budget simplicity |
