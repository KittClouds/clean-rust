# R12 Minimal Discrepancy Witnesses v1

**Purpose:** Compact synthetic witnesses for the recurring R12 review and scoring issues. These examples are not evaluation records and do not reproduce any blind-panel text.

## W1 — Integrated relation and evidence alternatives

Text: `The folio that was inside the crate was itself inside the reading room.`

The first relation is expressed inside the integrated noun phrase `The folio that was inside the crate`. The second relation is supported by the antecedent NP plus either `itself inside the reading room` or the slightly wider `was itself inside the reading room`. A target may preserve both as accepted evidence alternatives; a raw-span difference does not change the relation.

## W2 — Terminal punctuation alignment

Text: `The ledger was inside the cabinet.`

For evidence matching only, the final ASCII full stop is optional under Scoring Specification v7. Span validation still uses exact UTF-8 coordinates and exact decoded text.

## W3 — Pronoun antecedent evidence

Text: `Mara, a woman, met Niko, a man. Later, he carried the cup.`

The carry record needs the pronoun clause and an antecedent span sufficient to support the identity assignment. The explicit `a man` appositive can be material; a name-only antecedent omits the observable gender cue used to distinguish the candidates.

## W4 — Role nominal mentions with an unresolved event participant

Text: `The pilot Rowan met a different person, a curator Rowan. The note says the namesake Rowan signed the book, but does not identify whether this was the pilot or curator.`

The later referential NPs `the pilot` and `curator` are mentions linked to the two role clusters. The signer remains unresolved with both candidates. Explicitly unresolved identity is represented in the schema; it is not by itself a reason to quarantine the supported signing record.

## W5 — Minimal supersession evidence

Text: `The current report replaces the earlier status; the lamp is off. In the prior report, Mira said the lamp was on.`

The superseded `on` claim needs its prior proposition and the explicit replacement cue. The new `off` value is not needed to prove that the earlier claim was replaced and should not be added to the superseded claim's minimal evidence set.

## W6 — Entity type versus semantic role

Text: `The seal is inside the oak cupboard.`

`oak cupboard` is an object used as the relation's location argument. The semantic role `location` does not change the entity type to `place`.

## R12 review disposition

R12 observed raw differences in 144/256 documents. English-first adjudication classified 48 documents as reviewer errors, 64 as scoring/alignment cases (48 terminal-period equivalences and 16 accepted evidence-boundary alternatives), and 32 as an object-versus-place policy ambiguity. No generator or renderer defect was confirmed in this R12 sample. All explicitly unresolved signer records remain retained; the reviewer receipt's quarantine count is superseded by the adjudication disposition.
