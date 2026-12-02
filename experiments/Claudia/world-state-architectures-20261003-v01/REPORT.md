# BANK-v3-expanded upstream architecture campaign - report

*Question:* what architecture best turns the bank's explicit relational world into a reusable computational state?
*Scope:* upstream only - observation -> world representation -> candidate grounding -> clause state (SATISFIED / VIOLATED / UNKNOWN / NOT_APPLICABLE). Legality is composed deterministically, never predicted. Protected evaluation stays unopened. All numbers below are in `RESULTS-TABLES.md` (generated from the sealed `results/DEV-*.json`); the frozen protocol is `SPECIFICATION.md`; every design change and every DEV contact is in `LEDGER.md`.

## 1. Bottom line

1. **In-distribution accuracy does not separate the structured architectures; it separates them from attention.** Graph, recurrent graph, candidate-conditioned recurrent graph and tensor-product (TP) all reach **1.0000 clause / candidate-exact / UNKNOWN-F1 on DEV** (root-exact-all 0.999-1.000), in 2-3k steps, with identical TRAIN-val and DEV numbers and no TRAIN/DEV wall. The ordinary typed cross-attention ruler stalls at 0.986 clause / 0.958 candidate-exact / UNKNOWN-F1 0.72; tripling its depth (0.95M params) or its training (30k steps) buys only +0.7-1.5 pp. Slots, FiLM and hard action experts never learn the identity binding (about 0.5 on every AT-type clause).
2. **Structure, not capacity or budget.** TP does it with **0.56M parameters**, ruler-deep fails with 0.95M, graph needs 2.5M. TP's learned role selectors independently rediscover the clause templates (MOVE: (src,dst) for CONNECTED/BLOCKED, (agent,src) for AT; DROP: (agent,obj) for HOLDS, (at,target); TRANSFER: (from,obj) ...; `results/TP-ROLE-SELECTORS.json`).
3. **Every clause is exactly a function of one public fact-query atom** (100% coverage and agreement, negative clauses invert). Composing a model's own fact-query answers through a learned clause->atom pointer lifts the ordinary ruler from 0.958 to **0.995** candidate-exact and UNKNOWN-F1 0.72 -> 0.93 (proof-ruler); on DEV 94.7% of the ruler's wrong clauses (4,003 of 4,225) would be right if composed from its own fact-query predictions. The same composition does **not** help graph (0.9994 vs 1.0000): it only adds the pointer's failures (hidden container-ness). This is a property of the public scaffold, not of any architecture.
4. **Perfect in-distribution scores do not show the algebra was learned.** Two oracle-gold probes expose it: deleting a supporting fact while the *declared-complete slot* stays should give VIOLATED; deleting fact and slot should give UNKNOWN. **TP implements the declared-completeness algebra (A: 0.888 flips recovered, pair-exact 0.873; the graph family 0.03-0.07)**; the graph family reads *fact presence* (on TRAIN-val roots every deleted AT became UNKNOWN: 886/888) and does well on B (0.86-0.89) where TP drops to 0.76. The training distribution cannot tell the two apart because a declared location slot always co-occurs with an AT fact - a **bank gap**, not a model fault.
5. **Recurrent iteration is inert here.** The shared-weight graph layer is exactly as good at R=1 as at R=8 (cand-exact 1.0000 for R=1..8; gate-hop clause 1.000 at R=1). No clause in this bank needs more than one propagation round, so depth scaling cannot be demonstrated; the useful result is that the weight-shared layer matches the 3-layer graph with half the parameters.
6. **Size extrapolation separates TP and recurrent-cond from the rest.** Trained only on stages 0-7 (13-entity worlds, <= 15 candidates) and scored on stages 8-9 (up to 40 entities / 83 candidates): TP 1.0000, recurrent-cond 1.0000, graph / recurrent 0.9841 (all residual errors on `TAKE:AT:1`, the container-variant clause), ruler 0.827, slots 0.44, experts 0.49.
7. **There is no single winner.** Preserve TP (cheapest exact model, algebra-faithful, extrapolates) and the graph (presence/UNKNOWN-by-absence robust, learns adjacency exactly); their failures are complementary (probe A vs B). Retire the ordinary attention family as a world-state candidate, keep the proof-pointer *diagnostic*.

## 2. What was built

