# SCIENTIST-HANDOFF · FIREFLY XI (`SBP-09 · The Common Substrate`)

**Campaign:** `sbp-09-common-substrate-v01` | **Program:** FIREFLY (`Camp IV`) | **Qualification:** `HOLD` | **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH`

## Executive Summary

SBP-09 mapped the boundary conditions of *computational tissue* — multiple logical responsibilities sharing a common representation substrate — under CPU-only constraints, full all-in byte accounting (state, metadata, codebooks, operators, scratch, and recovery checksums), and an immutable `PublicSubObs` ABI (`12/12` forbidden fields blocked). All historical Camp III/X seams (`Stage 0A/0B/0C`) were closed cleanly without modifying `SBP-00..SBP-08`.

## Core Scientific Conclusions

1. **Compatibility Without Architectural Mystique:** Across Stage `0A` (`T=1..500`, `D5` schema-aware unified interpreter), Stage `C` (`1824 B == 1824 B`, `diff = +0.0000`), and Stage `F` (`544 B == 544 B`, `diff = +0.0000`), the **FSP (`Factorized Shared-Private`)** candidate ties an equivalently factorized **`compact_unified`** representation on utility, safety, and footprint — demonstrating valid coexistence, **not** architectural superiority.
2. **Where Real All-In Economy Holds:** Retaining a single scoped, checksummed common factor alongside compact private residuals saves **`36.67%` persistent memory** in Stage `C` (`1824 B` vs `2880 B` duplicated cache at `4 KiB`, clearing the `>= 20%` gate) and **`39.29%`** in Stage `F` (`544 B` vs `896 B`), while keeping `0` known-stale commits and `0.0000` protected errors (versus `682` known-stale & `0.1283` protected errors for unscoped shared records).
3. **Read/Write Asymmetry & Interference Walls (`XI-S3`):** Exact reading at `m/d=2.0` (`1.0000` sparse exact) does not permit arbitrary independent writing (`Residual=0.5945, Prot Leak=0.4780`); rare low-energy axes inflate write norm (`20.0000`); and unisolated linear superposition collapses under dense occupancy (`0.0483` joint at `8 KiB` in Stage C, `417.20` peak protected exposure by `T=500`, and `-0.0450` on conflicting Stage F).
4. **Shared Authority & Blast Radius (`Stages D & E`):** Mutable sharing requires `(entity, gen, scope)` versioned atomic checks plus copy-on-write divergence guards (`0` rollback resurrections, `0` silent canonical mutations); shared-copy corruption shifts tail variance from `K p(1-p)` to `K^2 p(1-p)` (`1.692 -> 12.996` at `K=8, p=0.3`), mitigated cleanly to `0.0000` silent corruption using `16-160 B` CRC+monotone reference guards.
5. **Corrected Exploratory Spectral Boundary (`Stage 0C & F5`):** Binary diagonal flattenings verify `rank=2 => log2(rank)=1.0`, cached realizations properly bill initial shared tensor prices in `H_target <= H_init + H_wire` (`3.0 <= 2.0 + 2.0` over `R` & `F2`), and dynamic conflicting/unseen worlds cleanly return `SPECTRAL_PRICE_NOT_ESTABLISHED`.
