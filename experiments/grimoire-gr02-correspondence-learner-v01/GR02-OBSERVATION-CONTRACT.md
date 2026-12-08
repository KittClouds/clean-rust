# GR-02 · Observation contract (A0, V01)

Schema tag `grimoire.gr02.observation.v1`.

```text
observation_id, lexical_identity, envelope (GR-01 schema), context_id,
world = (registry_generation, evidence_generation, world_digest),
expected_status ∈ {UNKNOWN, SUPPORTED, REFUTED, BOTH},
authority = "oracle:<harness label>", provenance, purpose ∈ {acquisition, qualification}
```

Rules:

1. The status is a complete answer for that expression in that exact world snapshot. Missing information is never read as `REFUTED`; `UNKNOWN` and `BOTH` are ordinary answers.
2. The observation carries no predicate, program or role assignment. The anchor's candidate list is empty.
3. **Observation key** = hash of (envelope content, context, world digest). Two observations with one key and equal status are a repetition. With different statuses they are inconsistent supervision.
4. On inconsistency, both observations of that key are quarantined, the viable set is recomputed from the remaining history, the conflict is recorded, and the trial cannot be qualified. The two answers are never merged into `BOTH`.
5. A malformed observation, a wrong snapshot or an unknown world is rejected with a code and changes nothing.
6. The `purpose` is fixed by the oracle before the learner sees anything. A qualification observation is never fed to filtering, including after a failed qualification.
7. `world_digest` is checked before and after every trial. A change is an integrity failure.

Noise that is not a same-key conflict cannot be detected. It appears as exhaustion or as a wrong identification, and the regimes measure it only where it is injected.