* **ABI** (`data.py`): a root is a set of typed tokens (facts, declared-complete slots, gates, scheduled observations, goal, policy) with entity *pointers*; candidates (type + role-named pointers) and fact queries are likewise pointers. Entity ids are meaningless: every batch draws fresh random orthonormal id vectors, so variable binding must be learned (tests: entity-relabelling equivariance, candidate/token permutation invariance, padding/batch invariance, for every architecture). Max 203 tokens / 40 entities / 83 candidates / 144 queries - no truncation.
* **Oracle** (`oracle.py`), reverse-engineered from public inputs, matches the teacher on 99.98% of 1,165,384 TRAIN clause entries (residual: container-ness hidden in the uncertainty stage). Used only for tests, synthetic counterfactual gold, and pointer supervision - never as input.
* **Protocol**: family-disjoint TRAIN-fit / TRAIN-val; DEV scored once per frozen checkpoint (35 runs; `FREEZE.json` -> `FREEZE-2.json` after the two capacity controls were added, before any DEV contact); family-grouped bootstrap; 20 unit tests (they caught two real bugs: gate-row order leaked into the graph; the energy MAP read-out overwrote clause 0).
* **Runs** (all 10k steps, 32 roots/batch, seed 0 unless noted): ruler, ruler-staged, ruler-deep, ruler-30k, energy, experts, film, slots8/16/32, graph, graph-staged, recurrent, recurrent-cond, tp, tp-staged, proof-ruler, proof-graph; seeds 1,2 of ruler / graph / recurrent / tp; nine stage-0-7-only extrapolation runs.

## 3. Results

### 3.1 Headline (DEV, scored once)
| arch | params | cand-exact [95% CI] | root-exact-all | UNK F1 | fq acc | perm acc |
|---|---|---|---|---|---|---|
| ruler | 0.29M | 0.958 [0.956, 0.960] | 0.590 | 0.720 | 0.9992 | 0.950 |
| ruler-deep (3 enc + 3 cross) | 0.95M | 0.965 [0.963, 0.967] | 0.715 | 0.747 | 0.9993 | 1.000 |
| ruler-30k | 0.29M | 0.973 [0.971, 0.975] | 0.684 | 0.759 | 0.9998 | 0.980 |
| energy (exact joint MAP) | 0.29M | 0.962 [0.960, 0.965] | 0.579 | 0.683 | 0.9988 | 0.950 |
| experts / film | 1.48M / 0.45M | 0.818 / 0.692 | 0.262 / 0.088 | 0.34 / 0.34 | 0.999 | 0.98 / 1.00 |
| slots 8 / 16 / 32 | 0.50M | 0.692 / 0.697 / 0.687 | 0.074 | 0.31-0.34 | 0.938 | 0.950 |
| **graph** | 2.49M | **1.0000** [1.000, 1.000] | 0.999 | 1.000 | 1.0000 | 1.000 |
| **recurrent** | 1.31M | **1.0000** | 0.999 | 1.000 | 1.0000 | 1.000 |
| **recurrent-cond** | 1.31M | **1.0000** | 0.999 | 1.000 | 1.0000 | 1.000 |
| **tp** | 0.56M | **1.0000** | 1.000 | 1.000 | 1.0000 | 1.000 |
| proof-ruler | 0.31M | 0.995 [0.994, 0.996] | 0.787 | 0.927 | 0.9993 | 0.950 |
| proof-graph | 2.51M | 0.9994 | 0.992 | 1.000 | 0.9998 | 1.000 |

Seeds (0,1,2): graph, recurrent, tp are identical to 4 decimals on cand-exact; the ruler varies **0.901-0.958** and seed 0 is the best of its three, so the ruler row above is its most favourable seed. The residual 0.0006 root-exact-all gap of graph/recurrent is four `legality-composed` roots where the fact-query statuses of BLOCKED and CONNECTED on the same edge are swapped (a rare blocked-but-not-connected edge); TP gets those right.

Where the ruler fails: stages grounding / legality-single / legality-composed (cand-exact 0.78-0.79, vs 0.98-1.00 elsewhere) and the AT clauses that must separate two roles of one candidate (`OPEN/CLOSE/TRANSFER:AT:1` 0.82-0.86); UNKNOWN recall 0.58 (precision 0.95).

Curriculum: staged-with-rehearsal never beat flat. Graph-staged is still at fact-query 0.984 / root-exact-all 0.508 on DEV after 10k steps (flat: 1.000 / 0.999), tp-staged needs 6.0k steps to reach 0.99 root-exact (flat: 2.5k), ruler-staged is no better than flat. Flat family-uniform sampling is the primary recipe.

