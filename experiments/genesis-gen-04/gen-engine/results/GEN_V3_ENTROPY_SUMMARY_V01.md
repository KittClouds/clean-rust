# GEN-V3-ENTROPY-00 (Flight 04) — compact diagnostic summary

**Reconciliation:** see [ARMORFORGE_GEN_V3_ENTROPY_ADDENDUM_V01.md](../ARMORFORGE_GEN_V3_ENTROPY_ADDENDUM_V01.md). E2 changed the delivered set on five queries, and E3b and E4 differ on one query's top-10 membership and one nDCG value. The PCI result is scoped to the tested rate-based weighting on these instruments.

Exposed developmental material. AI-only, single operator. Generated from `GEN_V3_ENTROPY_RESULTS_V01.json`; the narrative is in `ARMORFORGE_GEN_V3_ENTROPY_REPORT_V01.md`.

Frozen μ = 0.259452. Identity checks against Flight-02 V3-AB: E0_reproduces_flight02_V3-AB_S01_deliveries = True, E0_reproduces_flight02_V3-AB_gate3_set0 = True, E0_reproduces_flight02_V3-AB_gate3_set1 = True, E0_reproduces_flight02_V3-AB_gate3_set2 = True.

## S01 ranking and delivery

| Arm | R@10 | nDCG@10 | Unrelated | Grade 0 | Relevant precision | Relevant delivered / items | Acquire µs | p95 µs |
|---|---:|---:|---:|---:|---:|---|---:|---:|
| SQLite FTS5 | 0.740 | 0.797 | 259 | 290 | 0.275 | — | — | 724.8 |
| Canonical Phoenix QPS V2.01 | 0.597 | 0.696 | 160 | 183 | 0.330 | — | — | 29.3 |
| GEN (frozen) | 0.594 | 0.694 | 161 | 184 | 0.326 | 95 / 358 | 15.6 | 38.9 |
| E0 V3-AB | 0.713 | 0.810 | 272 | 301 | 0.246 | 130 / 880 | 23.6 | 51.1 |
| E1 PCI-C | 0.713 | 0.810 | 272 | 301 | 0.246 | 130 / 880 | 26.7 | 64.8 |
| E2 PCI-L | 0.713 | 0.810 | 271 | 301 | 0.246 | 130 / 880 | 26.4 | 53.2 |
| E3a ADD-UNIT | 0.708 | 0.810 | 270 | 300 | 0.248 | 130 / 880 | 26.0 | 51.2 |
| E3b ADD-MEAN | 0.721 | 0.811 | 269 | 299 | 0.251 | 130 / 880 | 24.5 | 55.0 |
| E4 RESO-ENT | 0.721 | 0.811 | 269 | 299 | 0.251 | 130 / 880 | 24.6 | 51.4 |

## Changes against E0 (S01)

| Arm | Queries changed | nDCG up / down | Pool swaps (queries) | Additive / S0 median |
|---|---:|---|---:|---:|
| E1 PCI-C | 2 | 0 / 0 | 0 | 0.000 |
| E2 PCI-L | 17 | 1 / 1 | 5 | 0.000 |
| E3a ADD-UNIT | 30 | 5 / 6 | 0 | 0.199 |
| E3b ADD-MEAN | 18 | 4 / 2 | 0 | 0.052 |
| E4 RESO-ENT | 18 | 4 / 2 | 0 | 0.050 |

## Per-query score movements (nDCG change not zero)

