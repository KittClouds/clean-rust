# FF-KESTREL-00N Annotation Policy v10

**Status:** Prospective successor clarification after R12 adjudication; not retroactive to R12. Freeze before any later regeneration or blind review.  
**Schema:** `ff-kestrel-00n.semantic-output.v6`  
**Scope:** English-observable, document-local extraction only. Hidden generator state is never evidence.

## 1. Annotation unit and epistemic boundary

Annotate each document independently. Record what the English text states, attributes, denies, entertains as possible or hypothetical, or explicitly leaves unresolved. Do not convert a generated world label into an observed fact. A claim may be accurately extracted while false in the hidden world. Omission means “not stated in this document,” not “false.”

`annotation_completeness = complete_within_ontology` means every text-supported item in the declared inventory below is represented. It does not mean all references or propositions are certain. Use an unresolved mention, unresolved participant, or `unknown` field when the text itself does not decide the value. Use `partial_due_unsupported_content` only when a text-supported semantic item falls outside the declared inventory; state the limitation in `coverage_notes`.

## 2. Mentions, boundaries, and identity

1. Annotate referential mentions of people, organizations, places, objects, animals, and explicitly named events. Do not annotate nonreferential determiners, adjectives, generic plurals with no particular referent, or bare predicate words.
2. A mention span is the shortest complete referential noun phrase that preserves its identifying modifiers. Include an article when it is part of the noun phrase. For a relationally modified NP, the outer mention covers the full NP; annotate a nested NP separately only when it independently refers to an entity. Do not add duplicate head-only spans merely because they are substrings of the same NP.
3. Proper-name mentions include titles only when the title is syntactically part of the referring NP (for example, `the pilot Rowan`). Alias mentions require an explicit naming cue such as `also known as`, `called`, or `uses the name`; a similar string alone does not establish alias identity.
4. Annotate pronouns as mentions. Link a pronoun only when syntax and local discourse identify one antecedent. If two or more antecedents remain textually viable, leave `entity_cluster_id` null and list the viable candidates; do not select by world truth, name-frequency shortcut, or gender stereotype.
   Identity resolution and entity typing are independent: an unresolved person's type can still be `person`; use `unknown` type only when the text does not support a type.
5. Repeated names are not identity evidence by themselves. Homonyms with distinct roles remain separate clusters unless the text explicitly equates them. Use an unresolved mention with candidate clusters when a later same-name reference is deliberately left undecided.
6. Every resolved referent receives a document-local cluster, including singleton clusters. Clusters do not imply identity across documents or global canonical resolution. Mention IDs, cluster IDs, event IDs, record IDs, and byte spans are separate identifier spaces.
7. Use half-open UTF-8 byte offsets `[start_byte, end_byte)`. The decoded bytes at the interval must equal `span.text` exactly. For nested mentions, each mention gets its own exact interval; overlap is allowed only when the spans are genuinely nested referential NPs.

8. **Integrated modifiers and supplements.** A restrictive relative clause that forms part of a referential noun phrase is included in that outer mention, including its predicate cue (for example, `the token that was inside the case`). A comma-delimited supplementary phrase or clause is not included in the core entity mention span; annotate its text-supported relation separately with its own evidence. Do not use comma placement alone to turn a sentence-level supplement into an entity-boundary span. If the construction does not make attachment clear, quarantine it or render a clearer construction before freeze.

9. **Entity type is distinct from semantic role.** Assign type from the referent's kind, not from a participant role such as `location`. A cupboard, cabinet, box, drawer, vehicle, or document remains an `object` even when it is the location argument of `inside` or `place_in`; a room, harbor, building used as a site, or geographic region is a `place`. If the English does not support a kind distinction, use `unknown` type or quarantine only when the uncertainty prevents a faithful record. Do not retag an artifact as a place merely because a relation locates something inside it.

## 3. Predicate inventory and participant roles

Only these predicates are in scope for v2:

