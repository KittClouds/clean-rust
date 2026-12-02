# DEVELOPMENT-CHARTER · CLAUDIA-GF

> **Campaign:** `CLAUDIA-GF` (Greenfield Continuation of the Claudia World-State Architecture Line)  
> **Scope:** Upstream relational world-state representation, variable binding, declared-completeness & multi-hop inference, and bounded-inquiry / consequence transition reasoning over `BANK-v3-expanded`, `BANK-v4`, and `BANK-v5` (typed public inputs only; no pretrained LM backbones; no sealed transfer/eval contact).

---

## 1. Research Philosophy

1. **Mechanistic Competence Over In-Distribution Saturation.** Standard in-distribution accuracy on `BANK-v3-expanded` saturates (`1.0000` across `graph`, `recurrent`, `recurrent-cond`, and `tp`). Architecture design must target the structural gaps revealed by counterfactual & OOD diagnostics:
   - *Declared-completeness negation vs fact-presence shortcuts* (`deletion-A` vs `deletion-B`),
   - *Undeclared-slot role-swap generalization* (`role-swap undeclared-UNKNOWN`),
   - *Multi-hop / deeper propagation* (`BANK-v4` / `BANK-v5` planning, Sokoban, graph, bounded inquiry where `BANK-v3`'s 1-hop clauses left recurrence inert),
   - *Size & entity-cardinality extrapolation* (`stages 0-7` -> `8-9`, and `<= 24` slots in `BANK-v5`),
   - *Strict equivariances* (random-orthonormal ID binding invariance, entity relabelling, token/candidate permutation, batch/padding invariance).
2. **No Composite Score.** Never collapse distinct capabilities, stages, lanes, or counterfactual probes into a single weighted scalar winner (`FRIZZ-HANDOFF.md` §19, `SPECIFICATION.md` §7). Maintain explicit multi-axis Pareto tracking (`PARETO-CANDIDATES.json`) and per-capability / per-stage reporting (`CAPABILITY-LEDGER.md`).
3. **Deterministic Algebra vs Learned State Separation.** Deterministic Kleene composition (`compose_legality`) and verified DP/algebraic rules remain clean system components; learned world-state architectures are evaluated on how faithfully they represent relational structure, variable bindings, slot declarations, transitions, and uncertainty.

---

## 2. Two Independent Dispositions

Every architecture/candidate receives two strictly separated evaluations:

1. **Qualification Status** (Prospective Gate Discipline):
   - Evaluated against pre-registered invariant unit tests (`entity_relabelling`, `token_permutation`, `candidate_permutation`, `padding_batch`, `no_leakage`, `deterministic_legality`), TRAIN-fit/TRAIN-val hygiene, and single-contact or budgeted DEV evaluations logged in `EXPOSURE-LEDGER.jsonl`.
   - Possible statuses: `PENDING`, `QUALIFIED_DEV`, `FAILED_INVARIANCE`, `DISQUALIFIED_CONTRACT_VIOLATION`, `RETIRED`.
2. **Exploration Status** (Mechanistic & Scientific Disposition):
   - Captures *why* a construction succeeded, failed, or localized a new phenomenon (e.g., shortcut localization, parameter-efficiency frontier, OOD probe dissociation, diagnostic oracle-decomposition signal), regardless of whether it qualifies for promotion.
   - Possible statuses: `BASELINE_PRESERVED`, `PARETO_FRONTIER`, `DIAGNOSTIC_SIGNAL`, `MECHANISTIC_FAILURE_LOCALIZED`, `INERT_OR_REDUNDANT`, `EXPLORATORY_CANDIDATE`.

---

## 3. Small-Subset Fit, TRAIN Growth & Retirement Adequacy Rules

Inherited from `BANK-v4/CONTRACT-v02.json` (`fit_adequacy`) and `Claudia/SPECIFICATION.md`:

1. **Small-Subset Fit Check (Mandatory Pre-Condition):** Before concluding an architecture fails due to representational incapacity, verify optimization health on a small deterministic TRAIN-fit subset (confirm loss decreases cleanly and zero-bug gradient flow through all binding/recurrent paths).
2. **TRAIN Ceiling & Growth Curve Check:** Track TRAIN-fit and family-disjoint TRAIN-val trajectories (`steps_to_threshold`, final TRAIN-val exactness, TRAIN-val vs DEV gap). An architecture may only be retired (`RETIRE` / `REJECT`) after confirming both optimization adequacy and a clean capacity/budget control (e.g., historical `ruler-deep` and `ruler-30k` controls).
3. **Prospective Freeze Before DEV Contact:** Hyperparameters, step counts, and curricula are chosen exclusively on TRAIN-fit / TRAIN-val. Any DEV contact is logged immediately in `EXPOSURE-LEDGER.jsonl` (no checkpoint selection on DEV).

---

## 4. Gold-Substitution & Public-Input Firewall Rules

1. **Public `model_inputs` Only:** At both training and inference, models receive ONLY public typed fields (facts, declared `complete_slots`, gates, scheduled observations, goal, policy, candidate signatures, public fact queries / request catalogues).
2. **Zero Oracle Leakage or Silent Fallback:** Symbolic or exact DP oracles (`oracle.py`, `reference.py`, `bank-v5-engine`) may ONLY be used for:
   - Offline target validation & unit tests,
   - Synthetic OOD counterfactual probe construction (`role_swap`, `deletion-A`, `deletion-B`),
   - Explicitly labelled diagnostic baselines (`B_det`) or explicitly disclosed proof-pointer supervision (tagged `SCAFFOLD_DEPENDENT` / `DIAGNOSTIC_ONLY`).
   Gold targets, oracle evaluations, and teacher attributes MUST NEVER be substituted into model inputs or silent inference fallbacks.
3. **Gold-Substitution Audit:** Whenever a model appears to achieve exactness, counterfactual deletion/swap probes and `clause/fq` or `P^t=0` / ablation probes must verify whether the model learned the underlying world state or substituted a surface/scaffold/presence proxy.
