# TR01-R01-DISTORTION-FRONTIER-V01

**Smallest edge scale reaching a distortion target, and the radius it costs**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

Spherical-code construction, bisection on a uniform τ. Cell = τ (R = τ × tree height, the radius a global coordinate must represent).

| tree | target max/min ρ | dim 2 | dim 3 | dim 4 | dim 8 | dim 16 |
|---|---|---|---|---|---|---|
| binary_d8 | 2.0 | 1.20 (R 10) | 1.20 (R 10) | 1.20 (R 10) | 1.20 (R 10) | 1.20 (R 10) |
| binary_d8 | 1.25 | 1.89 (R 15) | 1.89 (R 15) | 1.89 (R 15) | 1.89 (R 15) | 1.89 (R 15) |
| ternary_d4 | 2.0 | 1.81 (R 7) | 1.15 (R 5) | 1.05 (R 4) | 1.05 (R 4) | 1.05 (R 4) |
| ternary_d4 | 1.25 | 3.19 (R 13) | 2.03 (R 8) | 2.00 (R 8) | 1.98 (R 8) | 1.98 (R 8) |
| ternary_d6 | 2.0 | 1.96 (R 12) | 1.25 (R 7) | 1.23 (R 7) | 1.23 (R 7) | 1.23 (R 7) |
| ternary_d6 | 1.25 | 3.41 (R 20) | 2.14 (R 13) | 2.13 (R 13) | 2.13 (R 13) | 2.13 (R 13) |
| quaternary_d5 | 2.0 | 2.52 (R 13) | 1.91 (R 10) | 1.28 (R 6) | 1.25 (R 6) | 1.25 (R 6) |
| quaternary_d5 | 1.25 | 4.77 (R 24) | 3.33 (R 17) | 2.33 (R 12) | 2.31 (R 12) | 2.31 (R 12) |
| 8ary_d3 | 2.0 | 3.95 (R 12) | 2.43 (R 7) | 1.94 (R 6) | 1.30 (R 4) | 1.28 (R 4) |
| 8ary_d3 | 1.25 | 8.76 (R 26) | 4.63 (R 14) | 3.67 (R 11) | 2.58 (R 8) | 2.55 (R 8) |
| 16ary_d2 | 2.0 | 5.33 (R 11) | 3.03 (R 6) | 2.35 (R 5) | 1.56 (R 3) | 1.19 (R 2) |
| 16ary_d2 | 1.25 | 12.56 (R 25) | 6.31 (R 13) | 4.66 (R 9) | 3.07 (R 6) | 2.58 (R 5) |
| star_64 | 2.0 | 6.03 (R 6) | 2.92 (R 3) | 1.77 (R 2) | 0.01 (R 0) | 0.01 (R 0) |
| star_64 | 1.25 | 15.08 (R 15) | 7.57 (R 8) | 5.21 (R 5) | 2.85 (R 3) | 2.06 (R 2) |
| star_512 | 2.0 | 10.19 (R 10) | 5.26 (R 5) | 3.51 (R 4) | 1.38 (R 1) | 0.01 (R 0) |
| star_512 | 1.25 | 25.48 (R 25) | 13.17 (R 13) | 8.93 (R 9) | 4.57 (R 5) | 3.08 (R 3) |
| caterpillar_d48_b3 | 2.0 | 1.53 (R 73) | 0.57 (R 28) | 0.57 (R 28) | 0.57 (R 28) | 0.57 (R 28) |
| caterpillar_d48_b3 | 1.25 | 3.01 (R 144) | 1.74 (R 83) | 1.74 (R 83) | 1.74 (R 83) | 1.74 (R 83) |
| random_1500_deg4 | 2.0 | 2.48 (R 40) | 1.87 (R 30) | 1.29 (R 21) | 1.28 (R 20) | 1.28 (R 20) |
| random_1500_deg4 | 1.25 | 4.82 (R 77) | 3.34 (R 53) | 2.35 (R 38) | 2.34 (R 37) | 2.34 (R 37) |
| random_1500_deg16 | 2.0 | 3.74 (R 49) | 2.19 (R 29) | 1.78 (R 23) | 1.27 (R 17) | 1.16 (R 15) |
| random_1500_deg16 | 1.25 | 8.16 (R 106) | 4.43 (R 58) | 3.41 (R 44) | 2.70 (R 35) | 2.55 (R 33) |
| random_1500_hetero | 2.0 | 4.48 (R 74) | 2.67 (R 44) | 2.20 (R 36) | 1.82 (R 30) | 1.56 (R 26) |
| random_1500_hetero | 1.25 | 10.01 (R 165) | 5.65 (R 93) | 4.49 (R 74) | 3.45 (R 57) | 3.38 (R 56) |

- **Dimension is the main lever for high degree.** It lowers the required τ and therefore the radius.
- **Depth sets the radius** at any fixed τ, which is what breaks global coordinates (see the precision atlas).
- A cell reading τ = 0.01 is the search floor, not a measured minimum. Stars reach D ≤ 2 there once the dimension is high enough (star_64 at 8 and 16, star_512 at 16): their distortion then depends on how evenly the directions spread, hardly on τ.
- Bisection assumes distortion falls with τ; that was not proven for every family.
