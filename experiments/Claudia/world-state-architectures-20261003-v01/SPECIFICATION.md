# Claudia - BANK-v3-expanded upstream architecture campaign (frozen specification)

**Question.** What architecture best turns the bank's explicit relational world into a reusable computational state?
The campaign works UPSTREAM of action selection: observation -> world representation -> candidate grounding -> clause state (SATISFIED / VIOLATED /
UNKNOWN / NOT_APPLICABLE). Legality is never a model output: it is composed deterministically (signed-clause Kleene conjunction).

## 1. Data (read-only upstream)
`C:\phoenix-target-overgraph\bank-v3-expanded-20261003-v02`, bound by `RELEASE-SEAL-v03.json`, `SEAL-REPLAY-v03.json`, `FRIZZ-HANDOFF-v03.json` (+ unchanged
`FRIZZ-HANDOFF.md`); entry point `source/runtime_loader.py` (sha-verified `loader.batches`). TRAIN 42,000 roots / 21,000 families; DEV 6,900 / 3,450.
Synthetic-only. **Protected evaluation is never opened.** Model input = the public `model_inputs` only (`source/prep.py` caches them with the teacher/diagnostic
targets in a separate field; `test_all.py::test_inputs_independent_of_targets` proves the tokenised input is invariant to every target field).
The two renderings of a root share byte-identical structured fields (`same_structured` = 1.0 on all 48,900 roots), so a typed model sees ONE input per root;
the renderer-family slice is therefore moot for typed models and is reported as such (text-reading models are out of scope here).

## 2. Model-facing ABI (`source/data.py`)
A root is a SET of typed tokens - FACT (AT, CONNECTED, STATE, HOLDS, CONTAINS, BLOCKED), SLOT (declared-complete edge/location/state slots), GATE (edge + condition),
SCHED (scheduled observations), GOAL, POLICY (cost, permission per action type) - whose arguments are POINTERS to entity indices (<= 40 entities, <= 203 tokens
in practice; no truncation anywhere), plus candidates (action type + role-named entity pointers, <= 83) and fact queries (<= 144). Entity names are opaque and entity
indices arbitrary: every batch draws fresh random ORTHONORMAL id vectors per root (`core.make_ids`), so variable binding must be learned from structure
(`test_entity_relabelling_equivariance`). Outputs per candidate x 27 primitive clauses: 4-way status (NOT_APPLICABLE is learned for the 5 variable clauses
only: container variants and gated edges); per candidate permission; per fact query 3-way status. Loss = per-root mean (clause + 0.5 fact-query + 0.25 permission),
mean over roots (never weighted by candidate multiplicity); family batching (whole families, siblings together), family-uniform sampling.

**Symbolic oracle** (`source/oracle.py`, validated against the teacher: 99.98% of 1,165,384 TRAIN clause entries; the residual is container-ness hidden in the
uncertainty stage). It is used only for tests, synthetic counterfactual gold, the clause-atom pointer supervision of the proof generator, and diagnostics - never as input
or fallback. **Public-scaffold finding:** every clause is exactly a (sign-adjusted) function of one public fact-query atom (100% coverage and agreement); the proof
generator exploits this explicitly and is labelled as such.

## 3. Splits and contact discipline
TRAIN-fit / TRAIN-val: deterministic family-disjoint split, every 10th family per stage = validation (2,100 families / 4,200 roots). All design decisions (feasibility,
curricula, steps) use TRAIN-val only. **DEV is scored exactly once per frozen checkpoint** by `dev_eval.py` after this specification and the source tree are hashed in
`FREEZE.json`; no model, step count or configuration is chosen on DEV. Every DEV contact is logged in `LEDGER.md`.

## 4. Architectures (all d_model 128 unless stated; shared Embedder/Heads/loss)
| id | description |
|---|---|
| ruler | ordinary typed cross-attention: candidate/query tokens -> world tokens, 1 cross-attention layer (4 heads), 1 FFN, primitive clause heads |
| graph | typed graph world model: dense relational tensor over entity nodes + reified gate nodes (14 relation types), 3 unshared relational-GCN layers; candidate arguments are pointers to entity nodes (+ typed edge state of argument pairs). A relation-biased-attention variant lost the TRAIN-only feasibility check on speed/UNKNOWN and is retired |
| recurrent | ONE shared graph layer iterated R times (training R ~ U{1..4} per batch, evaluation R = 1..8), full backprop, nothing detached; reports whether iterations are inert |
| recurrent-cond | same, but the iteration is conditioned on the candidate (H_{t+1} = F(H_t, G, Q)): the world is re-processed per candidate (representation-reuse counterpart) |
| tp | tensor-product / role-binding memory: world written into binding tensors over the id vectors (binary M2, unary M1, factored 3-ary gate binding), candidate roles separately addressable, learned per-action-type role selectors, bilinear unbinding reads incl. a two-hop gate read |
| experts / film | action-conditioned ruler: hard per-action-type expert blocks / type-conditioned FiLM |
| slots8/16/32 | slot-based latent world: K slots written once from the tokens (competitive slot attention, 3 iterations); candidates and queries read ONLY the slots |
| proof-ruler / proof-graph | neural-symbolic proof generator: learned clause template -> pointer to the public fact-query atom -> deterministic (sign-adjusted) composition of the encoder's query statuses; hard pointer at evaluation; NOT_APPLICABLE from the base head |
| energy | structured energy over a candidate's clause vector: ruler unary + learned pairwise tables, exact joint likelihood (enumeration of 4^4 assignments), exact MAP; gold never in the energy |

