# `HEPH-SPAGHETTI-FANO-A001` (Tile #108) · Exploratory Geometry & Pantheon Layout Wall-Test

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `heph-spaghetti-fano-a001`
- **Classification:** Exploratory geometry & multi-organ layout sweep (`proposed` / `HOLD` / `ai_only_self_audit`)
- **Scale & Verification:** `8` Geometries × `6` Organ Loadouts × `2` Routing Modes × `2` Noise × `8` Habitats (`H0..H7`) = **`1,536` cells × `2,048` episodes = `3,145,728` episodes (`402.7M` ticks)** in **`1,702.8 ms`** wall on `NVIDIA GeForce RTX 3080` · **`0 / 4,096` GPU↔CPU parity mismatches** · **`0` Vulkan validation errors** · dual-run bit-exact `final_root = 0x55787ceb3267a994` · `SPAGHETTI_ORACLE_OK=True`.

## 1. What Stuck to the Wall (Top Layouts, All-14 = 7 Non-Noise Habitats × Clean/Noisy20)

| Rank | Geometry | Loadout | Routing | All-14 | Clean-7 | Noisy-7 | `H3` | `H4` | `H6` | `H7` | Ops/ep | Hops/ep |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **1** | **`G2_STAR_HUB`** | `P5_FULL_SOUP` | `M1_QUORUM` | **`86.57%`** | `89.76%` | `83.39%` | `91.4%` | `84.9%` | `88.0%` | `87.4%` | `9,133` | `1,536` |
| **2** | **`G7_BUS_K7`** | `P5_FULL_SOUP` | `M1_QUORUM` | `86.56%` | **`90.13%`** | `82.98%` | `91.4%` | **`86.8%`** | `89.4%` | `88.8%` | `9,061` | `5,376` |
| **3** | **`G1_RING_7`** | `P5_FULL_SOUP` | `M1_QUORUM` | `86.39%` | `89.26%` | **`83.53%`** | **`92.2%`** | `81.6%` | `85.7%` | `89.7%` | `10,037` | **`896`** |
| **5** | **`G4_FANO_BI28`** | `P5_FULL_SOUP` | `M1_QUORUM` | `86.09%` | `89.40%` | `82.79%` | `92.0%` | `81.7%` | **`89.5%`** | `89.3%` | `9,451` | `3,584` |
| **6** | **`G6_SERPENT_7`** | `P5_FULL_SOUP` | `M1_QUORUM` | `86.03%` | `89.50%` | `82.55%` | `92.2%` | `83.9%` | `87.3%` | **`89.9%`** | `9,568` | `1,792` |
| **9** | `G0_CHAIN_7` | `P5_FULL_SOUP` | `M1_QUORUM` | `85.43%` | `88.12%` | `82.74%` | `92.1%` | `72.8%` | `86.3%` | `89.7%` | `12,407` | `768` |
| **10** | `G3_FANO_CYC` | `P5_FULL_SOUP` | `M1_QUORUM` | `85.26%` | `88.70%` | `81.82%` | `92.0%` | `79.5%` | `88.2%` | `88.3%` | `9,717` | `1,792` |

## 2. Key Takeaways
- **Heterogeneity (`P5_FULL_SOUP`: 7 distinct Pantheon organs on 7 nodes) crushed every 1–2 organ loadout (`85.86%` mean vs `54.3%–70.4%`)** and beat single-mind `heph-mahoraga-a003` (`85.96%`) on All-14 (`86.57%`) and Noisy-7 (`83.53%` vs `82.34%`), at `~3.6×` higher total ops (`~9,133` vs `2,490` ops/ep across 7 parallel nodes).
- **`G2_STAR_HUB` (`1,536` hops) tied complete `K_7` (`5,376` hops) at `3.5×` fewer wire hops**, and **`G1_RING_7` (`896` hops, `6×` fewer than `K_7`)** took #1 under 20% noise (`83.53%`).
- **Acyclic `G0_CHAIN_7` exposed a layout trap:** placing `Palindromia+CBWA` at tail node `6` with no return edge starved `H4` (`72.8%` vs `86.8%` on `K_7`).
