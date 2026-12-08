# GR-01 · Recognition envelope contract (A0, V01)

Status: prospective specification. Schema tag `grimoire.gr01.envelope.v1`. Encoding is UTF-8 JSON.

## 1. Fields

```json
{
  "schema": "grimoire.gr01.envelope.v1",
  "source": {"id": "src-0001", "text": "Alice owns Key .", "sha256": "..."},
  "tokens": [{"i": 0, "start": 0, "end": 5}],
  "occurrences": [
    {"id": "o1", "from": 0, "to": 1,
     "anchor": null, "category": "entity",
     "entities": ["alice"], "concepts": [], "predicates": [], "literals": [],
     "provenance": "synthetic:r0"}
  ],
  "completeness": "complete",
  "provenance": {"regime": "R0", "producer": "gr01-envelope-generator", "version": 1}
}
```

- `start` and `end` are byte offsets into `source.text`.
- An occurrence covers tokens `[from, to)`. Overlapping occurrences are alternative segmentations; matching follows contiguous paths. This is the only structural relationship in V1.
- `anchor` is `{lemma, form?, class?}` for lexical anchors. `class: "unsupported-marker"` flags words whose meaning K0 lacks.
- Every content occurrence has a `category`: `entity`, `concept`, `predicate` or `literal`. Lexical anchors have `null`. Candidate lists of other categories must be empty; the loader rejects a mismatch.
- Reference candidates are lists. An empty list for a content occurrence means recognised as that kind but unresolved. (`category` added 2026-12-08 with owner approval.)
- Two occurrences naming one entity stay two occurrences.

The interpretation environment is supplied separately: context id, K0 registry generation, construction generation, the concept-to-domain map, the predicate subject/object role map, and `who_domain`. It is shared by all cases of one world and holds nothing case-specific.

## 2. Forbidden content

An envelope may not contain: a program or fragment of one, a role assignment, a construction id, a derivation, an expected outcome, a stratum label or a case's answer. Expected values live in a separate gold file keyed by `source.id`; the transducer's entry point does not accept it.

A loader check rejects unknown fields. A leak test verifies that permuting the gold file leaves transducer output byte-identical.

## 3. Regimes

- **R0, controlled:** every token has correct anchors and candidates.
- **R1, perturbed:** one declared operation per case: omit an occurrence; empty a candidate list; add a distractor occurrence; add a competing reference; add an alternative segmentation; mark completeness `partial`.

The operation is recorded in the gold file, never in the envelope. R1 results describe the transducer's response to synthetic faults. They say nothing about Pharos.

## 4. Generation

Envelopes come from a generator with its own lexicon table (surface → lemma, form, candidates). The generator may not import the construction registry. A static check enforces this, so recognition cannot encode which construction is expected.
