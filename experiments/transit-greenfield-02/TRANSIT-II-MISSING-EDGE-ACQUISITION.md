# TRANSIT · GREENFIELD II · Symbiotic Missing-Edge Acquisition (`R@10`)

Evaluates continuous recruitment on masked structural (`h0_scale`), V3 lineage (`kammi_research_graph`), and role-chain (`gf2_observatory`) edges without modifying authoritative graphs.

## 1. Masked AST & Kammi V3 Lineage Retrieval (`R@10`)

| Task / Scope | Symbolic Masked | Cosine | M1 Offset | M2 Affine | M3 OrthRes | M5 Factored |
| --- | --- | --- | --- | --- | --- | --- |
| ast_sibling_gemma (full 5040) | 0.000 | 0.4102 | 0.4286 | 0.0944 | 0.4273 | 0.2215 |
| ast_sibling_gemma (doc-scoped) | 0.000 | 0.8453 | 0.8506 | 0.7471 | 0.8611 | 0.8126 |
| ast_sibling_jina (full 5040) | 0.000 | 0.3906 | 0.3971 | 0.0629 | 0.3919 | 0.2385 |
| ast_sibling_jina (doc-scoped) | 0.000 | 0.8598 | 0.8663 | 0.7942 | 0.8676 | 0.8545 |
| ast_child_to_parent_gemma (full 5040) | 0.000 | 0.0649 | 0.1292 | 0.1596 | 0.1774 | 0.1538 |
| ast_child_to_parent_gemma (doc-scoped) | 0.000 | 0.4627 | 0.5809 | 0.7687 | 0.6424 | 0.6636 |
| ast_child_to_parent_jina (full 5040) | 0.000 | 0.1010 | 0.1481 | 0.0959 | 0.1734 | 0.1665 |
| ast_child_to_parent_jina (doc-scoped) | 0.000 | 0.5522 | 0.6332 | 0.8152 | 0.6894 | 0.7532 |
| kammi_produced_gemma (304 V3) | 0.000 | 0.3636 | 0.6136 | 0.0455 | 0.6136 | 0.1364 |
| kammi_produced_jina (304 V3) | 0.000 | 0.5455 | 0.7045 | 0.0455 | 0.5909 | 0.2727 |
| kammi_derived_from_gemma (304 V3) | 0.000 | 1.0000 | 1.0000 | 0.0000 | 1.0000 | 0.4500 |
| kammi_derived_from_jina (304 V3) | 0.000 | 1.0000 | 1.0000 | 0.0000 | 1.0000 | 0.4000 |

- On `h0_scale:ast_child_to_parent`, **`M3_orth_res_k1`** lifts full-pool `R@10` from `0.0649 -> 0.1774` (`2.73x` Gemma cosine) and `0.1010 -> 0.1734` (`Jina`); inside `doc_scoped`, `M2_affine` (`0.7687 / 0.8152`) and `M5` (`0.6636 / 0.7532`) excel.
- On `kammi_produced` (`campaign_disjoint`), `M1` & `M3` lift `R@10` from **`0.3636 -> 0.6136` (`Gemma`, `MRR 0.302`)** and **`0.5455 -> 0.7045` (`Jina`, `MRR 0.328`)**, whereas noisy `M2`/`M5` drop below plain cosine.

## 2. Symbiotic Masking Curve (`gf2_observatory` 2-hop `E3`)

| Masking Rate | Symbolic Only | Symbiotic + Cosine | Symbiotic + OrthRes | Symbiotic + M5 |
| --- | --- | --- | --- | --- |
| mask_0pct | 1.00 | 1.00 | 1.00 | 1.00 |
| mask_25pct | 0.75 | 0.75 | 1.00 | 1.00 |
| mask_50pct | 0.50 | 0.50 | 1.00 | 1.00 |
| mask_75pct | 0.25 | 0.25 | 1.00 | 1.00 |
| mask_100pct | 0.00 | 0.00 | 1.00 | 1.00 |