### 3.2 Counterfactuals
*Sibling pairs* (3,450 DEV families; intervention types are single-fact edits, goal-role changes, path-length permutations, hidden decisive facts): graph, recurrent, recurrent-cond, TP recover 100% of flipped clauses, keep 100% of unrelated clauses, 100% pair-exact, and are invariant to the random id draw (0 flips). Ruler: 0.77 / 0.98 / 0.61 pair-exact, id-draw flip rate 0.6%; slots / FiLM / experts 0.19-0.38 flips recovered, id-draw flips 5-9%. proof-ruler 0.995 / 0.997 / 0.945.

*Synthetic oracle-gold probes* (T4; OOD diagnostics, not bank-defined cases):

| arch | role-swap in-domain | role-swap undeclared-UNKNOWN | deletion A (slot kept -> VIOLATED) | deletion B (slot dropped -> UNKNOWN) |
|---|---|---|---|---|
| ruler | 0.67 | 0.00 | 0.12 | 0.35 |
| graph | 0.79 | 0.26 | 0.07 | 0.89 |
| recurrent | 0.80 | 0.29 | 0.03 | 0.86 |
| recurrent-cond | 0.78 | **0.34** | 0.06 | 0.88 |
| **tp** | **0.86** | 0.03 | **0.89** | 0.76 |
| proof-ruler | 0.75 | 0.06 | 0.38 | 0.58 |
| proof-graph | 0.83 | 0.08 | 0.11 | 0.76 |

(cells: candidate-exact for role swaps, flipped clauses recovered for deletions; CIs in `RESULTS-TABLES.md`). Role swaps are hard for everyone: the best in-domain candidate-exact is 0.86, and swaps that put an entity into a role whose slot is undeclared (gold UNKNOWN by the algebra) are essentially unsolved.

### 3.3 Depth, reuse and cost
* **Depth**: recurrent and recurrent-cond are flat across R = 1..8 (T7) - the loop is inert on this bank (spec rule: inert if |acc(R)-acc(1)| < 0.005 for all R). A bank with multi-hop clauses would be needed to exercise it.
* **Reuse**: every encode-once model scores a candidate identically alone or in the set (max logit difference ~1e-5; recurrent-cond shows 0.96 on GPU because its per-candidate role marks are scattered with duplicate indices - a GPU nondeterminism, not dependence; CPU 7e-6). On CPU at 83 candidates, encoding the world once is 8-45x faster than re-running per candidate (ruler 21x, graph 16x, tp 8.5x, recurrent 16x) but only **2.2x for recurrent-cond**, whose candidate-conditioned iteration costs 189 ms vs 14 ms for the query-free recurrent graph (13x) for no in-distribution gain. On the GPU all models are launch-bound at this size (5-38 ms, 13-111 MB).
* **Cost at equal exactness**: TP 8.5 ms / 0.56M params, graph 12.4 ms / 2.49M, recurrent 14 ms / 1.31M (CPU, 83 candidates).

### 3.4 Failure analyses
* **Slots (K = 8/16/32 identical), FiLM, hard experts**: ~0.5 on every AT-type clause = chance on S/V; id-draw flip rates 5-9%; slot count is irrelevant (0.692 / 0.697 / 0.687), so the bottleneck is *binding*, not capacity: mixing tokens into slots (or splitting parameters by action type, or conditioning with FiLM) destroys the identity matching that the random-orthonormal-id pointers require. Fact-query accuracy of slots is 0.938 against 0.999 for the ruler. Disposition REJECT; not rescued (spec: do not spend days on an uninteresting construction).
* **Energy**: exact joint MAP adds +0.4 pp candidate-exact over the ruler (0.962 vs 0.958), well inside the ruler's seed spread; the pairwise tables find little joint structure to exploit because errors are *grounding* errors, not inconsistencies between clauses.
* **proof-graph**: slightly *worse* than graph (0.9994 vs 1.0000; uncertainty stage 0.980): where container-ness is hidden the gold pointer is ambiguous (the oracle itself cannot resolve these), and a hard pointer plausibly inherits that.
* **Graph family under size extrapolation** fails only on `TAKE:AT:1`, the container-variant clause whose atom (AT(source,at) vs AT(obj,source)) depends on world structure; TP and recurrent-cond do not.
* **Permission** (a policy lookup) is the ruler's most embarrassing failure: 0.950 = the majority class; ruler-deep and film solve it, ruler-30k reaches 0.980. Attention can not be trusted to find a 9-row table without help.

## 4. Architecture map