| Arm | Query | Stratum | ΔnDCG@10 | Documents moved (grade) | κ | Σ E_g |
|---|---|---|---:|---|---:|---:|
| E2 PCI-L | Q16 | reversed_relational_role | +0.0085 | reorder within top 10 | 0.000 | 2.23 |
| E2 PCI-L | Q23 | polarity_modality | -0.0038 | reorder within top 10 | 0.000 | 2.65 |
| E3a ADD-UNIT | Q05 | low_zero_lexical_overlap | +0.0122 | reorder within top 10 | 2.192 | 1.86 |
| E3a ADD-UNIT | Q13 | high_overlap_distractor | -0.0042 | reorder within top 10 | 3.189 | 4.20 |
| E3a ADD-UNIT | Q16 | reversed_relational_role | +0.0123 | DOC-069 in (g0); DOC-093 out (g0) | 2.591 | 2.23 |
| E3a ADD-UNIT | Q17 | reversed_relational_role | -0.0379 | DOC-072 in (g0); DOC-095 out (g1) | 2.591 | 2.51 |
| E3a ADD-UNIT | Q23 | polarity_modality | -0.0038 | DOC-069 in (g0); DOC-045 out (g0) | 2.392 | 2.65 |
| E3a ADD-UNIT | Q25 | polarity_modality | +0.0196 | DOC-068 in (g1); DOC-095 out (g0) | 2.192 | 3.72 |
| E3a ADD-UNIT | Q29 | identifier_cross_notation | +0.0492 | DOC-003 in (g2); DOC-078 out (g0) | 1.794 | 1.70 |
| E3a ADD-UNIT | Q30 | identifier_cross_notation | -0.0010 | reorder within top 10 | 2.192 | 2.88 |
| E3a ADD-UNIT | Q33 | ordinary_lexical | -0.0210 | reorder within top 10 | 2.192 | 2.12 |
| E3a ADD-UNIT | Q37 | complementary_evidence | -0.0363 | reorder within top 10 | 2.591 | 4.40 |
| E3a ADD-UNIT | Q39 | complementary_evidence | +0.0035 | DOC-027 in (g0); DOC-096 out (g0) | 2.790 | 3.35 |
| E3b ADD-MEAN | Q05 | low_zero_lexical_overlap | +0.0042 | reorder within top 10 | 0.569 | 1.86 |
| E3b ADD-MEAN | Q16 | reversed_relational_role | +0.0101 | reorder within top 10 | 0.672 | 2.23 |
| E3b ADD-MEAN | Q23 | polarity_modality | -0.0038 | reorder within top 10 | 0.621 | 2.65 |
| E3b ADD-MEAN | Q25 | polarity_modality | +0.0188 | DOC-068 in (g1); DOC-095 out (g0) | 0.569 | 3.72 |
| E3b ADD-MEAN | Q29 | identifier_cross_notation | +0.0492 | DOC-003 in (g2); DOC-078 out (g0) | 0.465 | 1.70 |
| E3b ADD-MEAN | Q37 | complementary_evidence | -0.0363 | reorder within top 10 | 0.672 | 4.40 |
| E4 RESO-ENT | Q05 | low_zero_lexical_overlap | +0.0042 | reorder within top 10 | 0.371 | 1.86 |
| E4 RESO-ENT | Q16 | reversed_relational_role | +0.0085 | reorder within top 10 | 0.445 | 2.23 |
| E4 RESO-ENT | Q23 | polarity_modality | -0.0038 | reorder within top 10 | 0.528 | 2.65 |
| E4 RESO-ENT | Q25 | polarity_modality | +0.0188 | DOC-068 in (g1); DOC-095 out (g0) | 0.742 | 3.72 |
| E4 RESO-ENT | Q29 | identifier_cross_notation | +0.0492 | DOC-003 in (g2); DOC-078 out (g0) | 0.339 | 1.70 |
| E4 RESO-ENT | Q37 | complementary_evidence | -0.0363 | reorder within top 10 | 0.876 | 4.40 |

## Term view of the largest movers (representative expansion per visible group)

**E4 RESO-ENT · Q29** (identifier_cross_notation, ΔnDCG +0.0492)

