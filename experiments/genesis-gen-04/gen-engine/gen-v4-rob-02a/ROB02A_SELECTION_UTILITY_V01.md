# ROB-02A Selection Utility v01

Experiment B. Evaluator-supplied crowded menus (32 to 40 candidates), capacity k = 8, reserved compatible slots k_r = 2 (floor(k/4)). Baseline: native lexical top-8 (an evaluator-constructed ordering, not GENESIS's native ranking). No native candidate, score or state is used. Offline.

## dev (24 crowded find queries)

Baseline: mean strong per query 1.58; mean contextual 1.38; complete answer sets 13/24.

| Arm | Mean G strong | Mean L strong | Mean ΔV strong | Mean G contextual | Mean L contextual | Mean ΔV contextual | Complete answers |
|---|---:|---:|---:|---:|---:|---:|---:|
| B | 0.04 | 0.00 | 0.04 | 0.00 | 0.00 | 0.00 | 14/24 |
| P | 0.04 | 0.00 | 0.04 | 0.00 | 0.00 | 0.00 | 14/24 |
| O | 0.04 | 0.00 | 0.04 | 0.00 | 0.00 | 0.00 | 14/24 |
| S | 0.04 | 0.00 | 0.04 | 0.00 | 0.00 | 0.00 | 14/24 |
| F | 0.42 | 0.00 | 0.42 | 0.00 | 0.17 | -0.17 | 22/24 |

## audit (24 crowded find queries)

Baseline: mean strong per query 1.75; mean contextual 1.33; complete answer sets 15/24.

| Arm | Mean G strong | Mean L strong | Mean ΔV strong | Mean G contextual | Mean L contextual | Mean ΔV contextual | Complete answers |
|---|---:|---:|---:|---:|---:|---:|---:|
| B | 0.08 | 0.00 | 0.08 | 0.04 | 0.00 | 0.04 | 17/24 |
| P | 0.08 | 0.00 | 0.08 | 0.04 | 0.00 | 0.04 | 17/24 |
| O | 0.08 | 0.00 | 0.08 | 0.04 | 0.00 | 0.04 | 17/24 |
| S | 0.08 | 0.00 | 0.08 | 0.04 | 0.00 | 0.04 | 17/24 |
| F | 0.38 | 0.00 | 0.38 | 0.04 | 0.04 | 0.00 | 24/24 |

Observed behaviour, not a native gain: the F arm reserves its two slots for strong witnesses, so it completes more answer sets than the native baseline and displaces little strong evidence. Where two strong witnesses share one binding (R6), they can fill both reserved slots and leave the second answer uncovered; this is a selector limitation that the reservation rule does not handle.