| Predicate | Kind | Roles and interpretation |
|---|---|---|
| `inside` | relationship | `theme`, `location`; directed from contained item to containing place/container; the lexical form `contained by` and active `contains` preserve these canonical roles |
| `beside` | relationship | `participant_a`, `participant_b`; symmetric proximity |
| `carry` | relationship | `agent`, `theme`; directed carrying relation |
| `meet` | event | one or more `participant` roles; participants are not ordered |
| `protect` | relationship | `agent`, `patient`; directed protection, expressed here by `shield` or `defend` |
| `colleague_of` | relationship | two `participant` roles; symmetric association, including `work as colleagues` |
| `communicate` | relationship | `participant_a`, `participant_b`; reciprocal when the text explicitly says `each other`, `one another`, or that correspondence travels in both directions |
| `handover` | event | `agent`, `theme`, `recipient`, optional `location`; active `pass` and recipient-subject `receive from` preserve giver/recipient roles |
| `send` | event | `agent`, `theme`, `recipient`; lexical `dispatch` maps to this canonical event |
| `sign` | event | `agent`, `theme`; an unresolved `agent` is permitted |
| `operational` | state claim | `entity`; the claim value is carried by polarity and evidence, not hidden world state |
| `place_in` | relationship | `agent`, `theme`, `location`; directed placement claim |

Role labels are semantic roles, not sentence positions. A passive sentence assigns the same role values as its active equivalent. `directed` means reversing role assignments changes the proposition. `symmetric` means the pair has no privileged endpoint. `reciprocal` means text entails communication in both directions; it is not synonymous with symmetric. Events use `not_applicable` directionality. Use `unknown` only when the text supports a relation but leaves its orientation undecidable.

When a participant is not identified, retain the predicate, event, role, and evidence. Set that participant's cluster ID to null, mark its resolution unresolved, and list text-supported candidate clusters if any. Do not drop an otherwise observable event because one role is unresolved.

## 4. Polarity, modality, attribution, and time

Annotate these dimensions independently:

- **Polarity:** `affirmed`, `negated`, or `unknown` for the proposition as expressed. Explicit negation changes polarity; mere absence does not.
- **Modality:** `asserted`, `possible`, `hypothetical`, or `uncertain`. A conditional counterfactual is hypothetical even if its clause contains no negation. A source that explicitly cannot determine whether an event occurred yields unknown polarity and uncertain modality.
- **Attribution:** `narrator`, `reported`, `quoted`, or `unknown`. The schema's `attribution_entity_cluster_id` identifies the explicit entity to which the statement is attributed. This may be a person/organization speaker (`Mara said`) or a source document that is the grammatical reporting subject (`the note says`, `the report confirms`). It does not imply that a document literally speaks. For narrator attribution, or when no source/speaker entity is textually identified, use a null cluster with `not_applicable`; use `unresolved` only when the text identifies an entity but leaves its identity uncertain. Quoted first-person pronouns refer to the quoted speaker only when that speaker is explicit.
- **Temporal state:** `past`, `current`, `future`, `superseded`, or `unknown`. `superseded` marks an explicitly replaced earlier claim; it does not say that claim was false when made. `current` means the text presents a claim as the latest applicable statement, not that the hidden world confirms it.
- **Temporal scope:** retain a short text-grounded interval or ordering cue when needed (for example `earlier bulletin` or `later correction`); otherwise use null.

Reporting and update verbs such as `said`, `reported`, `corrected`, and `replaced` act as discourse wrappers when they introduce an in-scope proposition. Annotate the proposition and its attribution kind, explicitly identified attribution entity when present, and temporal status; the evidence set must cite the reporting/source cue. Do not emit a separate speech-act event unless the speech act itself is an explicitly targeted predicate in this ontology. An explicit correction/replacement cue may establish `superseded` for the earlier content and `current` for the later content. A bare later report without a correction or replacement cue does not by itself prove supersession.

Gold annotations do not contain model confidence. A prediction may attach a calibrated confidence in `[0,1]` to a mention or semantic record; that value is assessed only by the scoring contract and never used to resolve gold.

## 5. Evidence spans and alternatives

Each semantic record must cite at least one minimal sufficient evidence set. A set includes the predicate cue, polarity/modality/attribution/temporal cue when present, and enough participant expressions or antecedent evidence to support the assigned roles. Prefer the smallest sentence span that supports the record. If a pronoun or correction depends on a second sentence, cite both spans in one evidence set. `evidence_alternatives` contains alternate sufficient sets; at least one set must be correct. Do not cite unrelated context or hidden control metadata.

## 6. Observable ambiguity and abstention

Use unresolved identity only when the English is genuinely insufficient among the listed candidates. Use `unknown` polarity/modality/attribution/directionality only for an explicit or unavoidable text-level gap. If the text explicitly states that a participant cannot be identified, represent that participant as unresolved with candidates and retain the otherwise supported record; do not quarantine solely because an allowed field is unresolved. Quarantine only when multiple incompatible interpretations remain that the schema cannot faithfully encode. Do not make ambiguity disappear by adding more generator metadata.

