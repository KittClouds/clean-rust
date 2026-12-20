# GR-02 · Acquisition calculus (A0, V01)

Prospective. Not implemented.

## 1. Objects

```text
LexicalIdentity   = (lemma, interface)           interface: binary predicate over two entities
Hypothesis  h     = (predicate_id, version, subject_role, object_role)
H0                = all h from the K0 snapshot with: arity 2, both roles entity,
                    and a supplied subject/object role map entry
```

Forms of one lemma (`daxes`, `daxed`, `dax`) are linked by the envelope. The learner does not discover morphology. The subject/object role map is supplied per candidate predicate; role permutations are not hypotheses.

`H0` is ordered by predicate key bytes. `|H0| = 0` is `NO_COMPATIBLE_HYPOTHESES`, distinct from exhaustion.

## 2. Prediction and filtering

```text
Predict(h, o) = Complete(s)   s in {UNKNOWN, SUPPORTED, REFUTED, BOTH}
              | Unresolved(cause)    budget, invalid program, non-RESOLVED transduction
H(t+1) = { h in H(t) : Predict(h, o) is Unresolved, or Predict(h, o) = o.status }
```

An unresolved prediction never eliminates. It is recorded, and `h` stays flagged until a later run resolves that same `(h, o)` pair.

If transduction of `o` under `h` yields several programs (an ambiguous construction), the observation is `UNSUPPORTED_TARGET` for acquisition and changes nothing. Acquisition observations use unambiguous constructions only.

## 3. Properties that hold by construction

- **Order independence of the survivors.** The viable set is the intersection of per-observation compatible sets, so permuting observations cannot change it. Which observation is recorded as *first* eliminating a hypothesis does depend on order.
- **Soundness for in-space targets.** If the target is in `H0` and every observation states its true status in its world, the target cannot be eliminated.
- **No unjustified singleton.** Hypotheses that predict the same statuses on all observations are eliminated together or not at all.

These are implementation obligations to test, not experimental discoveries.

## 4. Information per observation

One observation has four possible answers, so it splits `H` into at most four classes and carries at most 2 bits. A procedure that must be able to isolate **any** of `n` candidates needs at least `ceil(log4 n)` observations in the worst case: 2 for `n = 16`. A particular target can be isolated by one observation, if its answer is unique to it (for example partition sizes 1, 7, 5, 3). With `U(H) = log2 |H|`, the realised reduction is `U(H(t)) - U(H(t+1))`; it is 0 for a redundant observation. Exhaustion is reported as such and `U` is not computed.

## 5. States and outcomes

Lifecycle: `OBSERVED -> HYPOTHESIZED -> SUPPORTED -> IDENTIFIED -> QUALIFIED -> PUBLISHED`.

Outcome, evaluated in this order and reported separately from lifecycle:

1. conflicting answers for one observation key -> `INCONSISTENT_OBSERVATIONS`
2. `H0` empty -> `NO_COMPATIBLE_HYPOTHESES`
3. any viable hypothesis with an unresolved prediction, or a work limit hit -> `INCOMPLETE`
4. `|H| = 0` -> `HYPOTHESIS_SPACE_EXHAUSTED`
5. `|H| > 1` -> `UNDERDETERMINED`, listing observationally indistinguishable classes
6. `|H| = 1` -> `IDENTIFIED`

`SUPPORTED` means at least one informative observation has been consistent with a nonempty `H`.

## 6. Active selection (design only; not authorized to implement)

For an available but unanswered observation `o`, the predictions partition `H` into classes `H_y`. Under uniform weights the expected gain is the entropy of that partition:

`IG(o) = U(H) - sum_y (|H_y|/|H|) U(H_y) = - sum_y p_y log2 p_y`, which is at most 2 bits and is 0 when all hypotheses agree.

A selector would take the largest `IG`, breaking ties by observation id. Whether it is worth building depends on how many redundant observations the passive campaign measures.

## 7. Limits

| Limit | Value |
|---|---|
| Candidates | 64 |
| Observations per trial | 64 |
| K0 steps per prediction | 10,000 |
| Total predictions per trial | 4,096 |
