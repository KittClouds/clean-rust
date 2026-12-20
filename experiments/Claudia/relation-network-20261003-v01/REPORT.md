# Claudia - antisymmetric pairwise Relation Network tournament

Status: complete, seed 0 (primary) + one pre-declared secondary dose diagnostic + one labelled post-hoc slice refinement. **Finding: `RELATION_NETWORK_SEED0_DOES_NOT_SURVIVE_NO_WITHIN_TYPE_GAIN_OVER_UNARY_UTILITY`** (frozen rule output: `DOES_NOT_SURVIVE`). Fresh-process replay: **PASS** (primary), **PASS** (dose), **PASS** (post-hoc). Protected evaluation unopened.

## Answer

> Does an explicit antisymmetric candidate-vs-candidate relation function recover within-type preference that unary scoring cannot?

**No.** Relation Network minus matched unary Bradley-Terry, epoch 12, 333 eligible DEV roots, paired canonical-root bootstrap:

| coordinate | Relation Net | unary BT | delta [95% CI] | roots |
|---|---|---|---|---|
| gold-type top1 (primary; gold-type-only tournament) | 0.153 | 0.153 | +0.000 [-0.024, +0.027] | 333 |
| gold-type MRR | 0.343 | 0.341 | +0.002 [-0.012, +0.017] | 333 |
| unrestricted selected top1 (guard) | 0.069 | 0.090 | -0.021 [-0.042, +0.000] | 333 |
| unrestricted selected MRR | 0.216 | 0.231 | -0.016 [-0.030, -0.001] | 333 |
| **S1 selected > same-type legal-other (mechanism)** | 0.550 | 0.596 | -0.046 [-0.090, -0.009] | 134 |
| S2 selected > any legal-other | 0.608 | 0.525 | +0.083 [+0.056, +0.111] | 333 |
| S3 legal-other > illegal | 0.791 | 0.812 | -0.021 [-0.028, -0.014] | 333 |
| S4 selected > illegal | 0.859 | 0.826 | +0.033 [+0.021, +0.047] | 333 |

Rule: ranking route **False** (gold-type top1 delta +0.0000, need +0.05; MRR delta +0.0025, need +0.03); guard **False** (selected top1 delta -0.0210; the -0.02 limit is missed by 0.001, which does not matter because the route already fails); mechanism **False** (S1 delta -0.0460, need >= +0.10 with a positive lower bound). No confirmation seeds were run and nothing was modified afterwards.

Reading, in order of importance:

1. **Within-type there is no relational gain.** Gold-type top1 is identical (0.1532 vs 0.1532); the relation net is slightly *worse* on S1 (selected > same-type legal-other: 0.550 vs 0.596). S1 has only 134 DEV roots / 185 pairs, so its delta interval is wide (about +/-4 pp); the +0.10 mechanism threshold is far outside it.
2. **It is a utility in disguise.** The learned pair function is almost perfectly transitive: cyclic 3-sets 1.4e-06 of all triples, transitivity 0.999996; a Condorcet winner exists in every root. Structurally it is indistinguishable from a unary utility, so there is no relational structure left for it to exploit.
3. **It learned something different, not something better.** The relation net is clearly better on *cross-type* selected-vs-legal-other comparisons (S2 +0.083, CI [+0.056, +0.111]) and on selected > illegal (S4 +0.033); post-hoc, on legal-other pairs that share no non-agent entity with the selected candidate it reaches 0.578 vs 0.425 for the unary scorer (below chance). None of this reaches the ranking: unrestricted top1 is lower and gold-type ranking is unchanged.
4. **TRAIN-DEV wall.** S1 pair accuracy is 0.947 (Relation Net) / 0.938 (unary) on TRAIN vs 0.550 / 0.596 on DEV. At the pre-declared extended dose TRAIN S1 is 1.000 for both and DEV stays at 0.536 / 0.535.
5. This is a statement about *this relation-network construction on these frozen states*, not about pairwise comparison in general.

