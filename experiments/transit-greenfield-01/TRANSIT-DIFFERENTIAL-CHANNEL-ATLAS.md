# TRANSIT · GREENFIELD I · T04 Differential Paired Log-Map Atlas

Paired anchor-relative log-map covariance `M_r^{tan}` comparing `(log_{x_0}(x_i), log_{y_0}(y_i))` across sibling instances inside the same document (`h0_scale`) or entity (`observatory`).

## 1. Empirical Contrast

- On **`observatory:root->impl->spec`**, paired tangent variations exhibit **very low effective rank (`1.71` Gemma, `1.86` Jina)** and high held-out directional coherence (`0.9230` vs null `0.7096` on Gemma, `+0.2134` gain; `0.6721` vs `0.5369` on Jina, `+0.1352` gain).
- On **`h0_scale` AST documents**, within-document section shifts span `16.9..33.9` effective rank and add only `+0.022..+0.031` above same-document random tangent permutations.

| Population / Path | N_tan | Tangent Cos | Shuffled Null Cos | EffRank | Top SV |
| --- | --- | --- | --- | --- | --- |
| h0_scale:parent_to_child_2hop:gemma | 1160 | 0.3228 | 0.2935 | 24.72 | 1.2872 |
| h0_scale:child_to_parent_2hop:gemma | 1160 | 0.4121 | 0.3892 | 20.28 | 1.7944 |
| h0_scale:parent_to_child_2hop:jina | 1160 | 0.2896 | 0.2591 | 33.88 | 1.1393 |
| h0_scale:child_to_parent_2hop:jina | 1160 | 0.3294 | 0.3049 | 30.58 | 1.4593 |
| h0_scale:parent_to_child_2hop:bge384 | 1160 | 0.2955 | 0.2703 | 20.42 | 1.0057 |
| h0_scale:child_to_parent_2hop:bge384 | 1160 | 0.3855 | 0.3613 | 16.93 | 1.3327 |
| observatory:root->impl->spec:gemma | 36 | 0.9230 | 0.7096 | 1.71 | 0.3811 |
| observatory:root->impl->spec:jina | 36 | 0.6721 | 0.5369 | 1.86 | 0.1325 |