| Term | Channel | df | IDF | J̃ | h | H_R | E_g | VisibleOnly share | PCI share |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `which` | lit | 6 | 3.15 | 0.022 | 1.022 | 1.374 | 0.24 | 0.090 | 0.091 |
| `crate` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.04 | 0.131 | 0.130 |
| `positional` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.04 | 0.131 | 0.130 |
| `bm25f` | lit | 3 | 3.76 | 0.025 | 1.025 | 0.687 | 0.12 | 0.107 | 0.109 |
| `version` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.04 | 0.131 | 0.130 |
| `cs:v2-01` | compound | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.04 | 0.131 | 0.130 |
| `in` | lit | 30 | 1.60 | 0.028 | 1.028 | 5.731 | 1.00 | 0.046 | 0.047 |
| `commit` | lit | 4 | 3.51 | 0.017 | 1.017 | 0.799 | 0.14 | 0.100 | 0.101 |
| `5954cb86` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.04 | 0.131 | 0.130 |
- DOC-003 entered_top10 (grade 2): structural score E0 1.567 → arm 1.642
- DOC-078 left_top10 (grade 0): structural score E0 1.572 → arm 1.609

**E4 RESO-ENT · Q37** (complementary_evidence, ΔnDCG -0.0363)

| Term | Channel | df | IDF | J̃ | h | H_R | E_g | VisibleOnly share | PCI share |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `why` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.06 | 0.109 | 0.108 |
| `did` | lit | 2 | 4.10 | 0.002 | 1.002 | 0.458 | 0.12 | 0.097 | 0.096 |
| `phoenix` | stem | 12 | 2.49 | 0.023 | 1.023 | 2.331 | 0.60 | 0.047 | 0.048 |
| `hold` | lit | 2 | 4.10 | 0.018 | 1.018 | 0.341 | 0.09 | 0.097 | 0.097 |
| `gate` | lit | 8 | 2.88 | 0.033 | 1.033 | 1.532 | 0.39 | 0.068 | 0.069 |
| `c` | lit | 25 | 1.78 | 0.022 | 1.022 | 3.909 | 1.00 | 0.042 | 0.042 |
| `while` | lit | 9 | 2.77 | 0.027 | 1.027 | 2.061 | 0.53 | 0.065 | 0.066 |
| `confirm` | stem | 2 | 4.10 | 0.000 | 1.000 | 0.458 | 0.12 | 0.078 | 0.077 |
| `staging` | lit | 5 | 3.31 | 0.013 | 1.013 | 0.793 | 0.20 | 0.078 | 0.078 |
| `operational` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.06 | 0.109 | 0.108 |
| `safety` | lit | 5 | 3.31 | 0.029 | 1.029 | 1.028 | 0.26 | 0.078 | 0.080 |
| `after` | lit | 7 | 3.00 | 0.013 | 1.013 | 1.603 | 0.41 | 0.071 | 0.071 |
| `merge` | lit | 12 | 2.49 | 0.044 | 1.044 | 2.214 | 0.57 | 0.059 | 0.061 |

**E4 RESO-ENT · Q25** (polarity_modality, ΔnDCG +0.0188)

| Term | Channel | df | IDF | J̃ | h | H_R | E_g | VisibleOnly share | PCI share |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `which` | lit | 6 | 3.15 | 0.022 | 1.022 | 1.374 | 0.28 | 0.092 | 0.092 |
| `cs:head-only` | compound | 4 | 3.51 | 0.027 | 1.027 | 0.916 | 0.19 | 0.103 | 0.104 |
| `cs:moving-current` | compound | 4 | 3.51 | 0.032 | 1.032 | 0.916 | 0.19 | 0.103 | 0.104 |
| `cs:ff-ub` | compound | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.05 | 0.136 | 0.132 |
| `model` | lit | 7 | 3.00 | 0.031 | 1.031 | 1.120 | 0.23 | 0.088 | 0.089 |
| `preserved` | lit | 11 | 2.57 | 0.018 | 1.018 | 2.402 | 0.49 | 0.076 | 0.075 |
| `100` | lit | 15 | 2.28 | 0.019 | 1.019 | 2.535 | 0.52 | 0.067 | 0.067 |
| `of` | lit | 23 | 1.86 | 0.025 | 1.025 | 4.916 | 1.00 | 0.055 | 0.055 |
| `historical` | lit | 8 | 2.88 | 0.050 | 1.050 | 1.715 | 0.35 | 0.085 | 0.087 |
| `episodes` | lit | 6 | 3.15 | 0.018 | 1.018 | 1.257 | 0.26 | 0.092 | 0.092 |
| `cleanly` | lit | 4 | 3.51 | 0.020 | 1.020 | 0.916 | 0.19 | 0.103 | 0.103 |
- DOC-068 entered_top10 (grade 1): structural score E0 2.020 → arm 2.155
- DOC-095 left_top10 (grade 0): structural score E0 2.039 → arm 2.106

