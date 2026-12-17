# TR01-R01-STRUCTURAL-ANATOMY-V01

**How an independent structural coordinate behaves, on the 121-node reference**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

## The builder

Coordinates come from topology and declared edge lengths only. Each node stores one local edge frame (unit direction in its parent's frame, plus length τ = √c·ℓ). Placing a child is a boost by τ followed by a reflection onto the chosen direction; the parent is then always at −e1 in the child's frame, so sibling and incoming directions are separated by construction. Sibling order is derived from subtree shape, never from identifiers. Distances are evaluated in the frame of the lowest common ancestor.

Controls that pass (9 tests): malformed, cyclic, multi-parent, forest and non-positive-weight refusal; dimension and scale refusal; exact edge lengths; sibling distance `cosh d = 1 + 2 sinh²τ sin²(θ/2)`; agreement with global coordinates when shallow; invariance to identifiers and input order; path-incidence squared distance = tree distance; certificate ⇒ no collision; missing/incompatible structure refusal; DAG projection accounting.

## Reference: complete ternary tree, 121 nodes, 7,260 pairs, planar parent-slot placement

ρ = d_H / (τ·d_T). Exact edge lengths make ρ ≤ 1, so there is no expansion, only contraction.

| τ | min ρ | distortion max/min ρ | collisions | sibling ρ | neighbour MAP | ancestor monotonicity | certificate slack | f32 global max |Δd| | f32 pairs outside ball |
|---|---|---|---|---|---|---|---|---|---|
| 0.001 | 4.575e-08 | ∞ | 45 | 0.8063 | 0.2427 | 0.8431 | -4.71 | 2.278e-10 | 0 |
| 0.01 | 4.575e-06 | 2.186e+05 | 0 | 0.8063 | 0.2427 | 0.8431 | -4.69 | 2.347e-09 | 0 |
| 0.1 | 0.0004501 | 2222 | 0 | 0.8067 | 0.2427 | 0.8431 | -4.49 | 2.924e-08 | 0 |
| 0.25 | 0.002557 | 391 | 0 | 0.8087 | 0.233 | 0.8431 | -4.19 | 7.22e-08 | 0 |
| 0.5 | 0.00152 | 657.9 | 0 | 0.8156 | 0.2679 | 0.8431 | -4.19 | 2.046e-07 | 0 |
| 1 | 0.01793 | 55.77 | 0 | 0.8392 | 0.5053 | 0.8824 | -2.99 | 7.321e-07 | 0 |
| 1.5 | 0.2325 | 4.3 | 0 | 0.8669 | 1 | 1 | 0.219 | 8.576e-06 | 0 |
| 2 | 0.5879 | 1.701 | 0 | 0.8913 | 1 | 1 | 0.867 | 6.119e-05 | 0 |
| 2.5 | 0.7172 | 1.394 | 0 | 0.9102 | 1 | 1 | 1.18 | 0.0003637 | 0 |
| 3 | 0.7831 | 1.277 | 0 | 0.9243 | 1 | 1 | 1.35 | 0.0029 | 0 |
| 4 | 0.8493 | 1.177 | 0 | 0.9428 | 1 | 1 | 1.49 | 0.1168 | 0 |
| 6 | 0.9032 | 1.107 | 0 | 0.9619 | 1 | 1 | 1.56 | 11.31 | 5369 |
| 8 | 0.9277 | 1.078 | 0 | 0.9714 | 1 | 1 | 1.57 | 26.46 | 3690 |
| 12 | 0.9519 | 1.051 | 0 | 0.9809 | 1 | 1 | 1.57 | 58.37 | 5720 |

An independent 80-digit construction by Möbius addition (no shared code) agrees with the builder; largest relative difference in min ρ is 1.9e-13. The figures also match the Scientist's reported values at τ = 0.5, 1, 2, 3, 4.

## Why small scales contract everything

As τ → 0 the hyperbolic plane looks flat, and the parent-slot placement of a ternary tree turns by multiples of 90°: it becomes a walk on a square lattice, which revisits sites. The matched flat construction with the same directions has **84** coincident pairs. Hyperbolic volume only separates the branches once τ is large enough for a child's cone to shrink: the boost maps a boundary half-angle β to γ with `tan(γ/2) = e^(−τ) tan(β/2)`. Curvature is not a separate lever: only τ = √c·ℓ matters (c = 4, ℓ = 1 gives the same geometry as c = 1, ℓ = 2, with distances divided by √c).

## Matched controls (same pairs)

| tree | control | dim | τ | min ρ | distortion | collisions |
|---|---|---|---|---|---|---|
| ternary_d4 | euclidean_same_directions | 2 | 1 | 0 | ∞ | 84 |
| ternary_d4 | euclidean_same_directions | 2 | 4 | 0 | ∞ | 84 |
| ternary_d4 | exact_tree | — | — | 1 | 1 | 0 |
| ternary_d4 | path_incidence_plain_euclidean | — | — | 0.354 | 2.828 | 0 |
| ternary_d4 | scalar_depth | — | — | 0 | ∞ | 3630 |
| ternary_d4 | topology_shuffled_positions | 2 | 1 | 0.0154 | 465 | 0 |
| ternary_d4 | topology_shuffled_positions | 2 | 4 | 0.125 | 60.77 | 0 |
| ternary_d4 | euclidean_same_directions | 8 | 1 | 4.98e-17 | ∞ | 18 |
| ternary_d4 | topology_shuffled_positions | 8 | 1 | 0.125 | 51.97 | 0 |
| ternary_d4 | euclidean_same_directions | 8 | 4 | 4.98e-17 | ∞ | 18 |
| ternary_d4 | topology_shuffled_positions | 8 | 4 | 0.125 | 58.71 | 0 |
| binary_d8 | exact_tree | — | — | 1 | 1 | 0 |
| binary_d8 | path_incidence_plain_euclidean | — | — | 0.25 | 4 | 0 |
| binary_d8 | scalar_depth | — | — | 0 | ∞ | 43435 |
| binary_d8 | euclidean_same_directions | 2 | 1 | 0 | ∞ | 1226 |
| binary_d8 | topology_shuffled_positions | 2 | 1 | 0.0331 | 405.5 | 0 |
| binary_d8 | euclidean_same_directions | 2 | 4 | 0 | ∞ | 1226 |
| binary_d8 | topology_shuffled_positions | 2 | 4 | 0.0625 | 240.2 | 0 |
| binary_d8 | euclidean_same_directions | 8 | 1 | 2.13e-17 | ∞ | 1226 |
| binary_d8 | topology_shuffled_positions | 8 | 1 | 0.0331 | 405.5 | 0 |
| binary_d8 | euclidean_same_directions | 8 | 4 | 2.13e-17 | ∞ | 1226 |
| binary_d8 | topology_shuffled_positions | 8 | 4 | 0.0625 | 240.2 | 0 |
| random_1500_deg4 | exact_tree | — | — | 1 | 1 | 0 |
| random_1500_deg4 | path_incidence_plain_euclidean | — | — | 0.189 | 5.292 | 0 |
| random_1500_deg4 | scalar_depth | — | — | 0 | ∞ | 158296 |
| random_1500_deg4 | euclidean_same_directions | 2 | 1 | 0 | ∞ | 66 |
| random_1500_deg4 | topology_shuffled_positions | 2 | 1 | 0.00128 | 1.298e+04 | 0 |
| random_1500_deg4 | euclidean_same_directions | 2 | 4 | 0 | ∞ | 66 |
| random_1500_deg4 | topology_shuffled_positions | 2 | 4 | 0.0417 | 475.4 | 0 |
| random_1500_deg4 | euclidean_same_directions | 8 | 1 | 8.68e-17 | ∞ | 8 |
| random_1500_deg4 | topology_shuffled_positions | 8 | 1 | 0.0417 | 408.9 | 0 |
| random_1500_deg4 | euclidean_same_directions | 8 | 4 | 8.68e-17 | ∞ | 8 |
| random_1500_deg4 | topology_shuffled_positions | 8 | 4 | 0.0417 | 503.7 | 0 |

Path-incidence vectors give tree distance exactly as **squared** Euclidean distance; as a plain Euclidean metric they distort. Exact tree distance is the reference every other row is judged against.
