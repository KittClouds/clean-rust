# Claudia - antisymmetric pairwise Relation Network tournament (frozen contract)

**Question (one sentence).** Does an explicit antisymmetric candidate-vs-candidate relation function recover within-type preference that
unary scoring cannot? (Does candidate choice require a relation g(x_i, x_j) that cannot be reduced to u(x_i) - u(x_j)?)

Context: the preceding partitioned-PL experiment (same directory tree) showed partitioned PL learns legal > illegal but fails
selected > other legal. This experiment targets that fine relational term directly. It isolates **explicit pairwise comparison**:
no attention, recurrence, LoRA, legality head, Plackett-Luce, cardinality head or graph machinery.

## Data

BANK-v3-core synthetic-only, release `84f0a7e13032e8cdfcecc862217bb33ca23568fade64fafeef410327eb996f12`. Endpoint-eligible roots only
(TRAIN 1,333 / DEV 333), canonical primary rendering, all canonical candidates retained, protected evaluation never opened.
The frozen trained-E inputs and the TRAIN-only standardisation are exactly those of the partitioned-PL experiment (Phase 6A caches, re-verified
read-only in `INPUT-IDENTITY.json`). Candidate token (365): `[cs 320; e 32; action-type one-hot 9; argument presence 4]`.
Never inputs: gold legality, selected/optimal ID, transition distance, simulator state, candidate order/index, protected truth. Entity IDs are used
only to SLICE diagnostics (argument overlap), never as model inputs. Gold partition information builds TRAIN comparison labels only.

## Arms (same labels, data, optimizer, dose)

* **Common candidate projection P:** `365 -> 128 -> GELU -> 96`, identical initial weights in both arms.
* **A unary Bradley-Terry:** `u_i = f(P(x_i))`, `r_ij = u_i - u_j`. Unary head `96 -> 297 -> GELU -> 192 -> GELU -> 1`; total 145,450 parameters.
* **B antisymmetric Relation Network (primary):** `h_i = P(x_i)`, `q_ij = phi([h_i ; h_j ; h_i-h_j ; h_i*h_j])`, phi `384 -> 192 -> GELU -> 64 -> GELU -> 1`,
  `r_ij = q_ij - q_ji` (exactly antisymmetric by construction, `r_ii = 0`); total 145,569 parameters (0.08% apart).
  Plain layers: no residual / LayerNorm (decided before any DEV scoring; the overfit check showed no numerical instability).

## Comparison labels (TRAIN)

Per eligible root P1 = selected, P2 = other legal, P3 = illegal. Labelled relations only where the partition order determines them:
selected > legal-other, selected > illegal, legal-other > illegal. **No** labels for legal-other vs legal-other or illegal vs illegal; no tie is made a win.

| stratum | pairs | cap | weight |
|---|---|---|---|
| S1 selected > SAME-TYPE legal-other | all | - | 1.00 |
| S2 selected > any legal-other | all | - | 0.50 |
| S3 legal-other > illegal | sampled | 8 pairs / root | 0.25 |
| S4 selected > illegal | sampled | 8 pairs / root | 0.25 |

S1 is a subset of S2 by design. A stratum a root lacks is absent for that root (never substituted). Sampling is a pure function of
`numpy.random.default_rng([seed, epoch, root])`; both arms consume identical pair tables. Stratum supports are reported before training
(`PAIR-SUPPORT.json`). Evaluation enumerates the COMPLETE relevant populations.

## Loss (identical for both arms)

Pairwise logistic (Bradley-Terry) `-log sigmoid(r_ij)` per winner > loser pair; mean within root, then mean over the roots that HAVE the stratum, then the frozen
weighted sum over strata.

## Inference: tournament scores

`T_i = (1/(|U|-1)) sum_{j in U, j != i} r_ij` (mean, so set size does not rescale it). Ranking by T over the full candidate set. **Primary within-type diagnostic =
gold-type-ONLY tournament** (T recomputed inside the selected action type; gold type is diagnostic only). Secondary views: full-universe tournament then restrict;
and a **Copeland win-fraction** aggregator (ties broken by Borda) - pre-declared because a mean of raw logits also averages UNLABELLED pairs whose margins are
unconstrained (observed in the TRAIN-only overfit check: all labelled pairs correct yet Borda top1 0). Copeland is outside the survival rule.