**E3a ADD-UNIT · Q17** (reversed_relational_role, ΔnDCG -0.0379)

| Term | Channel | df | IDF | J̃ | h | H_R | E_g | VisibleOnly share | PCI share |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `node` | lit | 2 | 4.10 | 0.000 | 1.000 | 0.224 | 0.02 | 0.095 | 0.094 |
| `alpha` | lit | 2 | 4.10 | 0.000 | 1.000 | 0.224 | 0.02 | 0.095 | 0.094 |
| `is` | lit | 23 | 1.86 | 0.027 | 1.027 | 4.498 | 0.44 | 0.043 | 0.044 |
| `immediately` | lit | 4 | 3.51 | 0.022 | 1.022 | 0.916 | 0.09 | 0.081 | 0.082 |
| `inside` | lit | 9 | 2.77 | 0.019 | 1.019 | 2.061 | 0.20 | 0.064 | 0.065 |
| `node` | lit | 2 | 4.10 | 0.000 | 1.000 | 0.224 | 0.02 | 0.095 | 0.094 |
| `beta` | lit | 2 | 4.10 | 0.000 | 1.000 | 0.224 | 0.02 | 0.095 | 0.094 |
| `is` | lit | 23 | 1.86 | 0.027 | 1.027 | 4.498 | 0.44 | 0.043 | 0.044 |
| `the` | lit | 61 | 0.90 | 0.042 | 1.042 | 10.125 | 1.00 | 0.021 | 0.021 |
| `valid` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.02 | 0.106 | 0.106 |
| `outgoing` | lit | 1 | 4.61 | 0.000 | 1.000 | 0.229 | 0.02 | 0.106 | 0.106 |
| `traversal` | lit | 4 | 3.51 | 0.004 | 1.004 | 0.916 | 0.09 | 0.081 | 0.081 |
| `edge` | lit | 5 | 3.31 | 0.014 | 1.014 | 1.028 | 0.10 | 0.076 | 0.077 |
- DOC-072 entered_top10 (grade 0): structural score E0 2.455 → arm 3.053
- DOC-095 left_top10 (grade 1): structural score E0 2.288 → arm 2.686

**E2 PCI-L · Q16** (reversed_relational_role, ΔnDCG +0.0085)

