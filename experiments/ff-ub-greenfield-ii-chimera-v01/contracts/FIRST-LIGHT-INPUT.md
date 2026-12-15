# First-light input contract v01

Input is UTF-8 JSON with:

- `data_classification`: human-readable classification; this first run accepts synthetic text only.
- `query`: public query text.
- `documents`: one or more `{source_id, revision?, text}` records. If `revision` is omitted, it is the SHA-256 of UTF-8 text.
- `entity_types`: labels passed to pinned GLiNER2.
- `relations`: declared directed schema `{name, head, tail, description?, candidate_threshold?}`.
- `start_surface` (optional): must also be detected in the public query, then is matched exactly against source nodes after whitespace/case normalization.
- `answer_types` (optional): subset of `entity_types`. When absent, exact public mentions of an entity type label in the query are recorded as type hints. The raw G-reasoner ranking is always preserved; type-filtered candidates are emitted as a separate deterministic view.
- `relation_admission_threshold`: explicit cutoff used only for including raw scored claims in the developmental graph. It is not a calibrated probability or truth adjudication.

The output preserves all JointIE relation candidates. Claims below the cutoff remain `Proposed`; included claims are marked `Admitted` for this local graph construction only. Query-start matches preserve ambiguity by activating every matching node. Missing or ambiguous surfaces are never silently resolved to one identity.

The exact graph-model node feature text is `name: <surface>\ntype: <entity type>` plus no description in this initial adapter. Relation feature text follows GFM-RAG's `attributes_to_text`: `name: <predicate>` and `name: inverse_<predicate>`. Query embeddings use the pinned G-reasoner instruction; node/relation embeddings use the unprompted passage contract.

The developmental request-type classifier uses a fixed, local label set (`relational_query`, `entity_lookup`, `attribute_query`, `other`). Its output is recorded but is not yet permitted to change model routing or graph construction.

Every graph-score output is compared against a separately assembled direct `GraphReasoner.forward` reference call on identical tensors. The smoke requires exact equality; this validates adapter wiring only, not checkpoint behavior quality.

This contract does not establish extraction correctness, source completeness, calibrated confidence, or qualification.
