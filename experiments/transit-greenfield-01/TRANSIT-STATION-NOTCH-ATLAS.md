# TRANSIT · GREENFIELD I · Station Notch `C_21(y)` & Two-Hop Compiled Spectra

Station notch coupling `||A_2 yc|| ||B_1 yc|| / ||yc||^2` (`r = 16`) tested across synthetic orthogonal vs cone-aligned extremes (`P2-01`, `P2-02`) and all real 2-hop triples (`h0_scale` `1,151` AST triples, `observatory` `60` chains).

## 1. Synthetic Verification (`P2-01` & `P2-02`)

- **P2-01 (4-hop heterogeneous dims `[48,64,40,56,48]`, ranks `[8,12,6,10]`):** Under explicit station orthogonality, max notch = `7.102e-16`, compiled norm = `7.054e-33`, endpoint Gramian parity error = `3.636e-10`. Rust `test_p2_01` passes `< 1e-12` affine parity and `< 1e-12` orthogonal notch cancellation.
- **P2-02 (1024 x 768D cone-axis notch):** Cone-inclusive notch drops uncentered energy to `0.9264` vs cone-orthogonal `0.9804`, while centered variance survival remains balanced (`0.9802` vs `0.9793`).

## 2. Empirical Real Station Notch & Composed-vs-Direct 2-Hop Parity

| Path Family | Triples | Hop1 sv1 | Hop2 sv1 | Comp sv1 | Comp/(s1*s2) | Mid B1 | Mid A2 | Notch Prod | Top8 Sub Cos | Comp vs Dir Cos |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| h0_scale:parent_to_child_2hop:gemma | 1151 | 1.047 | 0.988 | 0.623 | 0.6023 | 0.4398 | 0.3280 | 0.1493 | 0.8292 | 0.9910 |
| h0_scale:child_to_parent_2hop:gemma | 1151 | 1.003 | 1.404 | 0.749 | 0.5317 | 0.4444 | 0.3227 | 0.1472 | 0.8471 | 0.9876 |
| h0_scale:parent_to_child_2hop:jina | 1151 | 0.858 | 0.992 | 0.556 | 0.6533 | 0.4032 | 0.2989 | 0.1237 | 0.8363 | 0.9866 |
| h0_scale:child_to_parent_2hop:jina | 1151 | 0.895 | 1.348 | 0.787 | 0.6519 | 0.4048 | 0.2931 | 0.1208 | 0.8926 | 0.9844 |
| h0_scale:parent_to_child_2hop:bge384 | 1151 | 0.749 | 0.753 | 0.412 | 0.7318 | 0.4762 | 0.3940 | 0.1911 | 0.7784 | 0.9968 |
| h0_scale:child_to_parent_2hop:bge384 | 1151 | 0.674 | 1.002 | 0.530 | 0.7841 | 0.4850 | 0.3769 | 0.1861 | 0.8224 | 0.9958 |
| observatory:root->impl->spec:gemma | 60 | 0.290 | 0.287 | 0.081 | 0.9743 | 0.4515 | 0.4522 | 0.2077 | 0.9681 | 0.9945 |
| observatory:root->impl->spec:jina | 60 | 0.384 | 0.374 | 0.141 | 0.9820 | 0.4468 | 0.4508 | 0.2087 | 0.9695 | 0.9970 |
