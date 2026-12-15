# GR-03 · Observation contract (A0, V01)

Extends the GR-02 observation (key, inconsistency quarantine, world digest, fixed purpose, no gold).

| Kind | Payload | Used in |
|---|---|---|
| `structural` | envelope, semantic program | GR03-S |
| `denotation` | envelope, world, one of four statuses | GR03-D |
| `applicability` | envelope, `applies` or `does_not_apply` | qualification in both; acquisition only where declared |

- Denotations are unambiguous assertion propositions. `FIND` results and ambiguity sets are never treated as statuses.
- **`applicability` is a new kind, declared here.** Positive demonstrations alone cannot show that a near-miss should not match, and a status cannot be given for a sentence that has no meaning. It carries no program. Approved by the owner on 2026-12-08: positive and negative applicability observations are supplied supervision, counted separately from program and denotation observations.
- **Non-applicability is not refutation.** `REFUTED` means the sentence matched and its proposition is refuted by the world; it is never read as `does_not_apply`, nor the reverse.
- Demonstrations arrive pre-grouped by construction. The grouping is supervision and is disclosed.
- GR03-S and GR03-D trials use separate target families, separate registries and separate learner processes. Nothing learned in one seeds the other.
- Worlds come from the oracle: random, asymmetric, correlated, decorrelated, contradictory, scope-sensitive, equivalent and out-of-space families. The learner cannot choose or change them.