| Term | Channel | df | IDF | J̃ | h | H_R | E_g | VisibleOnly share | PCI share |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `which` | lit | 6 | 3.15 | 0.022 | 1.022 | 1.374 | 0.10 | 0.079 | 0.079 |
| `direction` | lit | 4 | 3.51 | 0.025 | 1.025 | 0.916 | 0.07 | 0.088 | 0.088 |
| `does` | lit | 7 | 3.00 | 0.019 | 1.019 | 1.603 | 0.12 | 0.075 | 0.075 |
| `dependency` | lit | 2 | 4.10 | 0.000 | 1.000 | 0.458 | 0.03 | 0.102 | 0.100 |
| `flow` | lit | 2 | 4.10 | 0.000 | 1.000 | 0.458 | 0.03 | 0.102 | 0.100 |
| `between` | lit | 2 | 4.10 | 0.001 | 1.001 | 0.458 | 0.03 | 0.102 | 0.101 |
| `neon` | lit | 7 | 3.00 | 0.036 | 1.036 | 1.486 | 0.11 | 0.075 | 0.076 |
| `candidate` | lit | 21 | 1.95 | 0.033 | 1.033 | 4.458 | 0.32 | 0.049 | 0.049 |
| `discovery` | lit | 7 | 3.00 | 0.037 | 1.037 | 1.486 | 0.11 | 0.075 | 0.076 |
| `and` | lit | 75 | 0.69 | 0.022 | 1.022 | 13.847 | 1.00 | 0.017 | 0.017 |
| `frizz` | lit | 5 | 3.31 | 0.023 | 1.023 | 0.934 | 0.07 | 0.083 | 0.083 |
| `evidence` | lit | 14 | 2.34 | 0.043 | 1.043 | 2.761 | 0.20 | 0.059 | 0.060 |
| `grounding` | lit | 3 | 3.76 | 0.026 | 1.026 | 0.687 | 0.05 | 0.094 | 0.095 |

## Distributional diagnostics (S01, 150 documents)

| Channel | Terms | df ≥ 2 | J̃ rate median | J̃ rate p90 | J̃ rate max | ρ(J̃, IDF) | ρ(J̃, df) | ρ(raw, rate) | ρ(NTF, rate) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| alias | 316 | 62 | 0.009 | 0.037 | 0.069 | -0.26 | +0.26 | 0.34 | 0.88 |
| compound | 917 | 206 | 0.005 | 0.036 | 0.073 | -0.49 | +0.49 | 0.42 | 0.89 |
| lit | 2435 | 983 | 0.018 | 0.041 | 0.122 | -0.50 | +0.50 | 0.32 | 0.96 |
| stem | 1218 | 591 | 0.019 | 0.041 | 0.102 | -0.50 | +0.50 | 0.22 | 0.97 |

Historical H_R vs df (Spearman): 1.000 for terms with tf = 1 in every posting; 0.965 over all lit terms. Raw PCI out of range before clamping: {'alias': 0, 'compound': 0, 'lit': 0, 'stem': 0}. Duplicate occurrences removed: 0.

**Most concentrated lit terms (df ≥ 3):**

| Term | df | Occurrences | IDF | J̃ rate | J̃ raw | h |
|---|---:|---:|---:|---:|---:|---:|
| `0` | 45 | 245 | 1.20 | 0.122 | 0.169 | 1.122 |
| `quora` | 4 | 5 | 3.51 | 0.102 | 0.011 | 1.102 |
| `querygroup` | 3 | 4 | 3.76 | 0.081 | 0.012 | 1.081 |
| `12` | 5 | 7 | 3.31 | 0.080 | 0.012 | 1.080 |
| `cpu` | 7 | 8 | 3.00 | 0.078 | 0.008 | 1.078 |
| `inline` | 6 | 7 | 3.15 | 0.074 | 0.009 | 1.074 |
| `53` | 4 | 5 | 3.51 | 0.073 | 0.011 | 1.073 |
| `revb` | 4 | 6 | 3.51 | 0.072 | 0.011 | 1.072 |
| `85` | 4 | 4 | 3.51 | 0.071 | 0.000 | 1.071 |
| `cargo` | 4 | 8 | 3.51 | 0.070 | 0.035 | 1.070 |
| `ultrabert` | 7 | 9 | 3.00 | 0.069 | 0.011 | 1.069 |
| `arm` | 9 | 10 | 2.77 | 0.069 | 0.007 | 1.069 |
| `256` | 7 | 8 | 3.00 | 0.069 | 0.008 | 1.069 |
| `engine` | 8 | 11 | 2.88 | 0.069 | 0.012 | 1.069 |
| `48` | 8 | 15 | 2.88 | 0.067 | 0.054 | 1.067 |

## Historical instruments