## 5. Evaluation (frozen, `source/evaluate.py`)
Per DEV root, family-grouped bootstrap (1,000 resamples, seed 20261003, families resampled whole) for: clause accuracy; candidate exact clause vector; root exact
clause set; root exact all (clauses + permission + fact queries); composed legality accuracy; UNKNOWN precision/recall/F1 (clause, fact query, UNRESOLVED candidate);
applicability (NOT_APPLICABLE) accuracy; fact-query accuracy; permission accuracy. Slices: curriculum stage (grounding, single-clause, composed, effects, consequence,
same-type, mixed, uncertainty, integrated-acquisition, integration), action type, one- vs multi-clause candidates, candidate-count band (<=4, 5-15, 16-40, 41+), fact-count band,
UNKNOWN stage vs fully observed. Counterfactual (sibling pairs, 3,450 DEV families): flip recovered, unrelated stable, whole-pair exact, per stage.
Generalisation tests: (a) **size extrapolation** - train only on stages 0-7 (13-entity worlds, <=15 candidates), score on stages 8-9 (up to 40 entities, 65 facts, 83 candidates);
(b) **synthetic oracle-gold counterfactuals** on fully observed DEV roots (oracle-consistent roots only; the sets are a pure function of the DEV roots and fixed seeds): role swaps (two argument-role values of a real action are exchanged; results split into *in-domain* gold - no UNKNOWN - and *undeclared-slot* gold - the swap puts an entity into a role whose location/state slot is undeclared, so the algebra says UNKNOWN; per swap type reported), single-fact deletion with the declared-complete slot kept (gold: absence-based VIOLATED), and fact deletion together with its slot declaration (gold: UNKNOWN); recovered flips by deleted predicate and the predicted-status histogram are reported. These probe whether a model implements the declared-completeness algebra or a shortcut that the training distribution cannot distinguish (in training a declared location slot always co-occurs with an AT fact); they are labelled OOD diagnostics, not bank-defined test cases. (c) **id invariance**: prediction
change under a different random id draw; (d) **depth scaling** R = 1..8 for recurrent models; (e) **representation reuse and cost**: latency / peak memory / parameter count at
1, 4, 16, 64, 83 candidates and encode-once vs re-encode-per-candidate; (f) three seeds (0,1,2) of ruler, graph, recurrent, tp for seed variance.
TRAIN-nearly-perfect / DEV-near-chance is checked by reporting TRAIN-val vs DEV side by side.

## 6. Runs (frozen training list, `source/campaign.py`)
All: AdamW lr 1e-3 (400-step warm-up, cosine to 5%), wd 0.01, grad clip 1, batch = 16 families (32 roots), 10,000 steps, seed 0, flat family-uniform curriculum, TF32,
final step is the model (no checkpoint selection). Curriculum ablation: staged with rehearsal (grounding -> single -> composed/effects -> UNKNOWN -> integration; each phase
50% new group / 50% rehearsal of earlier groups; final 45% family-uniform over everything) for ruler, graph, tp. Replicates: seeds 1,2 for ruler, graph, recurrent, tp.
Extrapolation: stages 0-7 only, 6,000 steps, for ruler, graph, recurrent, recurrent-cond, tp, slots16, experts, proof-graph, proof-ruler.

## 7. Disposition rules (prospective; there is no single numeric winner)
A model is judged on strengths: (1) exactness (DEV root_exact_all and candidate exact, with CI); (2) counterfactual consistency (flip recovered, pair exact; synthetic role-swap and
fact-deletion exactness); (3) UNKNOWN detection F1; (4) size extrapolation (stages 8-9 candidate exact after training on 0-7); (5) depth scaling (recurrent: accuracy at R=8 vs R=1
and R = training max; **inert** if |acc(R) - acc(1)| < 0.005 for all R); (6) reusable state (accuracy-preserving encode-once; latency ratio at 83 candidates); (7) role-binding
generalisation (role-swap exactness, id-invariance flips); (8) parameters / latency. **PRESERVE** if it is best or statistically tied for best on >=1 strength where the
rest are materially worse (> 2 pp or CI-separated), or if it is >= 2x cheaper at matched exactness. **RETIRE** if it only matches coarse accuracy (within 1 pp everywhere) with no
cost advantage. **INTEGRATE** = PRESERVE and its strength is complementary to another preserved model. Failures to reach the ruler on the grounding-class stages are reported as
REJECT with a failure analysis.

## 8. Deliverable
Sealed campaign: BANK identity, ABI, per-architecture spec / parameter counts / training contracts, TRAIN-val and DEV curves and tables, per-capability / exact-clause / UNKNOWN /
counterfactual / role-binding / composition metrics, reuse and latency, failure analyses, fresh-process replays, dispositions, and an architecture map (architecture -> what it is
unusually good at -> where it fails -> whether it deserves integration). Versioned architecture changes are in `LEDGER.md`.