## Frozen identities

- BANK-v3-core synthetic-only release `84f0a7e13032e8cdfcecc862217bb33ca23568fade64fafeef410327eb996f12`; corrected handoff `08cab38d366d6a30d32af4b0391cafddb243a8ea9e6a7435ad53290462d41a4b`.
- Frozen trained-E inputs (Phase 6A caches), consumed read-only and re-verified against the Phase 6B seal closure (530 artifacts) and the Phase 6A seal-v02:

| file | sha256 | verified against |
|---|---|---|
| E-trained-TRAIN.pt | d3aea5fa5cda6427... | phase6a_seal_v02, phase6b_specification_inputs, sidecar_receipt |
| E-trained-DEV.pt | acecf9b2250cb714... | phase6a_seal_v02, phase6b_specification_inputs, sidecar_receipt |
| TRAIN-targets.pt | 63aeafdcb554e4e9... | phase6a_seal_v02, sidecar_receipt |
| DEV-targets.pt | cb1f474e4e21c4cb... | phase6a_seal_v02, sidecar_receipt |
| TRAIN-dataset.pt | 336a550c1c8ae957... | sidecar_receipt, phase6a_specification_frozen_inputs |
| DEV-dataset.pt | a56d90e18f4932e5... | sidecar_receipt, phase6a_specification_frozen_inputs |

Same endpoint population, canonical primary rendering and TRAIN-only standardisation as the partitioned-PL experiment. Protected/EVAL files never opened.

## Candidate ABI, pair-generation contract and supports

- **Token** (365): `[cs 320; e 32; action-type one-hot 9; argument presence 4]`. Never inputs: gold legality, selected/optimal ID, transition distance, simulator state, candidate order/index, protected truth. Entity IDs are used only to slice diagnostics.
- **Labels** (TRAIN, from the ordered partition selected > other legal > illegal): selected > legal-other, selected > illegal, legal-other > illegal only; **no** label for legal-other vs legal-other or illegal vs illegal.
- **Strata / frozen weights:** S1 selected > same-type legal-other (all pairs, 1.00); S2 selected > any legal-other (all, 0.50; S1 is a subset); S3 legal-other > illegal (<= 8 pairs/root, 0.25); S4 selected > illegal (<= 8/root, 0.25). Pairs sampled by `default_rng([seed, epoch, root])`, identical tables for both arms; root-normalised loss; absent strata are absent, never substituted.

Stratum supports (reported before training; roots / pairs):

| stratum | TRAIN complete population | DEV complete population (evaluation) | TRAIN sampled per epoch |
|---|---|---|---|
| S1_sel_gt_same_type_legal_other | 556 / 714 | 134 / 185 | 556 / 714 |
| S2_sel_gt_legal_other | 1332 / 3,357 | 333 / 833 | 1332 / 3357 |
| S3_legal_other_gt_illegal | 1332 / 205,112 | 333 / 50,048 | 1332 / 10656 |
| S4_sel_gt_illegal | 1333 / 79,946 | 333 / 19,623 | 1333 / 10664 |

## Architectures (frozen before DEV scoring)

