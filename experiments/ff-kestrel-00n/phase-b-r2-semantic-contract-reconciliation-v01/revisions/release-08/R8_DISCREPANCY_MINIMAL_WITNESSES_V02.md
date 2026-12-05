# R8 Minimal Discrepancy Witnesses v02

These are synthetic, minimal examples. They do not reproduce any blind-panel document or disclose its identifiers.

## 1. B3 role-name construction: annotation-policy ambiguity

```text
The pilot named Rowan signed the ledger.
```

Policy v7 gives an integrated title/name example (`the pilot Rowan`) but does not say whether the reduced naming construction above is one nominal mention, one proper-name mention, or a nominal plus a separately annotated name. R8 gold and the blind reviewer used the same outer NP span but assigned different mention kinds. R9 avoids the ambiguity with the policy-explicit integrated form:

```text
The pilot Rowan signed the ledger.
```

This renderer repair does not settle every possible annotation of naming predicates. Such constructions remain outside the accepted R9 surface unless separately adjudicated.

## 2. B3 temporal cue omitted from event evidence: validator error

```text
Later, the note says Rowan signed the ledger.
```

When `temporal_scope` is `later`, an evidence set for the sign event must retain the explicit `Later,` cue. The policy requires text-grounded temporal cues in the supporting evidence; excluding the cue leaves the assigned scope unsupported by that evidence set.

## 3. B7 source-document NP truncated before identifying modifier: validator error

```text
A later bulletin from Mara replaces the earlier status: the lamp is active.
```

The source-document NP includes the identifying `from Mara` modifier. Annotate the complete NP as the source document and separately annotate `Mara` as the nested person mention. The source document, not Mara, is the attribution entity when the document is the grammatical subject of `replaces`.

## 4. B7 superseded-claim evidence includes unrelated current proposition: validator error

```text
The current bulletin replaces the earlier status; the lamp is active. In the prior bulletin, Mara had described the lamp as inactive.
```

For the superseded inactive claim, cite the prior proposition and the smallest replacement-cue span. Do not include the unrelated current-value clause merely because it shares the sentence. The earlier proposition itself remains included.

## Previously resolved R8 mechanisms retained

The final R8 adjudication ledger also retains its earlier classifications and witnesses for: cross-sentence antecedent omission, omission of a separately asserted nested relation, event directionality incorrectly marked directed, and optional terminal punctuation handled by scoring v6. These were adjudicated in the original R8 ledger before this addendum.