## Training (fixed; no checkpoint selection)

Seed 0 (primary), 12 epochs, AdamW lr 3e-4, weight decay 0.01, grad clip 1.0, cosine to 0 per step (no warmup), root batch 32, FP32; same root order, same pair
tables, same schedule; epoch 12 is the scored endpoint (CPU/FP32). Every epoch recorded, none selected on.

## Verification before model contact

Unit tests (37): `r_ji = -r_ij`, `r_ii = 0`, candidate-permutation equivariance of R and of T, padding invariance, mean-tournament order invariance, batch packing,
pair orientation, pair logistic loss against a hand calculation, root-stratum weighting against brute force, roots with many pairs do not swamp roots with few, empty S1 /
single-candidate / two-candidate roots, pair-sampling determinism and caps, only determined orders are labelled, unary BT relation == u_i - u_j, gradients through both
pair arguments, a **negative-control non-antisymmetric network that the same detector catches**, hand-computed evaluator case (pair populations, slices, coherence,
primary vs secondary tournament), cycle count and transitivity vs brute force, tiny synthetic overfit of both arms, and the Borda-vs-Copeland aggregation case.
Real-data: a TRAIN-only overfit check (`OVERFIT-CHECK.json`, no DEV contact) and a full real-data qualification of both arms (antisymmetry, orientation,
permutation, padding, packing, negative control).

## Evaluation (all 333 eligible DEV roots; also eligible TRAIN for the generalisation wall)

Ranking: selected top1 / MRR / top3 / top5 / mean rank; gold-type top1 / MRR / mean rank; best-optimal rank and optimal top1 / MRR.
Pair discrimination (accuracy, root-mean accuracy, pairs, contributing roots, paired root bootstrap CI): S1, S2, S3, S4, selected > every same-type alternative.
Slices of the labelled pairs: same / different action type, both legal / one illegal, argument overlap / none; candidate-count bands 1-28, 29-64, 65-128, 129-171.
Coherence (descriptive, not a gate): 3-cycle fraction, Condorcet-winner frequency, selected-is-Condorcet-winner, selected tournament margin and margin over the
runner-up, approximate transitivity P(r_ik > 0 | r_ij > 0, r_jk > 0). Historical references (sealed Phase 6A best independent scorer, Phase 7A SetRank, partitioned-PL
experiment CE scorer) are shown for context only and are NOT the control; the scientific comparison is relation net vs matched unary BT.
Paired canonical-root bootstrap: 2,000 resamples, seed 20261003. Primary mechanistic coordinate: S1 (DEV: only 134 roots / 185 pairs).

## Survival rule (prospective; relation_net minus unary_bt)

* **ranking route:** gold-type top1 delta >= +0.05 with paired 95% lower bound > 0, OR gold-type MRR delta >= +0.03 with lower bound > 0 (gold-type-only Borda tournament).
* **guard:** unrestricted selected top1 delta >= -0.02 (point estimate).
* **mechanism:** S1 root-mean pair accuracy delta >= +0.10 with positive paired 95% lower bound.
* **SURVIVES** = ranking route AND guard AND mechanism. **RANKING_IMPROVED_MECHANISM_NOT_SUPPORTED** = ranking route AND guard but mechanism not met (result preserved; the relational
  hypothesis is NOT called supported). Otherwise **DOES_NOT_SURVIVE**: seal; no widening, attention bolt-on, loss redesign or pair-sampling rescue.
* If SURVIVES: confirmation seeds 1 and 2 under this exact design. Failure means *this relation-network construction on these frozen states did not recover the relation*.

## Pre-declared secondary diagnostic (outside the survival rule)

One extra dose, declared before training and run regardless of the primary result: both arms, lr 3e-3 and 60 epochs, everything else identical
(`dose_diagnostic.py`, `DOSE-DIAGNOSTIC-PLAN.json`). It only asks whether TRAIN pair accuracy can become high and whether DEV follows.

## Deliverable

Sealed experiment: BANK identity, frozen-state hashes, candidate ABI, pair-generation contract, stratum supports, both architectures and parameter counts, all unit tests,
training specification and curves, pair / tournament / ranking metrics, candidate-count and relation slices, cycle / transitivity diagnostics, paired bootstrap comparisons,
runtime / memory / latency, checkpoint hashes, fresh-process replay, final disposition. The next experiment is **not** started from this one.