- **Common candidate projection** `365 -> 128 -> GELU -> 96`, identical initial weights in both arms (hash `35bd8be6104493b9...`).
- **A unary Bradley-Terry:** `u_i = f(P(x_i))`, `r_ij = u_i - u_j`, head `96 -> 297 -> GELU -> 192 -> GELU -> 1`: **145,450** parameters.
- **B Relation Network:** `h = P(x)`, `q_ij = phi([h_i; h_j; h_i-h_j; h_i*h_j])`, phi `384 -> 192 -> GELU -> 64 -> GELU -> 1`, `r_ij = q_ij - q_ji` (exactly antisymmetric, `r_ii = 0`): **145,569** parameters (0.08% apart). Plain layers, no residual/LayerNorm.
- No self/cross attention, recurrence, LoRA, legality head, Plackett-Luce, cardinality head or graph machinery. Loss: pairwise logistic `-log sigmoid(r_ij)`, root-mean within stratum, mean over roots having the stratum, frozen weighted sum.
- **Training:** seed 0, 12 epochs, AdamW 3e-4 / wd 0.01, clip 1.0, cosine, root batch 32, FP32, 504 steps on the 1,333 eligible TRAIN roots; epoch 12 scored on CPU/FP32; no checkpoint selection.
- **Tournament:** `T_i = mean_{j != i} r_ij` (Borda, mean not sum). Primary within-type view = **gold-type-only tournament** (recomputed inside the selected action type). Secondary: full-universe-then-restrict, and a pre-declared **Copeland win-fraction** aggregator (ties by Borda).

## Verification before interpretation

37 passed in 10.05s (37 tests): antisymmetry `r_ji = -r_ij`, `r_ii = 0`, candidate-permutation equivariance of R and of T, padding invariance, batch packing, pair orientation, mean-tournament order invariance, pair logistic loss vs hand calculation, root-stratum weighting vs brute force, empty S1 / single-candidate / two-candidate roots, sampling determinism, unary relation == u_i - u_j, gradients through both pair arguments, a **negative-control non-antisymmetric network that the same detector catches**, hand-computed evaluator case, cycle/transitivity vs brute force, tiny synthetic overfit of both arms, and the Borda-vs-Copeland aggregation case.

**Real-data TRAIN-only overfit check** (67 roots, real loss and sampler, no DEV contact): **PASS** - unary_bt: S1/S2/S3/S4 = 1.00/1.00/1.00/1.00; relation_net: S1/S2/S3/S4 = 1.00/1.00/1.00/1.00. Findings fixed before the freeze: the Relation Network needs ~600 epochs to memorise (a 300-epoch gate was simply too short - not an instrument defect); the converged run showed all labelled pairs at 1.0 but Borda top-1 near 0 (unlabelled pair margins hijack a mean of raw logits; Copeland top-1 = 1.0), which is why the Copeland secondary was pre-declared; `receipt()` could leave a half-written file on a serialisation error (made atomic); `paired_bootstrap` returned NaN on empty input (explicit nulls).

Real-data qualification (FP32 shown; FP64 also passed; overall **PASS**; negative control detected: **True**, antisymmetry violation 0.03):

| arm:epoch:split | roots | antisymmetry max | permutation R | permutation T | alone vs padded | batch packing | orientation | result |
|---|---|---|---|---|---|---|---|---|
| unary_bt:epoch00:TRAIN:float32 | 60 | 0.0e+00 | 0.0e+00 | 7.5e-09 | 3.7e-09 | 0.0e+00 | 0.0e+00 | PASS |
| unary_bt:epoch00:DEV:float32 | 60 | 0.0e+00 | 0.0e+00 | 7.5e-09 | 7.5e-09 | 0.0e+00 | 0.0e+00 | PASS |
| unary_bt:epoch12:TRAIN:float32 | 60 | 0.0e+00 | 0.0e+00 | 1.9e-06 | 1.9e-06 | 0.0e+00 | 0.0e+00 | PASS |
| unary_bt:epoch12:DEV:float32 | 60 | 0.0e+00 | 0.0e+00 | 1.9e-06 | 9.5e-07 | 0.0e+00 | 0.0e+00 | PASS |
| relation_net:epoch00:TRAIN:float32 | 60 | 0.0e+00 | 0.0e+00 | 3.7e-09 | 0.0e+00 | 0.0e+00 | 0.0e+00 | PASS |
| relation_net:epoch00:DEV:float32 | 60 | 0.0e+00 | 0.0e+00 | 5.6e-09 | 0.0e+00 | 0.0e+00 | 0.0e+00 | PASS |
| relation_net:epoch12:TRAIN:float32 | 60 | 0.0e+00 | 0.0e+00 | 1.4e-06 | 0.0e+00 | 0.0e+00 | 0.0e+00 | PASS |
| relation_net:epoch12:DEV:float32 | 60 | 0.0e+00 | 0.0e+00 | 9.5e-07 | 0.0e+00 | 0.0e+00 | 0.0e+00 | PASS |

