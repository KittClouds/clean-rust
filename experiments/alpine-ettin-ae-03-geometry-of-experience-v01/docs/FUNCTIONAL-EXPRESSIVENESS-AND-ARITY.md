# Expressiveness, arity and equivariance (AE-03C)
Covers the commissioned FUNCTIONAL-EXPRESSIVENESS-ATLAS and VARIABLE-ARITY-TRANSFER-REPORT.

## Arity
Train n ∈ {3,4}; held out n ∈ {2,5,8,12}. Exact enumeration is used up to n=4–8; beyond that the factorised exact form (unrestricted family) is used.

Learned scorer query accuracy as a ratio to the exact decoder, three variants × three seeds:

| n | 2 | 5 | 8 | 12 |
|---|---|---|---|---|
| ratio range | 0.999–1.007 | 1.003–1.010 | 0.991–1.004 | 0.985–0.999 |

Ratios above 1 come from tie-breaking in the exact argmax, not from beating it.

Learned **acquisition** does not transfer as well: +43–50 % observations over exact at n=8 (see the acquisition atlas). Scoring evidence transfers; choosing experiments transferred less.

## Equivariance
Permuting input and output slots, F_π = π∘F∘π⁻¹: the edge scorer's logits permute exactly (max difference 0.0 at n = 3, 5, 8, 12). This is an architectural guarantee from weight sharing, confirmed numerically, not a learned property. Symbols are handled through equality features (guaranteed) or one-hot values (learned, empirical).

The acquisition proposal assigns slots one at a time in random order. It is equivariant over outputs by construction and over input slots only in distribution (not separately verified).

## What the SourceMap family cannot express
| Generator | rejected by exact reference after 4 noise-free obs | detected under noise 0.1 (1 % false alarms) after 4 / 8 / 16 / 32 obs |
|---|---|---|
| value-modifying | 100 % | 98 / 100 / 100 / 100 % |
| content-guarded pair | 61 % (0 % with the guard family, which contains it) | 12 / 42 / 67 / 92 % |
| stateful, alternating | 98 % | 34 / 86 / 100 / 100 % |

Representations needed beyond a SourceMap: (1) value transforms, (2) conditionals on content (the guard family suffices), (3) hidden state or call-order dependence (no family here suffices). Duplication, deletion, partial update and permutation are all inside it.

Under noise a hypothesis set is never empty, so inadequacy needs a calibrated surprise statistic (here −log marginal likelihood per observation, threshold fixed on in-family dev streams).

## Linguistic interfaces
**Not admitted.** AE-03 used structured observations only. No new parser or text encoder was built; AE-02's template parser was not re-evaluated. No natural-language claim is made.
