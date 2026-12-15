# AE-03 information-authority contract

| Party | May read | May not read |
|---|---|---|
| Environment | hidden function, noise draws, change times | — |
| Learner / policy | its observations (input, revealed output, source id, event id), the declared family, the declared noise level when the cell says so, the query input, action pool and costs | hidden function, true noise draws, change times, evaluator targets |
| Evaluator | everything, only after the prediction or action is returned | — |

Rules:
1. A simulated outcome used for planning is a prediction, never evidence. Only
   the environment's `observe` result updates a learner.
2. Internal computation does not advance the experience clock or add evidence.
3. A reference that is given generative parameters (true noise level, true
   hazard) is labelled `INFORMED_REFERENCE`. It is an upper reference, not a
   competitor.
4. A learned model is supervised only on its training seeds. Selection uses dev
   seeds. Evaluation seeds are read once for scoring.
5. No label produced by an implementation is used to verify that implementation.
   Exact posteriors are checked by a second implementation and against the
   environment's hidden function.