## Candidate ranking (333 eligible DEV roots)

| arm | top1 | top3 | top5 | MRR | mean rank | gold-type top1 | gold-type MRR | gold-type mean rank | optimal top1 / MRR |
|---|---|---|---|---|---|---|---|---|---|
| A  unary Bradley-Terry (control) | 0.090 | 0.210 | 0.393 | 0.231 | 11.6 | 0.153 | 0.341 | 5.19 | 0.090 / 0.231 |
| B  Relation Network (primary) | 0.069 | 0.186 | 0.324 | 0.216 | 10.0 | 0.153 | 0.343 | 5.16 | 0.069 / 0.216 |
| uniform chance | 0.019 |  |  |  |  | 0.114 | 0.310 |  |  |
| context: Phase 6A best independent scorer (E trained e-linear) | 0.090 |  |  | 0.241 |  | 0.153 | 0.339 |  |  |
| context: Partitioned-PL experiment CE scorer | 0.084 |  |  | 0.236 |  | 0.141 | 0.330 |  |  |

Gold-type metrics use the **gold-type-only tournament** (primary); gold type is diagnostic only. Optimal-set and selected endpoints coincide on this population. Context rows are sealed sibling results on the same 333 roots; they are **not** the control (the control is matched unary BT).

Tournament aggregators (top1 / MRR):

| arm | Borda, full universe | Copeland, full universe | Borda, gold-type-ONLY (primary) | Borda full universe then restrict | Copeland, gold-type-only |
|---|---|---|---|---|---|
| A  unary Bradley-Terry (control) | 0.090 / 0.231 | 0.090 / 0.231 | 0.153 / 0.341 | 0.153 / 0.341 | 0.153 / 0.341 |
| B  Relation Network (primary) | 0.069 / 0.216 | 0.099 / 0.246 | 0.153 / 0.343 | 0.153 / 0.343 | 0.156 / 0.344 |

Copeland (secondary, pre-declared) does not rescue the relation net on DEV (selected top1 0.099 vs 0.090; gold-type top1 delta +0.003). On TRAIN the Borda aggregation is visibly hijacked by unlabelled pair margins (Relation Net TRAIN top1 0.404 vs Copeland 0.538; unary 0.530 for both), so local preference and tournament ranking can diverge.

## Pairwise discrimination (complete DEV populations; accuracy ties = 1/2)

| relation | contributing roots | pairs | Relation Net pooled / root-mean | unary BT pooled / root-mean | root-mean delta [95% CI] |
|---|---|---|---|---|---|
| S1 selected > same-type legal-other (primary mechanism) | 134 | 185 | 0.546 / 0.550 | 0.573 / 0.596 | -0.046 [-0.090, -0.009] |
| S2 selected > any legal-other | 333 | 833 | 0.621 / 0.608 | 0.551 / 0.525 | +0.083 [+0.056, +0.111] |
| S3 legal-other > illegal | 333 | 50,048 | 0.782 / 0.791 | 0.796 / 0.812 | -0.021 [-0.028, -0.014] |
| S4 selected > illegal | 333 | 19,623 | 0.873 / 0.859 | 0.840 / 0.826 | +0.033 [+0.021, +0.047] |
| selected > every same-type alternative | 332 | 3,180 | 0.562 / 0.535 | 0.561 / 0.534 | +0.001 [-0.011, +0.013] |

Root-mean is the estimand for inference (root = bootstrap unit); pooled pair accuracy is shown because the pair populations are very unequal (S3 has 50,048 pairs over 333 roots).

