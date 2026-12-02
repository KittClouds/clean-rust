# Blind English-first annotation

Annotate each packet item independently using only its English text and the public schema. Do not inspect generator code, TRAIN/DEV gold files, control indexes, seeds, family labels, crosswalks, or any other label-bearing material before the annotation file is complete and committed.

Return one JSONL row per item:

```json
{"blind_id":"<packet id>","annotation":{"schema_version":"ff-kestrel-00n.semantic-output.v1","document_id":"<same packet id>","document_utf8_bytes":0,"mentions":[],"entity_clusters":[],"unresolved_references":[],"semantic_records":[]}}
```

Requirements:

- Annotate every text span that functions as an entity mention, including nested spans, aliases, pronouns, and unresolved references. Use half-open UTF-8 byte offsets and copy the exact source bytes into `span.text`.
- Cluster only identities supported by the text. Identity is document-local. For genuinely ambiguous references, use a null cluster, add an unresolved-reference record with candidate clusters where justified, and set `abstain: true`.
- Extract semantic relations, events, and state claims only when supported by the text. Preserve participant roles, relation direction, polarity, modality, attribution, and temporal status independently.
- Include evidence spans that support each semantic record. Do not infer hidden-world facts or treat missing evidence as negation.
- Use stable local mention and record IDs within each item. Cluster IDs may be arbitrary; keep membership consistent.
- If a phrase or semantic interpretation is ambiguous, annotate only what is supported and list the blind ID plus a concise ambiguity note in a separate `validation/BLIND_AMBIGUITIES.jsonl` file. Do not silently guess.
- Complete and save the full annotation JSONL before seeing any generated annotations or reconciliation results. This is independent agent validation, not human adjudication.
