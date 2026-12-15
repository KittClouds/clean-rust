# Chimera Identity Resolver v02 · Cue Regression

**Classification:** CPU-only synthetic implementation regression  
**Status:** development check; qualification HOLD

This version removes bare `in` as a sufficient public-text cue for `located_in` and `lives_in`. Exact predicate phrases remain eligible. Identity selection still requires unique candidate-target support from admitted typed graph claims, plus an agreeing candidate-conditioned raw G-reasoner ranking. The rank is not a probability. With no graph support, the resolver must defer while retaining all candidate hypotheses.

Run both the existing 15-case resolver stress harness and the four targeted cue cases. The targeted cases check bare-preposition deferral, explicit-text-only deferral, explicit text plus graph plus agreeing rank selection, and raw-rank disagreement deferral. No model weights, tokenizer, CUDA, truth corpus, or protected data are used.

This test validates rule implementation on constructed fixtures only. The next model-backed comparison remains gated on at least 8 GiB OS-visible available memory at preflight.
