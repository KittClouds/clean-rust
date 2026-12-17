# DE01 Observer Contract · V01

## Scope and identity

Every run binds an immutable `source_id`, source digest, generation, task ID, consumer ID, typed relationship contract, exact score/arithmetic contract, candidate scope, required output, acquisition menu, and budget. Values without these bindings cannot certify an output.

The observer state is `E = (T, P, g, H, O, S, A, Gamma, C)`: task contract, authority/perspective, generation, nonempty feasible-world set, acquired signature, activated setup/retained fields, admitted operations, dependency ledger, and resource/cost contract.

The implementation distinguishes information that exists, is accessible, is permitted, was acquired, can be inferred, is required, and remains missing. Missing or unobserved data never means a negative fact.

## Observation operation

An operation has an immutable operation ID, source and generation binding, typed input/output schema, authority predicate, exposed distinction, setup group, setup cost, marginal acquisition cost, transformation/source-read classification, byte/work bounds, and failure mode. Transforming an acquired value is not a new source observation. An unadmitted operation refuses before it reads data.

## Exact stopping

For a deterministic truthful finite model, stopping for task `f` is exact only when the current feasible set is nonempty and `f` is constant over it. For interval ranking, membership, ordering, exact score, witness, and evidence delivery are separate output obligations; each requested obligation must be certified. A zero-width score or identical representation does not by itself certify source identity, scope, witness, or delivery.

The decision is `Certified(output, certificate)`, `Unresolved(reason, remaining_obligations)`, or `Refused(reason)`. An inconsistent observation history yields contradiction/refusal, never vacuous certification.

## Exact fallback

Fallback is allowed only if source, generation, consumer scope, task, complete candidate coverage, arithmetic, and resource budget are valid. An authority failure, incomplete source, stale generation, or missing witness cannot be bypassed by a broader scan. Exact scores use checked integer arithmetic and deterministic score-descending / canonical-ID-ascending order in the frozen numerical contract.

## Retained fields

A field binds its query domain, certificate, guaranteed output property, source/generation/task dependencies, coverage, construction/lookup/repair costs, and invalidation conditions. Reuse requires matching identities and scope. A mutation receipt is complete only if its generation transition and changed-ID set are authenticated by the synthetic source contract.
