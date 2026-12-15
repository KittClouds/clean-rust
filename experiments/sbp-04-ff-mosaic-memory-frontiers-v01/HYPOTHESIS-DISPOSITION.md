# Hypothesis Disposition (`M1` through `M5`)

| Hypothesis | Verdict | Quantitative Evidence | Caveats & Falsifiers |
|---|---|---|---|
| `M1` (`H06`) Representational complementarity | **SUPPORTED (REGIME-INDEXED ACROSS ALL-IN CAPS)** | Rank order shifts systematically: `A4_int8_lowrank` (`1,024 B`), `A6_hybrid_25_75` (`2,048 B`), `A5_dense_dual` (`4,096 B` under `W2 K=28`/`W3`), `sparse` & `hybrid_50_50` (`4,096–16,384 B`) | `A5` weakens hybrid at `4,096 B` (`0.9242 > 0.8081`) when persistent-only budgeted, yet requires `6,800–7,472 B` peak scratch |
| `M2` (`H12`) Conservative authority compression | **SUPPORTED (`p < p*` & CLUSTERED, AT ZERO STALE UNDER CLEAN ID)** | `GroupOR` (`12 B`) gains `+0.610` at `p=0.05` & `+0.256` at `p=0.20` (`N=128`), `+0.694` clustered at `p=0.50` | Reverses above `p* = 0.37004` (`0.1196 < 0.2501` at `p=0.50`); noisy identity aliases break soundness (`0.0109` stale at `sigma=0.24`) |
| `M3` Migration integrity | **SUPPORTED (`+36 B` OVER `M3 616 B`)** | `M6_full_contract_migration` (`652 B`) gets `0.0000` stale / `0.0000` lossy / `0.0000` wrong-ID vs `M1` (`0.4000` stale) and `M3` (`0.0667` lossy) | Does not need 4 physical modules; trades `0.9333` vs `1.0000` avail when refusing blind lossy flush |
| `M4` Economical anchoring | **PARTIALLY SUPPORTED (`int8` WORKS / LOW-RANK FAILS)** | `D4_int8_2048B` cuts drift `0.1758 -> 0.1037` (`-41.0%`) inside `2,048 B` (`legit_tgt2 = 0.1400`) | Displaces `2` auxiliary content slots (`aux_ret: 1.0 -> 0.0`); `D5_lowrank4` degrades drift (`0.2167`); stale anchor fights new writes (`CE #13`) |
| `M5` Adaptive allocation | **RESERVED / UNEXECUTED** | Explicitly excluded from SBP-04 authorization | Future separate owner-approved expedition |