| Set | Arm | Complete | vs E0 (regressions / improvements) | Role-swap delivered; positive margins | Multi-witness |
|---|---|---:|---|---|---|
| GEN-04 Dev V02 (1,200) | GEN (frozen) | 904/1200 | 32 / 0 | 44; 48 (n=48) | 144/144 |
| GEN-04 Dev V02 (1,200) | V3-AB | 936/1200 | 0 / 0 | 48; 48 (n=48) | 144/144 |
| GEN-04 Dev V02 (1,200) | E1 PCI-C | 936/1200 | 0 / 0 | 48; 48 (n=48) | 144/144 |
| GEN-04 Dev V02 (1,200) | E2 PCI-L | 936/1200 | 0 / 0 | 48; 48 (n=48) | 144/144 |
| GEN-04 Dev V02 (1,200) | E3a ADD-UNIT | 936/1200 | 0 / 0 | 48; 48 (n=48) | 144/144 |
| GEN-04 Dev V02 (1,200) | E3b ADD-MEAN | 936/1200 | 0 / 0 | 48; 48 (n=48) | 144/144 |
| GEN-04 Dev V02 (1,200) | E4 RESO-ENT | 936/1200 | 0 / 0 | 48; 48 (n=48) | 144/144 |
| GEN-00 T1 G-E v02 (144) | GEN (frozen) | 135/144 | 0 / 0 | 0; 0 (n=0) | 39/48 |
| GEN-00 T1 G-E v02 (144) | V3-AB | 135/144 | 0 / 0 | 0; 0 (n=0) | 39/48 |
| GEN-00 T1 G-E v02 (144) | E1 PCI-C | 135/144 | 0 / 0 | 0; 0 (n=0) | 39/48 |
| GEN-00 T1 G-E v02 (144) | E2 PCI-L | 135/144 | 0 / 0 | 0; 0 (n=0) | 39/48 |
| GEN-00 T1 G-E v02 (144) | E3a ADD-UNIT | 135/144 | 0 / 0 | 0; 0 (n=0) | 39/48 |
| GEN-00 T1 G-E v02 (144) | E3b ADD-MEAN | 135/144 | 0 / 0 | 0; 0 (n=0) | 39/48 |
| GEN-00 T1 G-E v02 (144) | E4 RESO-ENT | 135/144 | 0 / 0 | 0; 0 (n=0) | 39/48 |
| GEN-00 T1 unobservable v02 (40) | GEN (frozen) | 0/40 | 0 / 0 | 0; 0 (n=0) | 0/0 |
| GEN-00 T1 unobservable v02 (40) | V3-AB | 0/40 | 0 / 0 | 0; 0 (n=0) | 0/0 |
| GEN-00 T1 unobservable v02 (40) | E1 PCI-C | 0/40 | 0 / 0 | 0; 0 (n=0) | 0/0 |
| GEN-00 T1 unobservable v02 (40) | E2 PCI-L | 0/40 | 0 / 0 | 0; 0 (n=0) | 0/0 |
| GEN-00 T1 unobservable v02 (40) | E3a ADD-UNIT | 0/40 | 0 / 0 | 0; 0 (n=0) | 0/0 |
| GEN-00 T1 unobservable v02 (40) | E3b ADD-MEAN | 0/40 | 0 / 0 | 0; 0 (n=0) | 0/0 |
| GEN-00 T1 unobservable v02 (40) | E4 RESO-ENT | 0/40 | 0 / 0 | 0; 0 (n=0) | 0/0 |

## Costs

| Arm | Statistics build ms | Query-time bytes | Descriptive bytes | Total index bytes |
|---|---:|---:|---:|---:|
| E1 PCI-C | 1.11 | 39088 | 97720 | 550918 |
| E2 PCI-L | 1.13 | 39088 | 97720 | 550918 |
| E3a ADD-UNIT | 1.06 | 39088 | 97720 | 550918 |
| E3b ADD-MEAN | 1.10 | 39088 | 97720 | 550918 |
| E4 RESO-ENT | 1.02 | 39088 | 97720 | 550918 |
