# TRANSIT · GREENFIELD I · Path Composition, Affine Transport & Compression Atlas

Evaluation of Pass II multi-hop path compilation, step renorm vs unnormalized affine composition, directional exponential exits, and FP16/rank truncation.

## 1. Observatory 2/3/4-Hop Role Chains & Cross-Producer Bridge

- **Key mechanistic trade-off discovered:** Composing full ridge matrices learned from `N = 36` chains collapses entity-specific variation into template subspaces (`composed_affine R@10 = 0.000..0.042`), whereas **`composed_mean_offset`** (`I + sum_h shift_h`) preserves `768D` entity identity (`R@10 = 1.000` on Gemma 2/3/4-hop, `R@5 = 1.000` at 3/4-hop!). Conversely, ordinary `identity` fails almost completely at wrong-role disambiguation (`0.000..0.042` Gemma), whereas **`composed_affine` achieves `0.917..1.000` wrong-role rejection** (including cross-producer `Gemma -> Jina`).

| Chain / Bridge | Identity | Direct Aff | Comp Aff | Comp Reset | Comp MeanOff | Reset R@10 | Beats Wrong Role |
| --- | --- | --- | --- | --- | --- | --- | --- |
| gemma (2hop) | 0.6296 | 0.6444 | 0.6224 | 0.6256 | 0.7402 (R@10=1.000) | 0.042 | 1.000 |
| gemma (3hop) | 0.6365 | 0.7021 | 0.6684 | 0.6707 | 0.8070 (R@10=1.000) | 0.000 | 1.000 |
| gemma (4hop) | 0.6617 | 0.6944 | 0.6623 | 0.6630 | 0.8198 (R@10=1.000) | 0.000 | 1.000 |
| jina (2hop) | 0.7360 | 0.6481 | 0.6324 | 0.6346 | 0.7742 (R@10=0.417) | 0.000 | 0.917 |
| jina (3hop) | 0.7855 | 0.6523 | 0.6263 | 0.6277 | 0.8538 (R@10=1.000) | 0.000 | 1.000 |
| jina (4hop) | 0.7961 | 0.6600 | 0.6325 | 0.6322 | 0.8526 (R@10=0.958) | 0.042 | 0.917 |
| gemma->jina_3hop_bridge (2hop) | - | 0.6435 | 0.6305 | 0.6324 | - | 0.000 | 0.917 |
| gemma->jina_3hop_bridge (3hop) | - | 0.6461 | 0.6254 | 0.6262 | - | 0.000 | 1.000 |
| gemma->jina_3hop_bridge (4hop) | - | 0.6550 | 0.6322 | 0.6315 | - | 0.042 | 0.917 |

## 2. Rank & FP16 Compression Sweep (`factorial root_concept -> impl` Gemma)

| Rank r | Cos Mean | MRR | F32 Bytes | F16 Bytes | Max F16 Cos Drift |
| --- | --- | --- | --- | --- | --- |
| rank_4 | 0.53428 | 0.00349 | 30720 | 15360 | 2.67e-08 |
| rank_8 | 0.53888 | 0.00404 | 55296 | 27648 | 2.77e-08 |
| rank_16 | 0.55492 | 0.00586 | 104448 | 52224 | 2.57e-08 |
| rank_32 | 0.56187 | 0.00648 | 202752 | 101376 | 2.71e-08 |
| rank_64 | 0.56192 | 0.00648 | 399360 | 199680 | 2.69e-08 |
| rank_128 | 0.56191 | 0.00648 | 792576 | 396288 | 2.82e-08 |
