# THIST-SPECTRAL-ATLAS-V01 (T01-A: population anatomy)

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer, exploratory.

Source: `results/T01-ANATOMY-V01.json` (`scripts/t01_anatomy.py`). This is a descriptive measurement over **all admitted rows** of each population, made after the held-out scoring. It fed no fit and no selection.

## 1. Spectrum of the centered population

| Quantity | FOX (15,932) | LIB (512) | NB (512) |
|---|---:|---:|---:|
| ‖mean vector‖ | 0.627 | 0.590 | 0.636 |
| Random-pair cosine, mean (p05–p95) | 0.390 (0.239–0.543) | 0.347 (0.174–0.531) | 0.403 (0.278–0.539) |
| Participation ratio | 85.3 | 58.2 | 78.9 |
| Effective rank (entropy) | 206.8 | 133.8 | 156.8 |
| Rank for 50 / 80 / 90 / 95 / 99 % energy | 37 / 154 / 274 / 396 / 618 | 27 / 102 / 164 / 223 / 336 | 32 / 109 / 175 / 239 / 365 |
| Energy captured at r = 32 / 96 / 192 / 384 | 0.473 / 0.705 / 0.841 / 0.946 | 0.540 / 0.788 / 0.928 / 0.996 | 0.502 / 0.771 / 0.917 / 0.993 |

The LIB and NB ranks are capped by n = 512, since a sample of 512 spans at most 511 centered directions. Their high-rank energy is therefore not comparable to FOX.

**Reading.** The population is strongly anisotropic. There is a large common mean component, and pairwise cosines centre on 0.39 rather than 0. But the centered spread is not low-rank in any practical sense: FOX needs 154 dimensions for 80% of its energy and 396 for 95%.

## 2. Intrinsic dimension and local structure

| Quantity | FOX | LIB | NB |
|---|---:|---:|---:|
| TwoNN | 3.4 | 5.9 | 12.1 |
| Levina–Bickel MLE (k=10 / 20) | 20.2 / 20.8 | 21.9 / 21.3 | 15.6 / 17.3 |
| Nearest-neighbour cosine p50 (1-NN / 10-NN) | 0.765 / 0.685 | 0.699 / 0.549 | 0.721 / 0.577 |
| Near-duplicate rows (cos ≥ 0.995) | 35 | 20 | 0 |
| 20-NN neighbourhood residual energy, local PCA r=16 vs global PCA r=16 (p50) | 0.057 vs 0.768 | 0.027 vs 0.713 | 0.057 vs 0.735 |

Each 20-point neighbourhood is fitted with 16 directions of its own, so the local residual is near zero by construction (19 effective points). That comparison only shows that local directions differ strongly from global ones. Local intrinsic-dimension estimates of 15–22 against a global effective rank of 130–210 suggest a curved, many-chart structure. TwoNN on FOX (3.4) is pulled down by the 35 near-duplicates and by adjacent passages of the same chapter. **Local low dimension did not turn into global low rank, and charts of 4–16 regions did not capture it (see the residual atlas).**

## 3. Hubness (k = 10)

| | FOX | LIB | NB |
|---|---:|---:|---:|
| N₁₀ skewness | 2.27 | 1.26 | 1.22 |
| N₁₀ max | 124 | 47 | 41 |
| Anti-hub fraction | 2.2% | 3.1% | 1.2% |
| Share of occurrences held by top 1% rows | 4.9% | 4.0% | 3.6% |

Hubness is moderate. FOX shows the expected large-collection skew.

## 4. Drift across Foxglove books (the only revision/partition axis available)

| Book | Rows | ‖book mean − global mean‖ | Mean principal cosine to global top-32 |
|---|---:|---:|---:|
| A | 1,007 | 0.221 | 0.703 |
| B | 1,044 | 0.217 | 0.682 |
| C | 1,404 | 0.198 | 0.728 |
| D | 2,059 | 0.186 | 0.758 |
| E | 2,916 | 0.092 | 0.819 |
| F | 3,365 | 0.134 | 0.847 |
| G | 3,386 | 0.163 | 0.815 |
| H | 751 | 0.191 | 0.728 |

Pairwise book subspace overlap (top-32) ranges from 0.535 (B|H) to 0.775 (F|G). Cross-habitat top-32 overlap is FOX|LIB 0.288, FOX|NB 0.301 and LIB|NB 0.513. Habitats share a "corpus subspace" only weakly. The shift control in the residual atlas measures what that costs.

## 5. What the spectrum does and does not settle

It settles one point: no rank ≤ 192 linear projection keeps more than 84% of FOX's centered energy. It does not by itself settle retrieval quality, because retrieval depends on query directions and decision margins. Those are treated in the query-participation and decision-margin atlases.
