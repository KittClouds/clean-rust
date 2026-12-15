# GR-00 · Owner decision record C (2026-12-08)

Authorization: `OWNER_DECISION__GRIMOIRE__GR00__V05_TERMINAL_CLOSURE`. These supersede conflicting or unspecified wording in earlier contracts.

1. Publication-time declaration conflicts and rejections report the `PUBLISH` line.
2. Malformed identifiers in registry declarations: `InvalidExpression:BAD_IDENTIFIER`.
3. Noncanonical predicate version such as `01`: `InvalidExpression:BAD_IDENTIFIER` on that declaration, not a format error.
4. Malformed query identifiers: `InvalidExpression:BAD_IDENTIFIER`.
5. Malformed fixture identifiers: fixture format error.

R3's behaviour is adopted in Rust and v03; R3 is unchanged. **These conventions were reconciled after differential exposure. Agreement on them is not independent agreement.**

Also decided: completeness-matrix entries about field naming, the absence of a separate unvalidated type and of a separate role registry are nonblocking representational differences, provided observable semantics and integrity guarantees hold. On successful qualification, freeze the kernel and proceed into GR-01 A1.

## Further reconciliations made after the same kind of exposure

Applying the five showed more differences. These were **not** ruled by the owner; each was settled from the specification, and is equally not independent agreement.

| Case | Now (all three) | Basis |
|---|---|---|
| Bad domain member tokens | rejected at `PUBLISH` with `MEMBER_TYPE`, literal or identifier codes | packet 6.3, 1.2, 2.1; decision 1 |
| `STATE` with a bad context name; duplicate fixture id; file with no block | operation error; format error; format error | packet 2.1, 11.2; amendment 04 |
| Generation or budget with leading zeros | accepted | packet 11.3 says digits |
| Generation or budget beyond 64 bits | `GenerationMismatch`; `ResourceLimit:STEPS` | packet 10.3 |
| Predicate version beyond 32 bits | accepted | packet 2.1 gives no bound |
| Empty role name (`:entity`) | format error | missing token position, packet 11.3; the weakest of these readings |
