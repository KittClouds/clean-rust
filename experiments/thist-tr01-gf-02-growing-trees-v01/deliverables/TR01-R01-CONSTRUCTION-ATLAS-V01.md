# TR01-R01-CONSTRUCTION-ATLAS-V01

**Constructive placements compared (no learned placement)**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

| construction | rule | dimensions |
|---|---|---|
| equal_slot | equal angles, one slot reserved for the parent (planar Sarkar-style reference; no claim of reproducing the published algorithm) | 2 |
| leaf_sector | angular sector part uniform, part proportional to leaf count | 2 |
| spherical_code | deterministic repulsion code with the parent direction fixed; equals equal_slot in 2-d | any |
| random_direction | seeded control | any |

## Ternary depth 4 across dimension and scale

| construction | dim | τ | min ρ | distortion | neighbour MAP |
|---|---|---|---|---|---|
| leaf_sector | 2 | 0.5 | 0.00152 | 657.9 | 0.2679 |
| spherical_code | 2 | 0.5 | 0.00152 | 657.9 | 0.2679 |
| spherical_code | 3 | 0.5 | 0.02775 | 36.04 | 0.6719 |
| spherical_code | 4 | 0.5 | 0.1043 | 9.586 | 0.8512 |
| spherical_code | 8 | 0.5 | 0.1043 | 9.586 | 0.7851 |
| spherical_code | 16 | 0.5 | 0.1043 | 9.586 | 0.8512 |
| random_direction | 2 | 0.5 | 0.002866 | 349 | 0.1522 |
| random_direction | 8 | 0.5 | 0.1131 | 8.842 | 0.8538 |
| leaf_sector | 2 | 1 | 0.01793 | 55.77 | 0.5053 |
| spherical_code | 2 | 1 | 0.01793 | 55.77 | 0.5053 |
| spherical_code | 3 | 1 | 0.3564 | 2.806 | 1 |
| spherical_code | 4 | 1 | 0.4649 | 2.151 | 1 |
| spherical_code | 8 | 1 | 0.4649 | 2.151 | 1 |
| spherical_code | 16 | 1 | 0.4649 | 2.151 | 1 |
| random_direction | 2 | 1 | 0.003231 | 309.5 | 0.2064 |
| random_direction | 8 | 1 | 0.1882 | 5.314 | 0.9275 |
| leaf_sector | 2 | 2 | 0.5879 | 1.701 | 1 |
| spherical_code | 2 | 2 | 0.5879 | 1.701 | 1 |
| spherical_code | 3 | 2 | 0.7963 | 1.256 | 1 |
| spherical_code | 4 | 2 | 0.7996 | 1.251 | 1 |
| spherical_code | 8 | 2 | 0.8033 | 1.245 | 1 |
| spherical_code | 16 | 2 | 0.8022 | 1.247 | 1 |
| random_direction | 2 | 2 | 0.004986 | 200.6 | 0.4262 |
| random_direction | 8 | 2 | 0.4467 | 2.239 | 1 |
| leaf_sector | 2 | 4 | 0.8493 | 1.177 | 1 |
| spherical_code | 2 | 4 | 0.8493 | 1.177 | 1 |
| spherical_code | 3 | 4 | 0.9131 | 1.095 | 1 |
| spherical_code | 4 | 4 | 0.9132 | 1.095 | 1 |
| spherical_code | 8 | 4 | 0.9137 | 1.094 | 1 |
| spherical_code | 16 | 4 | 0.9133 | 1.095 | 1 |
| random_direction | 2 | 4 | 0.01874 | 53.36 | 0.7781 |
| random_direction | 8 | 4 | 0.6809 | 1.469 | 1 |

Dimensions 4, 8 and 16 give the same distortion here. Dimension 3 already has room for the best four-direction code (a tetrahedron) but measures worse than 4; the cause was not investigated.

## All families at τ = 2