| architecture | unusually good at | fails where | disposition (spec rule 7) |
|---|---|---|---|
| **tp** (role-binding memory, 0.56M) | exactness at the lowest parameter count (1.0000 with 0.56M; 2-4x cheaper than graph/recurrent); the declared-completeness algebra (deletion A 0.888); in-domain role swaps (0.86); perfect size extrapolation; exact id invariance; recovers the clause templates unsupervised | deletion B (slot dropped: 0.76) and undeclared-slot swaps (0.03): it treats a missing slot declaration as a missing fact | **PRESERVE** (cost + algebra + extrapolation); **INTEGRATE** with graph |
| **graph** (typed R-GCN, 2.49M) | exact adjacency/gate reasoning; UNKNOWN-by-absence (deletion B 0.89); best undeclared-slot behaviour among cheap models; reusable encode-once state (16x CPU reuse) | reads fact presence instead of slot declarations (deletion A 0.07); loses `TAKE:AT:1` when trained on small worlds; 5x the parameters of TP | **PRESERVE**; INTEGRATE (complement to TP) |
| **recurrent** (shared layer, 1.31M) | matches the 3-layer graph with half the parameters | loop inert (R=1 suffices); same shortcuts as graph | **RETIRE as a recurrent model** (keep the weight-shared one-round graph as the cheap graph variant) |
| **recurrent-cond** (candidate-conditioned, 1.31M) | perfect size extrapolation, best role-swap overall (0.486) and undeclared-slot swaps (0.34) | re-encodes the world per candidate: 13x slower on CPU, 2.2x reuse speed-up, 6x memory; no in-distribution gain; a GPU duplicate-index nondeterminism | **PRESERVE (narrow, diagnostic strength only)**; not recommended for integration |
| **proof-ruler** (0.31M) | the cheapest way to make attention near-exact (0.958 -> 0.995; UNKNOWN F1 0.93); shows the public fact-query scaffold carries the grounding signal | depends on the scaffold; stuck at hidden-container cases; not exact | **RETIRE** as a world-state architecture; keep as the decomposition diagnostic |
| **proof-graph** | none | below graph | **RETIRE** |
| **ruler** (reference) | simplest, fastest (3.5 ms CPU); good on consequence / same-type / integration stages (0.975-1.0) | grounding-class stages 0.78-0.79, UNKNOWN recall 0.58, role-swap 0.67, seed spread 0.90-0.96, permission lookup | **RETIRE** (reference). Controls ruler-deep / ruler-30k show the gap is not capacity or budget |
| **energy** | exact joint decode of a candidate's clause vector | no gain over ruler | **RETIRE** |
| **experts / film / slots8-32** | none (slots: smallest per-step cost) | never learn identity binding; fail every counterfactual and id-invariance test | **REJECT** |

## 5. Caveats - what this does not show
* The bank saturates: four architectures are indistinguishable on every in-distribution metric. All discrimination above comes from (a) attention vs structure, (b) the size-extrapolation split, and (c) oracle-gold probes that are out of the bank's distribution. The probes are labelled diagnostics; their gold assumes the declared-completeness algebra extends to configurations the bank never generates (e.g. an entity with a declared location slot and no AT fact).
* The ordinary-attention family was given one recipe (d=128, lr 1e-3, 10k steps, random-orthonormal ids). Longer training helps it modestly (0.958 -> 0.973); it was not tuned further. Slot / FiLM / expert failures are failures of *this* construction on binding, not a proof that no attention variant works.
* `fact_queries` are public inputs, and the proof architecture exploits them; the structured models do not need them for clause status (they ground clauses directly) but all models answer them.
* Renderer-family and text slices are moot: the two renderings of each root share byte-identical structured fields, so typed models see one input.
* Recurrent depth cannot be assessed on a bank with no multi-hop clauses; the loop's inertness is a statement about the bank.
* Single bank, synthetic only; no statement about learnability of the bank's text renderings, about candidate *selection* (explicitly out of scope), or about transfer to real observers.
* Staged curriculum underperforming flat is for this schedule (10/12/18/15/45% phases) only.

## 6. Reproduction and seal
`python -B source/test_all.py` (20 tests); `python -B source/campaign.py` (35 trainings); `python -B source/dev_all.py` (scores DEV once per run, create-only); `python -B source/bench.py`; `python -B source/replay_all.py` (fresh-process replays); `python -B source/report.py`. Heavy artifacts (`cache/`, `*.pt`) are git-ignored; the seal records their hashes. See `SEALED.json`.
