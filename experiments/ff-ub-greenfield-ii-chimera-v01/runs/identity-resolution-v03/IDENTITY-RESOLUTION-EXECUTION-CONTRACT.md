# Chimera Second Light · Identity Resolution v03

**Campaign:** `ff-ub-greenfield-ii-chimera-v01`  
**Classification:** nonblind synthetic developmental engineering  
**Qualification:** HOLD  
**Device:** CPU only

## Purpose

Extend the v02 end-to-end identity-selection witness with a context swap and a second answer-type-compatible location distractor. This tests whether the system follows the relation-bearing same-name occurrence and whether the candidate-conditioned raw G-reasoner ranking has an actual alternative to rank against.

## Fixed behavior

- Preserve v09 union-start/candidate-conditioned outputs and v02 resolver policy unchanged.
- Use the v01 public-text matcher, source-linked typed graph evidence, and candidate-conditioned G-reasoner scores.
- Selection remains deterministic and unique; ambiguity or conflict defers while retaining all candidates.
- If selected, feed that identity back as the G-reasoner start and require exact direct-reference parity.
- Keep the expected identity and target in a post-run audit sidecar; the model process receives only the public input JSON.

## Limits and stops

This is one hand-authored synthetic development case. A failure is preserved as evidence; no threshold change, refit, or in-place rescue. No model updates, terminal/protected evaluation, deployment, promotion, or CUDA use.
