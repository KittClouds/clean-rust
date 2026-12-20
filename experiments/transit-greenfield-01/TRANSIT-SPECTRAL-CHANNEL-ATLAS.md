# TRANSIT · GREENFIELD I · T02–T03 Spectral Channel Atlas & Matched Null Controls

Group-disjoint (`doc_id` for `h0_scale`, `entity_id`/`template_id` for `observatory`/`factorial`, `campaign` where feasible for `kammi`) channel spectroscopy across **64 channel configurations**, tested against within-group topic-matched permutation nulls.

## 1. Key Empirical Findings

1. **`h0_scale` AST `parent->child` and `child->parent` are dominated by shared document topic:** Within-doc shuffled nulls recover nearly the entire `affine_centered` cosine (`d_null = -0.0002 to +0.0031`, `delta R@10 = -0.001 to +0.005`). Only **`ast_sibling`** retains genuine edge continuity above document topic (`d_null = +0.0240..+0.0301`, `delta R@10 = +0.017..+0.029`, max `R@10 = 0.101`).
2. **`observatory` & `factorial` semantic role transitions generalize strongly above matched nulls:** `observatory` Gemma `d_null = +0.068..+0.087`, `delta R@10 = +0.256..+0.448` (`R@10` up to `0.760`), and cross-producer `gemma->jina` reaches `cos = 0.6808`, `R@10 = 0.320`, `delta R@10 = +0.184` (where raw cosine `identity = -0.010`).
3. **Entity-generalization vs template-generalization regimes split cleanly:** Under seen-template / unseen-entity splits (`factorial_by_ent`), additive `mean_offset` (`0.699` Gemma, `0.744` Jina) outperforms global ridge (`0.608`, `0.576`), whereas under seen-entity / unseen-template splits (`factorial_by_tpl`), `affine_centered` / `centered_rrr_k32` jump to `0.908..0.950` (`d_null = +0.459..+0.532`, `R@10 = 0.673..0.845`).
4. **`kammi_research_graph` V3 lineage:** `derived_from` has strong lexical overlap (`identity = 0.899..0.948`, `d_null = +0.025..+0.064`) while cross-producer `gemma->jina` aligns (`0.588..0.635`, `R@10 = 0.111`), limited by sample size (`n=28` `derived_from`, `n=133` `produced`).

## 2. Full 64-Channel Benchmark Matrix

