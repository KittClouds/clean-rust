# TRANSIT · GREENFIELD I · Heterogeneous Multi-Hop Acquisition & Hard-Distractor Discrimination

## 1. Real 384D -> 768D -> 768D Heterogeneous AST 2-Hop Path (`h0_scale`: `BGE -> Gemma -> Jina`)

Evaluated across `N_te = 425` document-disjoint 2-hop `ast_child_to_parent` chains (`5,040` Jina target pool, random chance `R@10 = 0.0020`):

| Acquisition Route | Target Cos | R@5 | R@10 | MRR |
| --- | --- | --- | --- | --- |
| Symbolic AST 2-hop pointer rail (exact graph edge) | - | - | **1.000** (fanout 1.0) | - |
| Jina Identity baseline | 0.3867 | 0.0118 | 0.0259 | 0.0129 |
| `BGE(384) -> Gemma(768) -> Jina(768)` Composed Affine | 0.6393 | 0.0000 | 0.0306 | 0.0172 |
| `BGE(384) -> Gemma(768) -> Jina(768)` Step Reset-Renorm | 0.6420 | 0.0024 | 0.0376 | 0.0200 |
| `BGE(384) -> Jina(768)` Direct Ridge | 0.6453 | 0.0071 | **0.0612** | 0.0258 |
| `Jina -> Jina` 2-hop Composed | 0.6451 | 0.0024 | 0.0518 | 0.0221 |

**Finding:** Cross-dimensional 2-hop composition works (`18.8x` above random `R@10`), but AST structure traversal is strictly governed by exact symbolic edges (`1.000` recall at fanout `1.0`), reserving continuous channels for unlinked cross-producer retrieval.

## 2. Zero-Shot Hard Distractor Disambiguation (`fresh_holdout`, `N = 32`)

Channels trained on `factorial_corpus` applied zero-shot to unseen entities + unseen causal templates (`fresh_holdout_corpus` with explicit same-entity `distractor` decoys):

- **Gemma:** Identity beats explicit same-entity distractor **`0.000` (`0/32`)** and scores `R@1 = 0.0000` (`MRR 0.1440`). Learned `affine_zero_shot` beats explicit distractor **`0.9062` (`29/32`)**, lifting **`R@1` from `0.0000 -> 0.1875`** and **`MRR` from `0.1440 -> 0.2879`**!
- **Jina:** Identity beats distractor **`0.000`** (`R@1 = 0.0000`); `affine_zero_shot` beats distractor **`0.7188`**, lifting `R@1 -> 0.0312` (`R@10` drops `0.7812 -> 0.1562` as global entity similarity trades off for role separation).
