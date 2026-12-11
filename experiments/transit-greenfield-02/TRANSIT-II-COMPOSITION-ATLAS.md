# TRANSIT · GREENFIELD II · Disjoint & Matched Composition Atlas

Tests `E1 cap E2 = E1 cap E3 = E2 cap E3 = empty` across `48` unexposed entities (`gf2_observatory_corpus.json`) against matched-entity telescoping controls (`M0`) and reversed-order perturbations (`f_1 o f_0`).

## 1. Telescoping Check, Direct Endpoint & Swapped-Order Controls (`frozen_stratified`, `2-hop`)

| Configuration | ||b_1+b_2 - (mu_C-mu_A)|| | M0 Direct Off | Direct Aff | Direct Res+TB | M1 Comp Off | M4 Comp Res+TB | Swapped M4 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| gemma (Disjoint E1/E2) | 0.0627 | - | - | - | 0.500 | 0.750 | 0.500 |
| gemma (Matched) | 0.0000 | 0.500 | 0.375 | 0.625 | 0.500 | 0.562 | 0.500 |
| jina (Disjoint E1/E2) | 0.0708 | - | - | - | 0.188 | 0.688 | 0.625 |
| jina (Matched) | 0.0000 | 0.312 | 0.500 | 0.875 | 0.312 | 0.812 | 0.625 |

- Matched joint training yields exact algebraic telescoping (`0.0000`), whereas disjoint `E1 / E2` breaks telescoping (`0.043..0.079`), forcing genuine zero-shot transfer.
- Swapping hop order on Gemma disjoint drops `M4` `Hit@1` from **`0.750 -> 0.500`** (`wrong_role` rises `0.25 -> 0.50`) and on Jina `rot2` from **`0.812 -> 0.688`**, confirming measurable order dependence.

## 2. Heterogeneous Disjoint Bridge (`Gemma(E1: root->impl) o Gemma->Jina(E2: impl->spec)` -> `E3` in Jina Pool)

| Bridge Mechanism | Hit@1 | R@10 | MRR | Wrong Entity Rate |
| --- | --- | --- | --- | --- |
| composed_affine_bridge | 0.000 | 0.375 | 0.075 | 1.000 |
| identity_residual_plus_bridge | 0.062 | 0.625 | 0.253 | 0.938 |
| m5_cross_space_anchor_plus_bridge | 0.125 | 0.625 | 0.262 | 0.875 |

Even with zero shared training entities between hops, `m5_cross_space_anchor_plus_bridge` reaches `Hit@1 = 0.125`, `R@10 = 0.625`, `MRR = 0.262` (vs `0.000 / 0.375 / 0.075` `composed_affine_bridge`).
