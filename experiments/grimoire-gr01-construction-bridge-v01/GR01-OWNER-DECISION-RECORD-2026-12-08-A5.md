# GR-01 · Owner decisions for A5 (2026-12-08)

Authorization: `OWNER_GO__GRIMOIRE__GR01__A5_TERMINAL_EVALUATION`.

1. `GR01-AMENDMENT-01-VERB-FORM.md` is accepted.
2. The A4 development checkpoint and its reported results are accepted.
3. All six acceptance criteria in `GR01-EXPERIMENTAL-CONTRACT.md` section 5 are confirmed, with their three conditions.
4. H6 applies to the separately counted R1 population.
5. Exposed regression evidence and unseen terminal evidence stay distinct.

Recognition limitation: behaviour when verb-form information is absent is accepted. It is a limit of the recognition information, not grammatical discrimination. Missing form is measured inside R1. No further parser expansion before terminal execution.

A6 follows a valid A5. Dispositions: QUALIFIED, CHARACTERIZED or HOLD. If qualified, freeze GR-01 and proceed into GR-02 provided its dependencies are met.

## Conformance fix made before the freeze

The code did not match the accepted amendment: predicate slots with a required form (`participle` in the passives, `finite` in `s.wide-exists`) rejected an occurrence with no form tag, although the amendment says an unknown form fits any requirement. One condition in `transduce.rs` was changed and a test added.
