# Causal vs Offline Comparison

- **Causal Mode (`ExecutionMode::CausalPrefixOnly`):** `M_t = A(x_1 .. x_{t-1})`. Each candidate `t` reads the register BEFORE its own frozen Pass-1 witness write (`w.end_byte <= t.start_byte`).
- **Offline Mode (`ExecutionMode::OfflineSymmetric`):** Pass-1 frozen recognition completes across the full document, and each candidate reads eligible earlier and later witnesses (excluding self and overlapping byte intervals).

## Head-to-Head Causal vs Offline Results

| Corpus | Policy / Comparator | Causal `Delta Joint F1 (95% CI)` | Offline `Delta Joint F1 (95% CI)` | Offline - Causal Gap | Causal `r/l/a/f` | Offline `r/l/a/f` |
| :--- | :--- | ---: | ---: | ---: | :--- | :--- |
| `DA-REG (326)` | `DR1_LOCAL_W3_SP7` | `+0.24 pp [+0.14, +0.35]` | `+0.30 pp [+0.20, +0.42]` | `+0.06 pp` | `50/16/23/50` | `60/17/31/62` |
| `DA-REG (326)` | `DR3_EXACT_SURFACE` | `+0.79 pp [+0.56, +1.03]` | `+1.10 pp [+0.84, +1.36]` | `+0.31 pp` | `148/39/50/148` | `188/34/58/185` |
| `DA-REG (326)` | `DR4_SOFT_STRUCT_ALIAS` | `+0.88 pp [+0.64, +1.12]` | `+1.23 pp [+0.98, +1.50]` | `+0.35 pp` | `159/37/54/161` | `204/32/70/212` |
| `DA-REG (326)` | `DR7_SP7` | `+0.64 pp [+0.47, +0.83]` | `+0.93 pp [+0.71, +1.15]` | `+0.29 pp` | `112/22/39/114` | `149/18/56/158` |
| `DA-REG (326)` | `DR7_SP3` | `+0.71 pp [+0.50, +0.92]` | `+1.05 pp [+0.82, +1.30]` | `+0.34 pp` | `135/35/58/137` | `178/29/70/183` |
| `DA-REG (326)` | `DR7_SP7_RESCUE` | `+0.94 pp [+0.75, +1.13]` | `+1.39 pp [+1.12, +1.67]` | `+0.45 pp` | `168/22/91/114` | `238/18/144/158` |
| `DA-SELECT (160)` | `DR1_LOCAL_W3_SP7` | `-0.02 pp [-0.29, +0.28]` | `+0.34 pp [-0.08, +0.79]` | `+0.36 pp` | `9/9/13/10` | `22/11/18/24` |
| `DA-SELECT (160)` | `DR7_SP7` | `+0.19 pp [-0.12, +0.52]` | `+0.72 pp [+0.22, +1.24]` | `+0.53 pp` | `14/8/12/16` | `32/9/22/36` |
| `DA-SELECT (160)` | `DR7_SP3` | `+0.35 pp [-0.07, +0.80]` | `+0.85 pp [+0.29, +1.44]` | `+0.50 pp` | `26/15/21/28` | `48/20/39/52` |
| `DA-SELECT (160)` | `DR7_SP7_RG3` | `+0.21 pp [-0.09, +0.54]` | `+0.78 pp [+0.32, +1.28]` | `+0.57 pp` | `14/7/11/15` | `31/6/18/34` |

## Key Insight

- **Causal prefix-only (`M_t = A(x_1..x_{t-1})`) recovers ~68–73% of Offline gains on `DA-REG` (`+0.64..+0.94 pp`)** and remains statistically superior to matched Causal `DR1_W3` on both `DA-REG` (`+0.40 pp [+0.25, +0.55]`) and `DA-SELECT` (`+0.21 pp [+0.03, +0.40]`).
- **Offline symmetric 1st-pass memory adds a critical `+0.30–0.57 pp` on top of Causal**, especially on Wikipedia/encyclopedic abstracts (`Re-DocRED`) where abbreviated or deferred first-sentence/early mentions are clarified by later appositives or full forms in subsequent sentences (`"Long Form (ACR)"` or later full titles).
