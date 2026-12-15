# GR-00 K0 contract v02 · addendum 01 (implementation interpretations)

Scope: decisions made during v02 implementation where `GR00-K0-CONTRACT-V02.md` is silent or needed a concrete choice.
No decision here weakens a requirement of the Owner GO. Each entry states the choice, why, and where it is exercised.
Status: recorded before the Python reference and the defect-injection runs were written, so both follow these choices.

## I-01 · Shadowing is permitted (lexical)
Owner GO section 23 requires "binder shadowing" as a demonstration. An inner binder with the same name shadows the outer one; resolution goes to the innermost binder. De Bruijn indices make this capture-free.
Exercised: `nested_quantifier_and_shadowing_resolve_to_innermost_binder`, `shadowed_binder_in_nested_forall_uses_inner_value`.

## I-02 · Empty `str` literals are not representable (R-28)
Contract section 6 says HEX is "non-empty". The empty string therefore has no canonical encoding. The reader rejects `(value str )` as `SYNTAX`, and a zero-length hex value as `InvalidExpression(BAD_LITERAL)`. Fixture member `str:` with no digits is a malformed member. The alternative (a sentinel encoding for "") would change the canonical grammar, so it is not taken.
Exercised: `literal_rules_are_exact`.

## I-03 · Source identity is over the written text (contract section 7)
The source identity hashes the trimmed expression text as written. Two spellings of one proposition (role order, binder names, operand order) have different source identities but equal canonical, semantic and instance identities. This follows section 7 exactly; it is noted because it is easy to misread.
Exercised: `role_order_in_input_does_not_change_canonical_identity`, `alpha_equivalent_binders_have_identical_identity`.

## I-04 · Predicate keys are sorted by bytes in semantic identity
Section 7 says "ascending order of PRED@V". The order used is bytewise order of the string `PRED@V`, so `OWNS@10` sorts before `OWNS@2`. Versions are not compared numerically. Both implementations use the same rule.

## I-05 · Context identifiers are checked on every operation
`validate_closed`, `validate_find` and admission check the context identifier (`InvalidExpression(BAD_IDENTIFIER)`). A context needs no prior declaration; its evidence set is empty until something is admitted.

## I-06 · ASSERT and ADMIT use the latest published generation
The fixture lines for `ASSERT` and `ADMIT` carry no `@<generation>`. They validate against the latest published generation at the time of the statement. `ASK` and `FIND` always name their generation.

## I-07 · Role errors are `InvalidExpression`; wrong role type is `TypeMismatch`
Section 4 lists role errors without a class. They are `InvalidExpression(DUPLICATE_ROLE | UNDECLARED_ROLE | MISSING_ROLE)`. A value of the wrong type for a declared role is `TypeMismatch(ROLE_TYPE)`. Checks run left to right, with `MISSING_ROLE` after all bindings.

## I-08 · FIND identities
FIND reports the source identity of the whole `(find ...)` text and the context snapshot. It does not report semantic or instance identities, because the body has a free binder and the contract defines identities for closed propositions (section 7). This is an explicit limit, not an omission.

## I-09 · Fixture output
Result and error lines are tab-separated: `<fixture>\t<op>\t...`. Errors are `<fixture>\t<op>\tOP_ERROR\t<Class>\t<code>`, where `<op>` is the query or receipt identifier or `line:<n>`. This is the contract's `OP_ERROR <Outcome> <code>` with the fixture and op fields added for traceability. Declarations print nothing on success. Format errors stop the run and print nothing to stdout (exit status 2).

## I-10 · Domain member tokens are typed by the domain
An entity-typed domain takes bare entity identifiers. Every other domain takes `<kind>:<value>`, and the kind must equal the domain's member type. This removes the ambiguity between an entity identifier and a literal prefix.

## I-11 · Empty incomplete domains
An incomplete domain with no members gives UNKNOWN for both EXISTS and FOR_ALL, and no candidate is evaluated and no step is spent. This follows section 13 ("empty gives UNKNOWN").

## I-12 · Registry domain generation
Domains live inside the registry snapshot, so a domain is published together with its generation. `domain_generation` equals the registry generation, as section 9 requires for K0.

## I-13 · Budget accounting
A step is counted only if it is accepted. A step that would exceed the budget is refused and not counted, so a reported `steps` value never exceeds the budget. Exhaustion inside a quantifier returns `Incomplete` with the steps used so far.

## I-14 · Defect injection is applied to scratch copies
The qualified source tree contains no defect switches. Each defect is a textual mutation applied to a copy of the crate in scratch space, with the mutated file's SHA-256 recorded. A mutation must match its target exactly once or the run stops.
