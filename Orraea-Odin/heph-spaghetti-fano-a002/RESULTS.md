# `HEPH-SPAGHETTI-FANO-A002` · Reinforced 6-Seed Geometry Crucible

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `heph-spaghetti-fano-a002`
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`
- **Scale & Verification:** `6` Seeds × `4` Reinforcements × `2` Noise × `8` Habitats (`H0..H7`) = **`384` cells × `4,096` episodes = `1,572,864` episodes (`201.3M` ticks)** in **`791.4 ms`** wall on RTX 3080 · **`0 / 4,096` GPU↔CPU parity mismatches** · **`0` Vulkan validation errors** · dual-run bit-exact `final_root = 0x71e3a8cf30b03bbb` · `SF2_ORACLE_OK=True`.

## Seed vs. Best Reinforced Head-to-Head

| Seed | Raw All-14 | Raw Weak Spot | Best Upgrade | Reinforced All-14 | Gain | Clean-7 | Noisy-20 | `H4` | `H6` | `H7` | Hops/ep |
|---|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`S1_RING_7`** | `86.38%` | `H4=81.6, H6=85.7` | **`R1_WIRE_PATCH` (Chordal Ring)** | **`87.96%`** | **`+1.58 pp`** | **`90.87%`** | **`85.05%`** | **`88.7%`** | `89.1%` | `89.1%` | `1,408` |
| **`S3_SERPENT_7`** | `85.98%` | `H6=87.2, n20=82.5` | **`R1_WIRE_PATCH` (Chrono-Serpent)** | **`87.28%`** | **`+1.29 pp`** | `90.56%` | `83.99%` | `85.9%` | **`89.8%`** | `89.6%` | `2,944` |
| **`S4_CHAIN_7`** | `85.39%` | `H4=72.7` (-14 pp!) | **`R3_FULL_REINF` (Feedback Chain)** | **`87.17%`** | **`+1.78 pp`** | `90.31%` | `84.03%` | **`90.8%`** | `85.1%` | `88.4%` | **`1,024`** |
| **`S2_FANO_BI28`** | `86.05%` | `H4=81.5` | **`R2_ORG+FUSE+TR`** | **`86.76%`** | **`+0.70 pp`** | `90.32%` | `83.19%` | `86.7%` | `88.6%` | **`90.3%`** | `3,584` |
| `S5_BUS_K7` | `86.57%` | `5,376` hops | `R1_WIRE_PATCH` (Pruned Bus) | `86.57%` | `+0.00 pp` | `90.23%` | `82.91%` | `85.7%` | `89.5%` | `89.8%` | `3,456` (`-36%`) |
| `S0_STAR_HUB` | `86.54%` | `H7=87.6` | `R0_RAW_SEED` (rim diluted hub) | `86.54%` | `+0.00 pp` | `89.80%` | `83.28%` | `85.0%` | `88.0%` | `87.6%` | `1,536` |