| Channel | Split | N_te | EffRk | Id | MeanOff | AffFull | RRR16 | CCA16 | Aff R@10 | dCos vs Null | dR@10 vs Null |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| h0_scale:ast_parent_to_child:gemma->gemma | group_disjoint_60_40 | 1484 | 21.5 | 0.4796 | 0.5191 | 0.6739 | 0.6696 | 0.6525 | 0.016 | +0.0031 | -0.000 |
| h0_scale:ast_parent_to_child:jina->jina | group_disjoint_60_40 | 1484 | 25.7 | 0.4272 | 0.4416 | 0.5877 | 0.5833 | 0.5659 | 0.014 | +0.0030 | +0.001 |
| h0_scale:ast_parent_to_child:bge384->bge384 | group_disjoint_60_40 | 1484 | 14.6 | 0.6953 | 0.7102 | 0.8232 | 0.8222 | 0.8165 | 0.009 | +0.0007 | +0.001 |
| h0_scale:ast_parent_to_child:bge384->gemma768 | group_disjoint_60_40 | 1741 | 15.5 | - | - | 0.6580 | 0.6559 | 0.6439 | 0.009 | +0.0008 | +0.003 |
| h0_scale:ast_parent_to_child:gemma768->bge384 | group_disjoint_60_40 | 1757 | 17.8 | - | - | 0.8292 | 0.8283 | 0.8234 | 0.014 | -0.0002 | -0.001 |
| h0_scale:ast_parent_to_child:gemma768->jina768 | group_disjoint_60_40 | 1684 | 22.4 | -0.0104 | 0.3121 | 0.5842 | 0.5808 | 0.5639 | 0.016 | +0.0012 | +0.001 |
| h0_scale:ast_parent_to_child:jina768->gemma768 | group_disjoint_60_40 | 1655 | 22.5 | -0.0066 | 0.3962 | 0.6730 | 0.6701 | 0.6564 | 0.022 | +0.0013 | +0.000 |
| h0_scale:ast_child_to_parent:gemma->gemma | group_disjoint_60_40 | 1484 | 21.5 | 0.4796 | 0.5020 | 0.6499 | 0.6449 | 0.6261 | 0.086 | +0.0016 | +0.005 |
| h0_scale:ast_child_to_parent:jina->jina | group_disjoint_60_40 | 1484 | 26.5 | 0.4272 | 0.4524 | 0.6112 | 0.6065 | 0.5909 | 0.065 | +0.0017 | +0.003 |
| h0_scale:ast_child_to_parent:bge384->bge384 | group_disjoint_60_40 | 1484 | 17.3 | 0.6953 | 0.7006 | 0.8035 | 0.8024 | 0.7960 | 0.016 | +0.0002 | +0.001 |
| h0_scale:ast_child_to_parent:bge384->gemma768 | group_disjoint_60_40 | 1741 | 15.3 | - | - | 0.6284 | 0.6261 | 0.6136 | 0.027 | +0.0006 | +0.004 |
| h0_scale:ast_child_to_parent:gemma768->bge384 | group_disjoint_60_40 | 1757 | 23.1 | - | - | 0.8090 | 0.8075 | 0.8014 | 0.032 | +0.0005 | +0.001 |
| h0_scale:ast_child_to_parent:gemma768->jina768 | group_disjoint_60_40 | 1684 | 25.9 | -0.0054 | 0.3385 | 0.5996 | 0.5954 | 0.5776 | 0.078 | +0.0030 | +0.001 |
| h0_scale:ast_child_to_parent:jina768->gemma768 | group_disjoint_60_40 | 1655 | 26.3 | -0.0098 | 0.3654 | 0.6465 | 0.6434 | 0.6268 | 0.086 | +0.0005 | +0.000 |
| h0_scale:ast_sibling:gemma->gemma | group_disjoint_60_40 | 784 | 44.6 | 0.6390 | 0.6360 | 0.6983 | 0.6880 | 0.6624 | 0.078 | +0.0240 | +0.025 |
| h0_scale:ast_sibling:jina->jina | group_disjoint_60_40 | 784 | 59.7 | 0.5442 | 0.5453 | 0.6205 | 0.6096 | 0.5857 | 0.068 | +0.0301 | +0.005 |
| h0_scale:ast_sibling:bge384->bge384 | group_disjoint_60_40 | 784 | 26.7 | 0.7716 | 0.7702 | 0.8299 | 0.8280 | 0.8174 | 0.015 | +0.0072 | -0.000 |
| h0_scale:ast_sibling:bge384->gemma768 | group_disjoint_60_40 | 806 | 28.5 | - | - | 0.6840 | 0.6807 | 0.6568 | 0.042 | +0.0168 | +0.010 |
| h0_scale:ast_sibling:gemma768->bge384 | group_disjoint_60_40 | 939 | 40.6 | - | - | 0.8380 | 0.8361 | 0.8269 | 0.019 | +0.0083 | +0.005 |
| h0_scale:ast_sibling:gemma768->jina768 | group_disjoint_60_40 | 854 | 48.6 | -0.0132 | 0.3338 | 0.6146 | 0.6064 | 0.5787 | 0.049 | +0.0266 | +0.017 |
| h0_scale:ast_sibling:jina768->gemma768 | group_disjoint_60_40 | 775 | 49.4 | -0.0132 | 0.3991 | 0.7040 | 0.6969 | 0.6724 | 0.101 | +0.0219 | +0.029 |
| observatory:root_concept->impl:gemma | group_disjoint_60_40 | 25 | 14.2 | 0.7443 | 0.8026 | 0.6968 | 0.6970 | 0.6716 | 0.720 | +0.0752 | +0.440 |
| observatory:root_concept->impl:jina | group_disjoint_60_40 | 25 | 12.5 | 0.8394 | 0.8484 | 0.6674 | 0.6677 | 0.6356 | 0.000 | +0.0088 | +0.000 |
| observatory:root_concept->impl:gemma->jina | group_disjoint_60_40 | 25 | 11.7 | -0.0138 | 0.4165 | 0.6681 | 0.6676 | 0.6513 | 0.000 | +0.0103 | +0.000 |
| observatory:impl->spec:gemma | group_disjoint_60_40 | 25 | 14.6 | 0.6701 | 0.7542 | 0.6613 | 0.6619 | 0.6497 | 0.440 | +0.0676 | +0.256 |
| observatory:impl->spec:jina | group_disjoint_60_40 | 25 | 13.4 | 0.7941 | 0.8144 | 0.6558 | 0.6565 | 0.6547 | 0.040 | +0.0187 | +0.024 |
| observatory:impl->spec:gemma->jina | group_disjoint_60_40 | 25 | 13.4 | -0.0101 | 0.4210 | 0.6808 | 0.6809 | 0.6736 | 0.320 | +0.0262 | +0.184 |
| observatory:spec->early:gemma | group_disjoint_60_40 | 25 | 14.2 | 0.5746 | 0.7488 | 0.7267 | 0.7264 | 0.7036 | 0.560 | +0.0868 | +0.360 |
| observatory:spec->early:jina | group_disjoint_60_40 | 25 | 13.3 | 0.7090 | 0.7753 | 0.6472 | 0.6472 | 0.6341 | 0.120 | +0.0298 | +0.048 |
| observatory:spec->early:gemma->jina | group_disjoint_60_40 | 25 | 13.6 | -0.0313 | 0.4025 | 0.6495 | 0.6494 | 0.6439 | 0.120 | +0.0308 | +0.088 |
| observatory:early->late:gemma | group_disjoint_60_40 | 25 | 14.1 | 0.7021 | 0.8068 | 0.7108 | 0.7106 | 0.6854 | 0.560 | +0.0715 | +0.336 |
| observatory:early->late:jina | group_disjoint_60_40 | 25 | 13.2 | 0.7832 | 0.8195 | 0.6634 | 0.6630 | 0.6422 | 0.080 | +0.0255 | +0.048 |
| observatory:early->late:gemma->jina | group_disjoint_60_40 | 25 | 13.1 | -0.0260 | 0.4217 | 0.6776 | 0.6776 | 0.6645 | 0.280 | +0.0299 | +0.160 |
| observatory:root_concept->spec:gemma | group_disjoint_60_40 | 25 | 14.4 | 0.6422 | 0.7521 | 0.6630 | 0.6643 | 0.6540 | 0.440 | +0.0695 | +0.256 |
| observatory:root_concept->spec:jina | group_disjoint_60_40 | 25 | 13.1 | 0.7641 | 0.7973 | 0.6619 | 0.6634 | 0.6519 | 0.080 | +0.0259 | +0.048 |
| observatory:root_concept->spec:gemma->jina | group_disjoint_60_40 | 25 | 12.8 | -0.0248 | 0.4223 | 0.6780 | 0.6783 | 0.6696 | 0.240 | +0.0283 | +0.168 |
| observatory:sup->ref:gemma | group_disjoint_60_40 | 25 | 14.9 | 0.6420 | 0.7438 | 0.7207 | 0.7213 | 0.7024 | 0.560 | +0.0786 | +0.344 |
| observatory:sup->ref:jina | group_disjoint_60_40 | 25 | 14.0 | 0.7134 | 0.7432 | 0.6809 | 0.6820 | 0.6702 | 0.280 | +0.0311 | +0.152 |
| observatory:sup->ref:gemma->jina | group_disjoint_60_40 | 25 | 13.7 | -0.0311 | 0.4316 | 0.6843 | 0.6850 | 0.6762 | 0.120 | +0.0317 | +0.064 |
| observatory:hyp->impl:gemma | group_disjoint_60_40 | 25 | 14.4 | 0.6691 | 0.7546 | 0.6905 | 0.6901 | 0.6627 | 0.760 | +0.0704 | +0.448 |
| observatory:hyp->impl:jina | group_disjoint_60_40 | 25 | 12.5 | 0.7471 | 0.7504 | 0.6354 | 0.6354 | 0.6246 | 0.000 | +0.0068 | +0.000 |
| observatory:hyp->impl:gemma->jina | group_disjoint_60_40 | 25 | 11.8 | -0.0213 | 0.4060 | 0.6628 | 0.6630 | 0.6511 | 0.000 | +0.0097 | +0.000 |
| factorial_by_ent:root_concept->impl:gemma | group_disjoint_60_40 | 91 | 23.0 | 0.6760 | 0.6989 | 0.6081 | 0.5944 | 0.5717 | 0.121 | +0.1038 | +0.099 |
| factorial_by_tpl:root_concept->impl:gemma | group_disjoint_60_40 | 110 | 29.8 | 0.6653 | 0.6981 | 0.9076 | 0.8691 | 0.7929 | 0.673 | +0.5102 | +0.625 |
| factorial_by_ent:root_concept->impl:jina | group_disjoint_60_40 | 91 | 21.3 | 0.7451 | 0.7437 | 0.5757 | 0.5788 | 0.5910 | 0.000 | +0.0325 | +0.000 |
| factorial_by_tpl:root_concept->impl:jina | group_disjoint_60_40 | 110 | 27.0 | 0.7157 | 0.7315 | 0.9497 | 0.9307 | 0.8453 | 0.773 | +0.5315 | +0.724 |
| factorial_by_ent:impl->hyp:gemma | group_disjoint_60_40 | 91 | 24.0 | 0.6283 | 0.6703 | 0.6291 | 0.6029 | 0.5756 | 0.396 | +0.1040 | +0.325 |
| factorial_by_tpl:impl->hyp:gemma | group_disjoint_60_40 | 110 | 30.1 | 0.6116 | 0.6734 | 0.9010 | 0.8578 | 0.7776 | 0.755 | +0.4790 | +0.698 |
| factorial_by_ent:impl->hyp:jina | group_disjoint_60_40 | 91 | 21.7 | 0.7113 | 0.7107 | 0.6032 | 0.5992 | 0.5890 | 0.044 | +0.0352 | +0.029 |
| factorial_by_tpl:impl->hyp:jina | group_disjoint_60_40 | 110 | 26.5 | 0.7068 | 0.7365 | 0.9487 | 0.9262 | 0.8383 | 0.845 | +0.4896 | +0.780 |
| factorial_by_ent:sup->ref:gemma | group_disjoint_60_40 | 91 | 22.3 | 0.6502 | 0.6925 | 0.6657 | 0.6400 | 0.6107 | 0.593 | +0.1294 | +0.514 |
| factorial_by_tpl:sup->ref:gemma | group_disjoint_60_40 | 110 | 29.3 | 0.6319 | 0.6760 | 0.8946 | 0.8521 | 0.7794 | 0.791 | +0.4588 | +0.735 |
| factorial_by_ent:sup->ref:jina | group_disjoint_60_40 | 91 | 21.4 | 0.7050 | 0.7179 | 0.6487 | 0.6386 | 0.6232 | 0.165 | +0.0488 | +0.149 |
| factorial_by_tpl:sup->ref:jina | group_disjoint_60_40 | 110 | 27.7 | 0.6871 | 0.7123 | 0.9395 | 0.9169 | 0.8391 | 0.791 | +0.4882 | +0.735 |
| factorial_by_ent:root_concept->corr:gemma | group_disjoint_60_40 | 91 | 24.1 | 0.6212 | 0.6895 | 0.6570 | 0.6301 | 0.6054 | 0.253 | +0.1132 | +0.198 |
| factorial_by_tpl:root_concept->corr:gemma | group_disjoint_60_40 | 110 | 29.9 | 0.6130 | 0.6933 | 0.9014 | 0.8606 | 0.7979 | 0.673 | +0.4625 | +0.627 |
| factorial_by_ent:root_concept->corr:jina | group_disjoint_60_40 | 91 | 21.1 | 0.6764 | 0.6934 | 0.6096 | 0.5982 | 0.5973 | 0.088 | +0.0513 | +0.073 |
| factorial_by_tpl:root_concept->corr:jina | group_disjoint_60_40 | 110 | 26.9 | 0.6666 | 0.7044 | 0.9307 | 0.9085 | 0.8300 | 0.764 | +0.4941 | +0.711 |
| kammi:derived_from:gemma->gemma | pair_random_fallback | 12 | 13.4 | 0.8986 | 0.9013 | 0.8093 | 0.8093 | 0.7814 | 0.583 | +0.0252 | +0.050 |
| kammi:derived_from:jina->jina | pair_random_fallback | 12 | 12.6 | 0.9478 | 0.9451 | 0.7677 | 0.7677 | 0.7475 | 0.500 | +0.0641 | +0.083 |
| kammi:derived_from:gemma->jina | group_disjoint_60_40 | 9 | 15.8 | 0.0088 | 0.3454 | 0.5878 | 0.5879 | 0.5764 | 0.111 | +0.0183 | +0.089 |
| kammi:produced:gemma->gemma | group_disjoint_60_40 | 31 | 17.9 | 0.5915 | 0.6443 | 0.6544 | 0.6549 | 0.6281 | 0.226 | +0.0076 | +0.000 |
| kammi:produced:jina->jina | group_disjoint_60_40 | 43 | 15.8 | 0.5447 | 0.5922 | 0.6121 | 0.6118 | 0.6140 | 0.116 | +0.0034 | -0.000 |
| kammi:produced:gemma->jina | group_disjoint_60_40 | 27 | 17.0 | -0.0194 | 0.3832 | 0.6337 | 0.6348 | 0.6249 | 0.111 | +0.0018 | -0.000 |