| tree | nodes | construction | dim | min ρ | distortion | collisions | neighbour MAP |
|---|---|---|---|---|---|---|---|
| binary_d4 | 31 | spherical_code | 2 | 0.846 | 1.182 | 0 | 1 |
| binary_d4 | 31 | spherical_code | 4 | 0.846 | 1.182 | 0 | 1 |
| binary_d4 | 31 | spherical_code | 8 | 0.846 | 1.182 | 0 | 1 |
| binary_d4 | 31 | leaf_sector | 2 | 0.846 | 1.182 | 0 | 1 |
| binary_d4 | 31 | random_direction | 8 | 0.496 | 2.017 | 0 | 1 |
| binary_d8 | 511 | spherical_code | 2 | 0.819 | 1.221 | 0 | 1 |
| binary_d8 | 511 | spherical_code | 4 | 0.819 | 1.221 | 0 | 1 |
| binary_d8 | 511 | spherical_code | 8 | 0.819 | 1.221 | 0 | 1 |
| binary_d8 | 511 | leaf_sector | 2 | 0.819 | 1.221 | 0 | 1 |
| binary_d8 | 511 | random_direction | 8 | 0.449 | 2.227 | 0 | 1 |
| ternary_d6 | 1093 | spherical_code | 2 | 0.523 | 1.913 | 0 | 1 |
| ternary_d6 | 1093 | spherical_code | 4 | 0.781 | 1.28 | 0 | 1 |
| ternary_d6 | 1093 | spherical_code | 8 | 0.781 | 1.28 | 0 | 1 |
| ternary_d6 | 1093 | leaf_sector | 2 | 0.523 | 1.913 | 0 | 1 |
| ternary_d6 | 1093 | random_direction | 8 | 0.224 | 4.456 | 0 | 0.993 |
| quaternary_d5 | 1365 | spherical_code | 2 | 0.0284 | 35.15 | 0 | 0.964 |
| quaternary_d5 | 1365 | spherical_code | 4 | 0.754 | 1.326 | 0 | 1 |
| quaternary_d5 | 1365 | spherical_code | 8 | 0.758 | 1.32 | 0 | 1 |
| quaternary_d5 | 1365 | leaf_sector | 2 | 0.0284 | 35.15 | 0 | 0.964 |
| quaternary_d5 | 1365 | random_direction | 8 | 0.341 | 2.93 | 0 | 0.992 |
| 8ary_d3 | 585 | spherical_code | 2 | 0.00739 | 135.3 | 0 | 0.227 |
| 8ary_d3 | 585 | spherical_code | 4 | 0.525 | 1.905 | 0 | 1 |
| 8ary_d3 | 585 | spherical_code | 8 | 0.724 | 1.382 | 0 | 1 |
| 8ary_d3 | 585 | leaf_sector | 2 | 0.00739 | 135.3 | 0 | 0.227 |
| 8ary_d3 | 585 | random_direction | 8 | 0.305 | 3.282 | 0 | 0.983 |
| 16ary_d2 | 273 | spherical_code | 2 | 0.00772 | 129.5 | 0 | 0.0992 |
| 16ary_d2 | 273 | spherical_code | 4 | 0.345 | 2.895 | 0 | 1 |
| 16ary_d2 | 273 | spherical_code | 8 | 0.647 | 1.546 | 0 | 1 |
| 16ary_d2 | 273 | leaf_sector | 2 | 0.00772 | 129.5 | 0 | 0.0992 |
| 16ary_d2 | 273 | random_direction | 8 | 0.277 | 3.607 | 0 | 0.966 |
| chain_64 | 64 | spherical_code | 2 | 1 | 1 | 0 | 1 |
| chain_64 | 64 | spherical_code | 4 | 1 | 1 | 0 | 1 |
| chain_64 | 64 | spherical_code | 8 | 1 | 1 | 0 | 1 |
| chain_64 | 64 | leaf_sector | 2 | 1 | 1 | 0 | 1 |
| chain_64 | 64 | random_direction | 8 | 0.568 | 1.76 | 0 | 1 |
| star_64 | 65 | spherical_code | 2 | 0.0885 | 11.3 | 0 | 0.0911 |
| star_64 | 65 | spherical_code | 4 | 0.533 | 1.876 | 0 | 1 |
| star_64 | 65 | spherical_code | 8 | 0.73 | 1.369 | 0 | 1 |
| star_64 | 65 | leaf_sector | 2 | 0.0885 | 11.3 | 0 | 0.0911 |
| star_64 | 65 | random_direction | 8 | 0.376 | 2.658 | 0 | 0.801 |
| star_512 | 513 | spherical_code | 2 | 0.0111 | 89.88 | 0 | 0.0113 |
| star_512 | 513 | spherical_code | 4 | 0.288 | 3.475 | 0 | 0.0374 |
| star_512 | 513 | spherical_code | 8 | 0.585 | 1.711 | 0 | 1 |
| star_512 | 513 | leaf_sector | 2 | 0.0111 | 89.88 | 0 | 0.0113 |
| star_512 | 513 | random_direction | 8 | 0.212 | 4.71 | 0 | 0.279 |
| caterpillar_d48_b3 | 145 | spherical_code | 2 | 0.664 | 1.506 | 0 | 1 |
| caterpillar_d48_b3 | 145 | spherical_code | 4 | 0.831 | 1.203 | 0 | 1 |
| caterpillar_d48_b3 | 145 | spherical_code | 8 | 0.831 | 1.203 | 0 | 1 |
| caterpillar_d48_b3 | 145 | leaf_sector | 2 | 0.577 | 1.732 | 0 | 1 |
| caterpillar_d48_b3 | 145 | random_direction | 8 | 0.469 | 2.131 | 0 | 1 |
| random_1500_deg4 | 1500 | spherical_code | 2 | 0.0388 | 25.76 | 0 | 0.996 |
| random_1500_deg4 | 1500 | spherical_code | 4 | 0.751 | 1.332 | 0 | 1 |
| random_1500_deg4 | 1500 | spherical_code | 8 | 0.754 | 1.326 | 0 | 1 |
| random_1500_deg4 | 1500 | leaf_sector | 2 | 0.114 | 8.783 | 0 | 0.997 |
| random_1500_deg4 | 1500 | random_direction | 8 | 0.374 | 2.673 | 0 | 0.997 |
| random_1500_deg16 | 1500 | spherical_code | 2 | 0.00953 | 104.9 | 0 | 0.857 |
| random_1500_deg16 | 1500 | spherical_code | 4 | 0.581 | 1.722 | 0 | 1 |
| random_1500_deg16 | 1500 | spherical_code | 8 | 0.712 | 1.405 | 0 | 1 |
| random_1500_deg16 | 1500 | leaf_sector | 2 | 0.0202 | 49.5 | 0 | 0.911 |
| random_1500_deg16 | 1500 | random_direction | 8 | 0.224 | 4.456 | 0 | 0.994 |
| random_1500_hetero | 1500 | spherical_code | 2 | 0.00216 | 463 | 0 | 0.727 |
| random_1500_hetero | 1500 | spherical_code | 4 | 0.395 | 2.529 | 0 | 0.981 |
| random_1500_hetero | 1500 | spherical_code | 8 | 0.569 | 1.758 | 0 | 0.983 |
| random_1500_hetero | 1500 | leaf_sector | 2 | 0.0139 | 71.73 | 0 | 0.852 |
| random_1500_hetero | 1500 | random_direction | 8 | 0.254 | 3.938 | 0 | 0.947 |
| binary_d12 | 8191 | spherical_code | 2 | 0.812 | 1.232 | 0 | 1 |
| binary_d12 | 8191 | spherical_code | 8 | 0.812 | 1.232 | 0 | 1 |