Slices of the labelled pairs (selected > legal-other, selected > illegal, legal-other > illegal):

| slice | pairs | Relation Net pooled | unary BT pooled | root-mean delta [95% CI] |
|---|---|---|---|---|
| same action type | 8,381 | 0.564 | 0.557 | +0.003 [-0.007, +0.013] |
| different action type | 62,123 | 0.838 | 0.839 | -0.004 [-0.010, +0.004] |
| both legal (= S2) | 833 | 0.621 | 0.551 | +0.083 [+0.056, +0.111] |
| one illegal (S3 + S4) | 69,671 | 0.807 | 0.809 | -0.003 [-0.010, +0.004] |
| argument overlap (FROZEN definition: any shared entity) | 70,504 | 0.805 | 0.806 | -0.002 [-0.009, +0.005] |
| no argument overlap (FROZEN definition) | 0 | n/a | n/a | empty |

**The frozen argument-overlap slice is degenerate:** slot 0 of the candidate arguments is the *agent*, shared by every action of a root, so every labelled pair "overlaps" and the no-overlap slice is empty. This is a defect in the pre-specified slice definition (not in any scored ranking or pair number). It is reported as degenerate rather than redefined; a **post-hoc, clearly labelled** refinement on the non-agent slots (1-3) follows.

Post-hoc non-agent overlap (root-mean accuracy; outside the contract and the survival rule):

| slice | roots | pairs | Relation Net | unary BT | delta [95% CI] |
|---|---|---|---|---|---|
| all labelled pairs sharing a non-agent entity | 333 | 20,534 | 0.771 | 0.756 | +0.015 [+0.006, +0.025] |
| all labelled pairs sharing none | 333 | 49,970 | 0.821 | 0.829 | -0.008 [-0.015, -0.002] |
| S2 (selected > legal-other), shares a non-agent entity | 258 | 497 | 0.632 | 0.617 | +0.015 [-0.017, +0.047] |
| S2 (selected > legal-other), shares none | 333 | 336 | 0.578 | 0.425 | +0.153 [+0.117, +0.192] |
| S1 (same-type legal-other), shares a non-agent entity | 134 | 185 | 0.550 | 0.596 | -0.046 [-0.090, -0.009] |

Every S1 pair (same-type legal-other) shares a non-agent entity with the selected candidate, so S1 cannot be split further. The relation net's S2 gain is concentrated where the selected and legal-other candidates share *no* entity (necessarily different action types, since every same-type legal-other pair shares a non-agent entity), where the unary scorer is below chance - the relation net learned cross-type selection structure, which unary utilities represent poorly, but that is not the within-type problem.

## Candidate-count bands (descriptive; no band reaches the 200-root floor)

| candidates | eligible roots | S1 (RN / BT) | selected top1 (RN / BT) | gold-type top1 (RN / BT) |
|---|---|---|---|---|
| 1-28 | 17 | 0.667 / 0.667 | 0.000 / 0.118 | 0.059 / 0.118 |
| 29-64 | 187 | 0.568 / 0.589 | 0.070 / 0.096 | 0.150 / 0.150 |
| 65-128 | 128 | 0.503 / 0.593 | 0.078 / 0.078 | 0.172 / 0.164 |
| 129-171 | 1 | nan / nan | 0.000 / 0.000 | 0.000 / 0.000 |

No band shows a relational advantage; the 1-28 band has 17 roots and 129-171 has 1.
Per action type (only MOVE, 249 roots, reaches the 200-root floor): gold-type top1 on MOVE Relation Net / unary: 0.133 / 0.145. Other types are descriptive only.

## Tournament coherence (descriptive, not a gate)