## 7. Alignment and completeness

Gold rows align to the document using `document_id`; mentions align by exact spans and type, clusters compare as partitions invariant to arbitrary IDs, and records compare by predicate plus role-to-entity assignments and independent qualifiers. Record and event IDs are not semantic labels. Alternative evidence sets are scored as acceptable alternatives. The declared ontology is exhaustive for this campaign; unlabeled items are not confirmed negatives beyond the annotated document, and no closed-world claim is made about the hidden graph.

## 8. Adjudication precedence

When a validator and generated target disagree, read the English first. Classify the cause as generator, renderer, validator, policy, schema, scoring/alignment, or genuine ambiguity. Repair shared mechanisms, not isolated rows. If a record cannot be supported from the observable text under this policy, quarantine it rather than preserving a hidden-world label.


## 9. Release-v4 clarifications from release-03 adjudication

These rules resolve recurring span and temporal disagreements while preserving the English-first boundary.

1. **Appositive boundaries.** In an appositive sequence such as `Nell Quill Dawes, a woman known by the name N. Dawes`, annotate the name mention, the appositive noun phrase (`a woman known by the name N. Dawes`), and the explicit alias mention separately, linking them to one entity when the text entails identity. Do not merge an appositive into the preceding name span. In an integrated NP such as `the woman Nell Quill Dawes`, annotate that full NP as one mention; do not add a separate head-only `the woman` mention. Apply the same rule to role appositives such as `a different person, a curator named Eira Nessa Egan`: annotate each independently referring appositive NP and link them when coreference is explicit.
2. **Pronouns.** Annotate referential pronouns, including relative `who`, reflexive `itself`, quoted `I`, and demonstrative `this` when it refers to a person/entity. Exclude expletive pronouns and pronouns whose antecedent is a proposition, event description, or prior claim outside the entity ontology. If an entity antecedent remains unresolved, preserve the mention with null cluster and the text-supported candidate clusters.
3. **Source documents and named events.** Annotate referential document/source NPs such as `the note`, `the delivery report`, and `the earlier bulletin` as object mentions, with articles included when present. Annotate a nominalized event such as `a correction` as an event mention if it denotes a particular event; this does not add an unsupported semantic predicate to the relationship inventory. A phrase such as `that status` that refers only to a proposition/claim is not an entity mention under this schema; represent its content through the supported semantic record and temporal fields.
4. **Temporal state from verbal tense and aspect.** For an asserted or uncertain proposition, use only the time supported by the text: simple past/perfect forms are `past`; an unqualified present-tense state is `current`; and an explicit prospective construction (for example, `will ... later`, `may ... later`, or `is scheduled to ...`) is `future`. Present-tense event clauses under possibility or uncertainty do not become future solely because the generator intended a future scenario. If the event time is not resolved by tense, aspect, or a time expression, use `unknown`. This labels the time of the stated claim/event, not whether the state persists or is true now. Uncertainty about occurrence changes polarity/modality but does not erase expressed temporal information. Explicit replacement can additionally mark the prior claim `superseded` and the latest claim `current`.
5. **Temporal scope normalization.** When only an ordering relation is needed, use the canonical cue `earlier` or `later`; do not append a document noun such as `bulletin`. If a specific interval is material, use a concise text-grounded scope phrase. The scorer treats equivalent explicit ordering cues as equivalent and does not require literal phrase identity.
6. **Symmetric relations.** The two participants of a symmetric relation are unordered. Swapping participant slots does not change the gold proposition. Reciprocal relations retain their distinct reciprocal semantics.
7. **Unresolved alternatives.** A text that explicitly declines to identify which of two named people performed an action must keep the event participant unresolved and list both candidate clusters. Do not choose a candidate from mention proximity, grammatical prominence, or hidden generator state.

8. **Attribution entity.** The v4 `attribution_entity_cluster_id` may identify a human speaker, an organization, or a source document when that entity is explicitly the reporting source in the text. Preserve the source/speaker mention as an ordinary entity mention. Do not force a report into a human-speaker category; the single generic attribution-entity field records the explicit source entity without making that ontological claim. If both an inanimate document and a human speaker are named, link the entity most directly attributed by the clause and cite the other only when it is needed to support the proposition.

