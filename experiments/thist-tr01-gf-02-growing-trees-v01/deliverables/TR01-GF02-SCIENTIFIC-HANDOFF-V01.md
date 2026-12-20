# TR01-GF02-SCIENTIFIC-HANDOFF-V01

**Terminal disposition for R00 + R01**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

**Disposition: `R00_REPRODUCED__R01_COMPLETE_WITHIN_SCOPE__HOLD__NO_PROMOTION`.** No superiority claim beyond the measured scope. No production change, no protected evaluation, no deployment.

## The seven questions

**1. What was wrong with the original hybrid?** Its hierarchy coordinate was `r(depth)·u`: the same direction again. It could only re-weight cosine by heading level and byte offset, knew nothing of branches or parents, put 444 of 5040 spans on the origin, built queries with a different radial map from documents, and followed the heading tree less closely than plain cosine does. Its coordinate operators also rewrite the semantic channel. All recorded numbers reproduce (1220 metric cells, 0 mismatches).

**2. What behaviour is worth preserving?** The untouched semantic anchor; exact cosine as a fallback; the stable radial/angular form; and the idea that a light structural prior can help, stated as a prior.

**3. Do independent coordinates express hierarchy?** Yes, when built from topology with enough scale and dimension. On the joined H0-SCALE heading tree (8488 nodes), 8-d at τ = 2 gives min ρ 0.582, distortion 1.72, neighbour MAP 1. Per document, median distortion 1.18. It expresses the hierarchy it is given; it does not add to it.

**4. Which construction regimes are stable?** Spherical-code directions with the dimension raised as degree grows (8 was enough for both real trees, whose largest degree is 469 at the synthetic root) and τ of about 2 (the certified minimum guarantees separation only); chains are exact at any τ. In the plane at τ = 2, the chain, the binary and ternary trees and the caterpillar stayed below distortion 2; the trees with four or more children, the stars and the random trees did not.

**5. Precision against distortion?** Distortion falls as τ grows; the radius a global coordinate must hold grows as τ × depth. Global f32 and f64 coordinates fail on deep trees. Local frames stayed within 5.7e-14 of the high-precision reference across every configuration.

**6. Are local frames worthwhile?** Yes for correctness at depth. Not for speed or memory in their present form: slower per pair, and larger than global f64 unless directions come from a codebook.

**7. Which organs advance to R02?** The tree validator and refusal rules; spherical-code local frames; the log-domain distance; the frame/membership type with explicit incompatibility; the product-metric interface; the certificate as a check.

## Candidate disposition matrix

| candidate | disposition | reason |
|---|---|---|
| A0 exact cosine | keep as reference | frozen semantic anchor |
| A1 historical hybrid p = r(h)·u | do not advance; keep frozen as reference | coordinate is a radius re-weighting |
| A2 cosine + scalar depth | keep as control | honest form of the depth prior |
| A3 constant radius | keep as control | equals cosine |
| A4 stable radial/angular form | keep as reference kernel | matches historical ranks |
| A5 exact tree distance | keep as authoritative reference | what coordinates are judged against |
| spherical-code local frames | advance to R02 | dimension-general, accurate at depth |
| log-domain polar distance + rescaled composition | advance to R02 | no depth overflow |
| equal_slot (planar) | reference only | collapses at small τ, fails at high degree |
| leaf_sector | hold for R02 | clear 2-d gain on irregular trees at τ = 2; untested above 2-d |
| random directions | control only |  |
| separation certificate | advance as a safety check only | does not bound distortion |
| global f32 coordinates | reject for hierarchy storage | fails at depth |
| global f64 coordinates | shallow trees only | fails beyond moderate radius |
| product metric D² = αθ² + β(d_H/τ)² | advance as interface; weights uncalibrated | explicit missingness |
| anchor acquired from cosine top-1 | hold (exploratory) | no confirmatory evidence |
| product_manifold.rs distance | do not advance | identifier-dependent |
| ANN Poincaré kernel near boundary | do not reuse for deep coordinates | product clamp |

## Suggested R02 questions (not authorised)

- Subtree relocation: in local frames, moving a subtree changes one edge frame. What does it do to sibling separation at the new parent, and to relations with nodes outside the subtree?
- A direction codebook with exact parity, to make local frames smaller than global f64.
- Degree-adaptive edge scale against a declared per-edge target.
- Leaf-weighted direction allocation above 2-d.
- Whether the structural factor helps any task for which the exact tree distance cannot be used directly (for example a fixed-width index).

## Scope limits

Two heading-tree corpora from one repository and one embedder; 20 and 24 dev queries; no independent review; no latency qualification; real hierarchies other than heading trees not evaluated. Wall time of the recorded run: 1191 s on CPU; largest peak working set 1372 MiB.
