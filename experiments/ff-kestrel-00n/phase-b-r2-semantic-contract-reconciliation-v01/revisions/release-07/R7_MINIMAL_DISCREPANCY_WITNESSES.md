# R7 Minimal Discrepancy Witnesses

These are newly written, minimal synthetic witnesses for the adjudicated mechanisms. They are not copied from the blind panel and do not stand in for its full review. They are sufficient to reproduce the annotation or scoring distinction under policy v7/schema v4.

## Confirmed generator defect

**B7 outer mention boundary.** Text: `The current bulletin from Rowan replaces the earlier status.` Required outer object mention: `The current bulletin from Rowan`; the independently referring person mention `Rowan` is nested within it. R7's generated target stopped at `The current bulletin`.

## Validator errors

**B1 nested relationship completeness.** Text: `The token was inside the tin. The tin was inside the case.` A complete annotation includes both text-supported `inside` relationships; extracting only the second omits a distinct relation.

**B2 antecedent evidence.** Text: `Mara carried the parcel. She placed it on the shelf.` When the second claim resolves `She` to Mara and `it` to the parcel, its evidence must include the necessary antecedent span and the predicate clause; the pronoun clause alone is insufficient for the identity links.

**B3 appositive identity.** Text: `Nell met a different person, a curator named Eira.` The appositive identifies the different person as Eira; it does not make that person Nell. Separately, a demonstrative such as `This remained unsigned` may need unresolved-reference treatment when the text supplies no unique referent.

**B5 event location.** Text: `The colleagues exchanged letters at the depot.` The depot is an explicit location participant for the exchange event and must not be omitted from a complete event record.

**B6 event directionality field.** Text: `Nia sent the parcel to Omar.` The event has agent, theme, and recipient roles, but event-level `directionality` is `not_applicable`; the roles already encode those distinctions.

**B7 minimal supersession evidence.** Text: `The current bulletin replaces the earlier status; the relay is active. In the prior bulletin, Mara called the relay inactive.` The earlier claim's support includes its prior-status proposition and the minimal explicit replacement cue; copying the entire current status clause is not required by policy v7.

## Scoring/alignment difference

**Optional terminal punctuation.** The evidence text `The relay is active` versus `The relay is active.` differs only by an optional terminal ASCII full stop. Scoring v6 treats that punctuation variation as equivalent for evidence comparison, while each actual UTF-8 source span and byte offset must still match its own document exactly.

## Classes with no confirmed R7 witness

The R7 panel yielded no confirmed renderer defect, annotation-policy ambiguity, schema limitation, or genuine linguistic ambiguity. The minimal witnesses above describe the confirmed generator defect, validator omissions, and scoring/alignment class only.