9. **Evidence minimality.** Evidence spans must begin and end on the smallest text interval that supports the record; do not include adjacent sentence-separator whitespace. Include an earlier sentence only when it is needed to identify a pronoun, participant, or temporal/update relation. An explicit signer ambiguity whose candidates are introduced in a previous sentence must cite both the candidate-introducing sentence and the sentence that leaves the signer unresolved. A resolved signer with an explicit role name in the signing clause does not need unrelated prior context.

For all cases, exact evidence spans must support the record under these clarifications. If the text still supports multiple incompatible entity-level readings, quarantine the record rather than forcing a single gold.

## 8. Release-06 adjudication clarifications

These rules make explicit decisions that were under-specified or inconsistently represented in the release-05 teaching targets.

1. **Explicit aliases and repeated mentions.** When a naming cue such as `also known as`, `also called`, `known by the name`, or `uses the name` explicitly identifies an alias, the alias mention belongs to the same document-local entity cluster as the named referent. Every distinct textual occurrence receives its own span and mention ID. Never duplicate one occurrence's span to stand in for a later repeated mention.
2. **Reporting source precedence.** Attribute a proposition to the entity that grammatically supplies the reporting or correction predicate. A reporting document that is the clause subject (`the bulletin says/confirms/replaces`, including a document subject followed by a `from PERSON` phrase) is the attribution entity. A named person in a possessive, `from`, or author phrase is not substituted for that document unless the text explicitly makes the person the reporting/correcting subject (`PERSON said/reported/wrote/corrected/issued`). When a person is the reporting subject and a document is only its object or context, use the person. Apply this rule independently to each proposition in a document.
3. **Explicit ordering scope.** Preserve a text-grounded `temporal_scope` when an explicit cue orders the claim relative to another claim. `Later,`, `earlier/prior bulletin`, and a current statement explicitly replacing an earlier/prior status map to `later` or `earlier`, even when `temporal_state` is separately `past`, `current`, or `superseded`. Ordering scope does not change polarity or temporal state.
4. **Evidence for supersession.** A claim labeled `superseded` needs an evidence alternative containing both the earlier proposition and the explicit correction/replacement cue that establishes its superseded status. The later/current claim may use its own minimal clause when that clause directly states the claim and the update cue is not needed to establish another qualifier.
5. **Coordinated and nested relations.** Give each relation its own minimal evidence alternative. In a coordinated sentence with two clauses, cite the clause supporting that relation. If a later clause uses an anaphor such as `itself`, include the smallest antecedent span plus the predicate span; do not use the entire sentence for every relation simply because the facts are coordinated.

The output schema remains v4; these are annotation and evidence rules, not new output fields.

## 10. Release-07 temporal-scope clarification

Record an explicit lexical ordering or timing cue in `temporal_scope` even when the independently assigned `temporal_state` already captures broad tense. Thus an event described as occurring `later` has `temporal_scope="later"` while its state may also be `future`; a past event explicitly introduced by `Later,` has `temporal_scope="later"` while its state may be `past`. The scope records the text's explicit relative timing cue and does not imply hidden-world truth. Use null only when no explicit text-grounded ordering or timing cue is present.

Evidence spans remain exact half-open UTF-8 byte intervals. A terminal full stop may be included or omitted when selecting an otherwise identical declarative evidence span; both renderings must retain their exact coordinates and decoded text. This punctuation choice does not alter the evidence meaning.


## 11. Release-09 construction clarification

1. **Integrated role-plus-name NPs.** A role noun followed directly by a person name in apposition (for example, `the pilot Rowan`) is one `proper_name` mention spanning the complete referring NP. Do not add a second overlapping proper-name mention for the same name occurrence.
2. **Reduced naming constructions.** A phrase such as `the pilot named Rowan` has a reduced naming modifier whose mention-kind and name-complement treatment are not resolved by this policy. Quarantine the record/document rather than force `proper_name` or `nominal`. Accepted release-09 renderers must use the integrated role-plus-name form or another construction already explicitly covered above.
3. **Source-document modifiers.** Include a source-identifying prepositional modifier in the complete document NP (for example, `a later bulletin from Mara`) and separately annotate the person NP as a nested person mention. The document remains the attribution entity when it is the grammatical subject of the reporting or replacement predicate.
4. **Evidence for explicit temporal scope.** If `temporal_scope` is assigned from a lexical ordering cue such as sentence-initial `Later,`, the evidence alternative must include that cue. Evidence may omit unrelated adjacent propositions, but not a cue needed for the assigned qualifier.

