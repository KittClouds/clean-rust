# IA04 Representation Accessibility Report

The V1 verifier improved on each same-seed P2 parent without a new encoder pass. It received the frozen P2 256D span projection, P2 existence/type scores, span width, and label-blind score contrasts against same-start and same-end alternatives. Only the 17,345-parameter verifier was updated.

This supports a narrow conclusion: the cached P2 span representation and local score surface were sufficient for a new small readout to improve candidate AP, top-10 coverage, threshold-zero typed-candidate F1, native mention F1, and directed-relation F1 on this repeated DEV panel. It does not isolate which input feature carried the gain, establish that raw UltraBERT features alone suffice, or show that the encoder computes explicit symbolic boundaries.

No fresh encoder feature extraction, intermediate-layer access, pooling comparison, random-weight control, from-scratch baseline, or gold-upstream diagnostic was run in IA04 V2. Representation absence is not established. Substrate attribution is not established.

The remaining boundary is downstream semantic completion: complete-record F1 remained below 0.007 in every seed, symmetric and reciprocal relation F1 remained zero, and strict counterfactual-root exactness remained 0/160. The next useful diagnostic is to compare native and gold-upstream downstream performance under a separately frozen diagnostic contract, then decide whether the next rescue belongs in the perception-to-downstream interface or the relation/event modules. The current V1 itself is retained as a developmental operator, not a callable machine.
