# BANK-08 Stage 08D Contract v01 — Operational Transition Worlds

**Status:** Development-only reference adapter over the frozen 08B family matrix. No model is trained, tuned, or enrolled.

## Objective

Project the exact acquired Boolean rule into a small navigation choice. A location feature maps to one of two exits; the hidden rule chooses the destination. Public transition observations expose the chosen exits only at support locations. The evaluator retains the coefficient rule and correct destination labels separately. A reference reader may choose an exit only where public observations identify the query result; otherwise it must abstain.

This is an operational rendering of the 08A algebra, not independent evidence of transfer beyond that algebra. It reuses the 08B development matrix to avoid silently creating a new qualification population.

## Boundary

- The route reader receives only `PublicNavigationTask`; it cannot receive evaluator truth through its function signature.
- Evaluator truth is consumed only by the test-side outcome check.
- Ambiguous transitions return `Unknown`; no majority guess is counted as a successful route.
- Destination IDs are task-local labels. The world does not model physical geometry, path planning, or multi-step navigation.
- No dataset rows are persisted by the smoke executable.

## Acceptance checks

Project all 48 existing factory families, query all 1,152 route tasks, and compare every determined route with the independent evaluator labels. Preserve all ambiguous queries as abstentions. Also test a no-support task that must remain ambiguous and a supported task whose route becomes identifiable.