## Leaf-weighted against uniform placement, 2-d, τ = 2

| tree | uniform (spherical_code) distortion | leaf_sector distortion |
|---|---|---|
| binary_d4 | 1.182 | 1.182 |
| binary_d8 | 1.221 | 1.221 |
| ternary_d6 | 1.913 | 1.913 |
| quaternary_d5 | 35.15 | 35.15 |
| 8ary_d3 | 135.3 | 135.3 |
| 16ary_d2 | 129.5 | 129.5 |
| chain_64 | 1 | 1 |
| star_64 | 11.3 | 11.3 |
| star_512 | 89.88 | 89.88 |
| caterpillar_d48_b3 | 1.506 | 1.732 |
| random_1500_deg4 | 25.76 | 8.783 |
| random_1500_deg16 | 104.9 | 49.5 |
| random_1500_hetero | 463 | 71.73 |

The two are equal on complete trees and stars. On the irregular random trees leaf weighting is clearly better at this τ; on the caterpillar it is slightly worse; at each tree's certified τ (next table) the result is mixed. Only 2-d was tested.

## Certified minimum scale

The certificate checks that sibling subtree cones are disjoint and miss the parent direction.

| tree | construction | dim | certified τ | min ρ there | distortion there |
|---|---|---|---|---|---|
| binary_d4 | spherical_code | 2 | 0.6251 | 0.209 | 4.779 |
| binary_d4 | leaf_sector | 2 | 0.6251 | 0.209 | 4.779 |
| binary_d4 | spherical_code | 8 | 0.6251 | 0.209 | 4.779 |
| binary_d8 | spherical_code | 2 | 1.008 | 0.0745 | 13.43 |
| binary_d8 | leaf_sector | 2 | 1.008 | 0.0745 | 13.43 |
| binary_d8 | spherical_code | 8 | 1.008 | 0.0745 | 13.43 |
| ternary_d6 | spherical_code | 2 | 1.629 | 0.0481 | 20.79 |
| ternary_d6 | leaf_sector | 2 | 1.629 | 0.0481 | 20.79 |
| ternary_d6 | spherical_code | 8 | 1.174 | 0.443 | 2.257 |
| quaternary_d5 | spherical_code | 2 | 2.061 | 0.0378 | 26.43 |
| quaternary_d5 | leaf_sector | 2 | 2.061 | 0.0378 | 26.43 |
| quaternary_d5 | spherical_code | 8 | 1.255 | 0.501 | 1.996 |
| 8ary_d3 | spherical_code | 2 | 3.091 | 0.021 | 47.64 |
| 8ary_d3 | leaf_sector | 2 | 3.091 | 0.021 | 47.64 |
| 8ary_d3 | spherical_code | 8 | 1.192 | 0.436 | 2.291 |
| 16ary_d2 | spherical_code | 2 | 3.995 | 0.0122 | 82.06 |
| 16ary_d2 | leaf_sector | 2 | 3.995 | 0.0122 | 82.06 |
| 16ary_d2 | spherical_code | 8 | 0.9769 | 0.218 | 4.59 |
| chain_64 | spherical_code | 2 | 0.001 | 1 | 1 |
| chain_64 | leaf_sector | 2 | 0.001 | 1 | 1 |
| chain_64 | spherical_code | 8 | 0.001 | 1 | 1 |
| star_64 | spherical_code | 2 | 0.001 | 0.0491 | 20.38 |
| star_64 | leaf_sector | 2 | 0.001 | 0.0491 | 20.38 |
| star_64 | spherical_code | 8 | 0.001 | 0.562 | 1.78 |
| star_512 | spherical_code | 2 | 0.001 | 0.00614 | 163 |
| star_512 | leaf_sector | 2 | 0.001 | 0.00614 | 163 |
| star_512 | spherical_code | 8 | 0.001 | 0.401 | 2.494 |
| caterpillar_d48_b3 | spherical_code | 2 | 1.757 | 0.592 | 1.689 |
| caterpillar_d48_b3 | leaf_sector | 2 | 0.9968 | 0.418 | 2.391 |
| caterpillar_d48_b3 | spherical_code | 8 | 1.31 | 0.723 | 1.383 |
| random_1500_deg4 | spherical_code | 2 | 2.17 | 0.305 | 3.283 |
| random_1500_deg4 | leaf_sector | 2 | 2.136 | 0.236 | 4.232 |
| random_1500_deg4 | spherical_code | 8 | 1.362 | 0.554 | 1.806 |
| random_1500_deg16 | spherical_code | 2 | 3.096 | 0.2 | 4.997 |
| random_1500_deg16 | leaf_sector | 2 | 2.941 | 0.265 | 3.774 |
| random_1500_deg16 | spherical_code | 8 | 1.483 | 0.582 | 1.717 |
| random_1500_hetero | spherical_code | 2 | 4.144 | 0.373 | 2.681 |
| random_1500_hetero | leaf_sector | 2 | 3.506 | 0.329 | 3.036 |
| random_1500_hetero | spherical_code | 8 | 1.874 | 0.523 | 1.913 |
| binary_d12 | spherical_code | 2 | 1.061 | — | — |
| binary_d12 | spherical_code | 8 | 1.061 | — | — |

**The certificate guarantees separation, not low distortion.** Stars and chains certify at τ = 0.001 (leaves have zero-width cones) while stars can still distort heavily. Use it as a safety check, never as a quality criterion.