| arm | cyclic 3-set fraction | transitivity: P(r_ik>0 given r_ij>0 and r_jk>0) | Condorcet winner exists | selected is Condorcet winner | selected tournament score (mean) | selected margin over runner-up (mean) |
|---|---|---|---|---|---|---|
| A  unary Bradley-Terry (control) | 0.00e+00 | 1.000000 | 1.000 | 0.090 | +3.92 | -3.69 |
| B  Relation Network (primary) | 1.36e-06 | 0.999996 | 1.000 | 0.099 | +2.47 | -2.10 |

The unary arm is perfectly transitive by construction (a sanity check of the diagnostic). The relation net is within rounding of it: it did not learn a context-sensitive, cyclic preference structure. Mean selected-vs-runner-up margin is negative for both (the selected candidate is usually not the tournament winner).

## Training dynamics and the TRAIN-DEV wall (frozen dose; recorded every epoch, never used for selection)

| epoch | unary TRAIN S1 | unary DEV S1 | unary TRAIN S3 | unary TRAIN top1 | unary DEV top1 | relation TRAIN S1 | relation DEV S1 | relation TRAIN S3 | relation TRAIN top1 | relation DEV top1 |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 0.497 | 0.558 | 0.639 | 0.121 | 0.072 | 0.494 | 0.471 | 0.732 | 0.059 | 0.042 |
| 1 | 0.783 | 0.557 | 0.766 | 0.388 | 0.093 | 0.804 | 0.571 | 0.770 | 0.408 | 0.090 |
| 2 | 0.848 | 0.550 | 0.780 | 0.491 | 0.084 | 0.853 | 0.562 | 0.778 | 0.506 | 0.096 |
| 4 | 0.878 | 0.588 | 0.801 | 0.509 | 0.078 | 0.892 | 0.565 | 0.779 | 0.496 | 0.096 |
| 8 | 0.928 | 0.581 | 0.802 | 0.528 | 0.093 | 0.940 | 0.550 | 0.783 | 0.440 | 0.072 |
| 12 | 0.938 | 0.596 | 0.807 | 0.530 | 0.090 | 0.947 | 0.550 | 0.785 | 0.404 | 0.069 |

