# Population Dependency and Duplication Audit

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Strict Partitioning & Non-Duplication Census

| Population Split | Episodes / Pairs | Unique Rules / Geometries | Purpose & Firewall Rule |
| :--- | :--- | :--- | :--- |
| `Pop A · ALIGN_FIT` | `629` (`432 K + 197 G1`) | `108` `TRAIN` rules (`40` overlaps excluded vs Check; `88` vs `DEV_CONFIRM`; `58` vs `DEV_PREFLIGHT`; `49` vs `DEV_TUNE`) | Exclusive calibration corpus for `G02..G08, G12`. Never used for evaluation. |
| `Pop A · ALIGN_CHECK` | `120` (`108 K + 12 G1`) | `27` disjoint `TRAIN` rules (`0` overlap with `ALIGN_FIT`) | Held-out coordinate & matrix-residual validation prior to Pop B/C evaluation. |
| `Pop B · III-T0 Pairs` | `216` directed pairs (`54` x `4` cohorts) | `27` undirected dyads (`PK_Compat`, `PK_Incompat`, `PG_Compat`, `PG_Incompat`) + `PG_Incompat_Novel` (`300` disagree queries across `28` fresh novel `G1` pairs) | Causal donor-vs-recipient directional specificity (`disagree` mask). `0` rule or geometry overlap with `Pop A`. |
| `Pop C · Fresh K` | `216` episodes (`3,456` queries) | `27` `DEV_TUNE` rules | Native `K` transport benchmark (`108` paired `ckey` / `27` rule clusters). |
| `Pop C · Fresh G_Novel` | `89` episodes (`1,424` queries) | `89` distinct `G1` geometries across `26` orig / `26` trans `DEV_TUNE` rules (`147 DEV_CONFIRM`, `69 DEV_PREFLIGHT` excluded) | Primary strict-novel `G1` transport benchmark (`0` `Pop A` geometry overlap). |

## 2. Dependency Structure & Verification

- **Crossed vs Cluster Dependencies:** `Pop C_K` reuses `27` rules across support seeds and operand draws (`27` rule clusters); `Pop C_G_Novel` comprises `89` distinct episode geometries grouped across `26` rule clusters. Gate 15 bootstrap resamples cluster by `rule_idx` (`27` and `26` clusters) while acknowledging crossed query-operand structure.
- **Pop B Pairing Reuse:** Donor states inside `216` pairs reuse rules cleanly via symmetric donor-vs-recipient swap without duplication; `W8` duplicate-record verifier witness (`10/10`) checks exact key/geometry uniqueness.
- **DEV_CONFIRM Seal:** `54` rules remain `dev_confirm_materialized: false` throughout.
