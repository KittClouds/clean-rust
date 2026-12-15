# Greenfield Action Semantics · GF0-A

**Status:** frozen for GF0-A synthetic composition only  
**Campaign:** ff-ub-greenfield-00-v01

## Input propositions

Each observer reports one of:

- SELECT(p): select a premise occurrence identified by CandidateId p.
- STOP: the observer selected no continuation.
- UNAVAILABLE: the observer produced no usable action.

The composition context may independently report:

- UNOBSERVED: no terminal fact is supplied.
- GOAL_REACHED: an explicit, independently established public terminal witness.
- NO_APPLICABLE_CONTINUATION: an explicit witness that no legal continuation applies.
- UNAVAILABLE: terminal evidence could not be obtained.

CandidateId is a typed identity, not a menu position, score, string, or truth label. STOP is a distinct enum value and cannot collide with any CandidateId. A menu contains unique CandidateIds; a selected ID outside the menu is an input error.

## GF-C0-Legacy

Historical-compatible binary output:

| Q | N | Legacy output |
|---|---|---|
| SELECT(p) | SELECT(p) | CONTINUE(p) |
| any other valid pair, including STOP, disagreement, or UNAVAILABLE | | STOP |

The Q-first implementation may short-circuit to STOP when Q reports STOP or UNAVAILABLE. It is equivalent to full composition only when observers are deterministic and pure, both use the same frozen candidate identity/menu, N is guaranteed to return a well-formed in-menu action, N has no required side effect or required diagnostic observation, and the caller accepts the same legacy STOP result. A skipped N call cannot detect a malformed N output, so malformed observer output lies outside this equivalence claim. It must not be used where typed disagreement or N telemetry is required.

Legacy STOP is a compatibility action. It does not assert COMPLETE.

## GF-C0-Typed

Precedence and mapping:

1. Validate the menu and all selected candidate IDs. Invalid identities return an input error.
2. GOAL_REACHED maps to COMPLETE. This is the only path to COMPLETE.
3. NO_APPLICABLE_CONTINUATION maps to BLOCKED.
4. UNAVAILABLE terminal evidence maps to BLOCKED.
5. With UNOBSERVED terminal evidence, an UNAVAILABLE observer maps to BLOCKED.
6. With UNOBSERVED evidence, matching SELECT(p) outputs map to CONTINUE(p).
7. With UNOBSERVED evidence, two STOP outputs map to UNKNOWN(StopWithoutTerminalEvidence).
8. Any remaining well-formed disagreement maps to UNKNOWN(ObserverDisagreement).

Consequences:

- Q/N agreement on a candidate can continue.
- Q/N disagreement is not converted into completion.
- Agreement on STOP alone is not proof that the goal is reached.
- An explicit no-applicable-continuation witness blocks continuation but does not claim goal completion.
- Typed results preserve the distinct states CONTINUE, COMPLETE, BLOCKED, and UNKNOWN.

The terminal witness is an abstract input to this pure composition function. GF0-A does not implement or validate a source of terminal evidence.

## Scope of truth

All GF0-A test inputs are hand-authored synthetic enum values. No task truth, historical label, population row, model prediction, hidden family, or oracle assignment enters the operator or tests. Passing these tests establishes only deterministic software composition behavior.
