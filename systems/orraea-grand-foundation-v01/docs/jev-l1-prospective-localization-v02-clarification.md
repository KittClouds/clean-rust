# JEV-L1 v02: targeted protocol clarification

**Status: freeze-review candidate; desk-only, not an execution grant.** This prospective amendment preserves `jev-l1-prospective-localization-v01.md` byte-for-byte. The v01 design applies except where this document explicitly supersedes it. No new training, model contact, feature extraction, probing, panel opening, or evaluation is authorized.

## Donor-direction restoration and matched control

For each held-out history, let `S` be the equally weighted fact-minus-anchor old/new score separation defined in v01. Retain v01's `D=S_HALF−S_1X`, `A=S_H<-1−S_HALF` and `B=S_1<-H−S_1X`. For each basis let `A_s,B_s` be selected-mask effects and `A_r,B_r` the single fixed matched-random-mask effects. Define `G=A_s−A_r` and `J=B_s−B_r`. Positive A and G move HALF toward the 1× donor and exceed its control; negative B and J move 1× toward the HALF donor and exceed its control in that direction.

For each basis, a selective claim requires all four of these **history-median** conditions on the same complete held-out set:

1. The lower confidence bound for `median(A_s)` exceeds **+0.010** logit units.
2. The lower confidence bound for `median(G)` exceeds **+0.010** logit units.
3. The upper confidence bound for `median(B_s)` is below **−0.010** logit units.
4. The upper confidence bound for `median(J)` is below **−0.010** logit units.

These four requirements prevent a selected swap from passing merely because its wrong-way effect is smaller than a random swap's. The margin and v01's positive 0.040 denominator floor are unchanged planning conventions based on the published R3 scale; their L1 sensitivity and eligible coverage remain unmeasured. Additive statistics use all 128 technically complete held-out histories, regardless of denominator eligibility. Report each history's A_s, A_r, B_s, B_r, G, J, D, eligibility, sign, and normalized values only when eligible. Also report sign counts and median signs as descriptive checks; they do not replace the interval tests or create extra confirmatory claims.

Use two-sided exact symmetric order-statistic intervals at nominal **98.75% or greater** for each of the four medians: choose the narrowest symmetric interval whose binomial coverage is at least 0.9875 under continuity, with conservative coverage in the presence of ties. This Bonferroni allocation covers all four within-basis statements at familywise 95% or better. Native basis is tested first, then PCA only after native passes, as in v01. The alignment, intact transfer, parity, full cohort, and functional-validity gates remain required. Any failed or non-evaluable requirement gives `UNRESOLVED` for that basis; retain all estimates without changing the rule. If native alignment fails, both basis results are descriptive under v01. The only random comparator is the one frozen draw for each basis: conclusions are relative to that declared control, not a population of random subspaces.

## Full-interface and midpoint identities

At each exactly matched history, view, and candidate, write `l_b(z)=w_b^T z + bias_b` and `z_mid=(z_1+z_H)/2`. Apply the complete four-candidate and anchor/fact contrast used to construct S to the following same-input computations. With full replacement, `A_full=S_Hread(z_1)−S_Hread(z_H)`, `B_full=S_1read(z_H)−S_1read(z_1)`, and `W=S_Hread(z_mid)−S_1read(z_mid)`. The affine scorer then implies exactly

```text
D = W + (B_full − A_full) / 2
```

This is an algebraic accounting identity at the selected interface, not a unique causal partition. Verify the underlying midpoint identities **per candidate raw logit**, `l_b(z_mid)=[l_b(z_1)+l_b(z_H)]/2`, against explicit recomputation with absolute tolerance `1e-5` raw-logit units, and verify the displayed D identity per neighborhood using the derived logit contrasts with absolute tolerance `4e-5` contrast units. Both checks use the final affine scorer; neither is a probability tolerance. Any failure is `INSTRUMENT_INVALID`; preserve outputs and do not interpret. `W` and its whole-history interval remain descriptive. Mixed or basis-sensitive results retain the v01 interpretation limits.

## Complete forward-pass accounting

A **head-vector evaluation** scores all four candidates for one history × neighborhood × view under one condition. The primary diagonal matrix contains `(64×640 + 128×640)×2 = 245,760` matched view cells. Each has 14 instrumented conditions: two intact, ten reciprocal swaps (five masks × two directions), and two midpoint readouts. Thus the primary matrix is **3,440,640** vectors.

Charge full unmodified-head parity as two additional original-head vectors per cell: **491,520** vectors. The original-head logits are compared with the corresponding two instrumented intact logits, which are already in the primary 14; the original evaluations are not double-counted. Development basis fitting, rank selection, random-control diagnostics, and development activation-distance bounds use the stored/streamed intact post-GELU activations from the development portion of those primary two intact conditions. PCA/SVD, ranking, and diagnostics require CPU/GPU arithmetic and I/O, but no additional head-vector forwards. Neither held-out histories nor held-out neighborhoods enter fitting, ranking, or bound construction.

Reserve a hard maximum of **4,096 additional head-vector evaluations** for implementation and synthetic fixture parity, permutation, masks, affine identities, and replay checks. Fixture inputs are synthetic or contract-declared test fixtures, not development/held-out evaluation rows. The **all-in ceiling is 3,936,256 head vectors** (`3,440,640 + 491,520 + 4,096`), corresponding to at most 15,745,024 scalar candidate logits if every fixture also has four candidates. No off-diagonal history/population cells, repeated full sweeps, or extra random masks are included. If fixture or replay execution needs more, stop before held-out opening and return a revised budget. Analysis replay reuses sealed logits and summaries; it does not re-run the model. If an independent model-forward replay is later required, it needs a separately approved budget.

The v01 device-time, memory, storage, and admission limits remain in force, including the stop if measured fixture throughput or resource use projects beyond the caps. Those caps are planning estimates, not verified throughput. Full parity adds 491,520 vectors and up to ~7.5 MiB of raw four-candidate FP32 logits if stored; it fits inside v01's 10 GiB storage reservation. No prospective effect power, hybrid validity, candidate availability, or runtime has been empirically established.

## Readiness and stops

The prospective rule, affine accounting, and vector ceiling are specified for review. Freeze remains a reviewer/Chief decision, not an action performed here. The candidate-identity validation and practical feasibility of the numerical margins are unresolved and must be assessed prospectively under separately scoped authority. Preserve all 128 held-out histories and the sealed R3 panel. A technical, parity, exposure, identity, overlap, budget, or validity failure follows v01's fail-closed rule; do not tune masks, controls, thresholds, cohorts, or interpretation after held-out exposure. Step-80 moderation does not select intervention or dose.