TRAIN S1 rises to 0.95 / 0.94 while DEV S1 stays within 0.47-0.60 throughout: relational memorisation, not generalisation. (The Relation Network's epoch-1 DEV S1 of 0.571 is a monitoring record, not selected on.)

## Pre-declared secondary dose diagnostic (outside the survival rule)

Declared in the frozen specification and `DOSE-DIAGNOSTIC-PLAN.json` before any training; run regardless of the primary result: both arms, lr 3e-3, 60 epochs, everything else identical.

| arm (lr 3e-3, 60 ep) | TRAIN S1 | DEV S1 | TRAIN S3 | DEV S3 | TRAIN top1 | DEV top1 | DEV gold-type top1 | DEV cyclic fraction |
|---|---|---|---|---|---|---|---|---|
| A  unary Bradley-Terry (control) | 1.000 | 0.535 | 0.941 | 0.828 | 0.800 | 0.033 | 0.087 | 0.0e+00 |
| B  Relation Network (primary) | 1.000 | 0.536 | 0.930 | 0.834 | 0.001 | 0.003 | 0.132 | 2.0e-03 |

Both arms memorise S1 on TRAIN (1.000) and DEV stays at 0.535/0.536: relation net minus unary S1 +0.001 [-0.086, +0.085]. The one nominally positive gap - gold-type top1 +0.045 [+0.009, +0.081] - comes from the *unary* arm collapsing at this dose (gold-type top1 0.087, below the 0.114 chance level), not from the relation net improving (it falls from 0.153 to 0.132); selected top1 delta is -0.030 [-0.051, -0.012]. With enough dose the relation net starts to show a few cycles (0.2% of triples) but remains essentially transitive. This does not change the disposition.

## Cost, runtime, memory, latency

| arm | parameters | train s (12 ep) | train s (dose, 60 ep) | peak CUDA MB (training) | CPU ms/root tournament (N=60 / 138) | GPU ms/root tournament (N=60 / 138) |
|---|---|---|---|---|---|---|
| A  unary Bradley-Terry (control) | 145,450 | 11 | 49 | 285 | 0.7 / 1.0 | 1.3 / 1.4 |
| B  Relation Network (primary) | 145,569 | 12 | 54 | 748 | 5.6 / 34.3 | 1.9 / 3.8 |

The relation net needs the full N x N pair matrix at inference (O(N^2) pair evaluations): ~8x (N=60) to ~34x (N=138) the CPU latency of the unary arm and ~2.6x the training memory; training itself is cheap because it samples ~20 pairs per root.

## Outcome catalogue

| pre-listed outcome | observed |
|---|---|
| Relation >> unary on same-type legal pairs and ranking improves | no |
| Relation improves pair accuracy but tournament ranking stays weak | partly: better cross-type S2/S4 pair accuracy, no S1 gain, ranking not improved (Copeland does not rescue it) |
| Relation ~ unary (pair interaction adds little beyond scalar utility) | **yes** for within-type: gold-type top1 identical, S1 slightly lower, graph transitive to ~1e-6 |
| Relation learns legal-vs-illegal only (coarse partition trap) | no: its S3 is lower than unary's; its gains are cross-type selected comparisons |
| TRAIN pair accuracy high, DEV near chance | **yes**: S1 0.95 -> 0.55; at the dose diagnostic 1.00 -> 0.54 |
| Relation creates many cycles | no: essentially none |

## What this does and does not conclude

- Concluded: an exactly antisymmetric pairwise relation function, given the same labels, data and dose as a matched unary utility, did not recover within-type preference on these frozen trained-E candidate states; what it learned is transitive and utility-like, and it memorises TRAIN relations that do not transfer.
- Not concluded: that pairwise comparison cannot help with other inputs or architectures (attention, richer pair features, cross-candidate context were excluded by design); that a different pair-sampling or loss scheme would fail; anything about other seeds (none run: the rule was not met); anything about unseen renderings.
- Caveats: (a) S1, the primary mechanistic coordinate, has only 134 DEV roots / 185 pairs, so a +0.10 effect would be hard to certify and a small effect cannot be excluded; (b) the frozen argument-overlap slice was degenerate (post-hoc refinement provided); (c) the unary control does substantially worse on S2 than the earlier CE scorer (0.801 on the same population), because the frozen stratum weights deliberately emphasise the hard S1 stratum; (d) the dose diagnostic is single-dose and exploratory in purpose; (e) context rows are sealed sibling results, not the control.
- The next experiment is **not** started from this one.

## Artifacts

| arm |  | sha256 |  | sha256 |
|---|---|---|---|---|
| A  unary Bradley-Terry (control) | epoch 0 | 4f14040eaeee40d1eafb... | epoch 12 (scored) | e33151ba6c2ef8002f01... |
| B  Relation Network (primary) | epoch 0 | 64d3b16b9e0253107d44... | epoch 12 (scored) | 61084ab0a87a932be9f6... |

`SPECIFICATION.json` (frozen before DEV scoring) - `INPUT-IDENTITY.json` - `PAIR-SUPPORT.json` - `OVERFIT-CHECK.json` - `ENGINEERING-RECEIPT.json` - `runs/seed0/` (checkpoints, per-root vectors, metrics, `COMPARISON.json`, `INVARIANCE-QUALIFICATION.json`, `REPLAY.json`, `scoring-cost.json`) - `DOSE-DIAGNOSTIC-PLAN.json` / `DOSE-DIAGNOSTIC.json` / `DOSE-DIAGNOSTIC-REPLAY.json` / `dose-diagnostic/` - `POSTHOC-OVERLAP.json` / `POSTHOC-OVERLAP-REPLAY.json` - `CONTEXT.json` - `DISPOSITION.json` - `ANALYSIS-ADDENDUM.json` - `SEALED.json`.
