# FF-KESTREL-00N Annotation Policy v3

**Status:** Prospective open-data policy; hash and freeze before the release-03 blind review.  
**Schema:** `ff-kestrel-00n.semantic-output.v2`  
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
- **Attribution:** `narrator`, `reported`, `quoted`, or `unknown`. Resolve a named speaker to its local cluster. Quoted first-person pronouns refer to the quoted speaker only when the text makes that speaker explicit.
- **Temporal state:** `past`, `current`, `future`, `superseded`, or `unknown`. `superseded` marks an explicitly replaced earlier claim; it does not say that claim was false when made. `current` means the text presents a claim as the latest applicable statement, not that the hidden world confirms it.
- **Temporal scope:** retain a short text-grounded interval or ordering cue when needed (for example `earlier bulletin` or `later correction`); otherwise use null.

Reporting and update verbs such as `said`, `reported`, `corrected`, and `replaced` act as discourse wrappers when they introduce an in-scope proposition. Annotate the proposition and attach its source, speaker, and temporal status; do not emit a separate speech-act event unless the speech act itself is an explicitly targeted predicate in this ontology. An explicit correction/replacement cue may establish `superseded` for the earlier content and `current` for the later content. A bare later report without a correction or replacement cue does not by itself prove supersession.

Gold annotations do not contain model confidence. A prediction may attach a calibrated confidence in `[0,1]` to a mention or semantic record; that value is assessed only by the scoring contract and never used to resolve gold.

## 5. Evidence spans and alternatives

Each semantic record must cite at least one minimal sufficient evidence set. A set includes the predicate cue, polarity/modality/attribution/temporal cue when present, and enough participant expressions or antecedent evidence to support the assigned roles. Prefer the smallest sentence span that supports the record. If a pronoun or correction depends on a second sentence, cite both spans in one evidence set. `evidence_alternatives` contains alternate sufficient sets; at least one set must be correct. Do not cite unrelated context or hidden control metadata.

## 6. Observable ambiguity and abstention

Use unresolved identity only when the English is genuinely insufficient among the listed candidates. Use `unknown` polarity/modality/attribution/directionality only for an explicit or unavoidable text-level gap. If multiple readings remain plausible, record the uncertainty and quarantine the example from accepted gold until adjudicated. Do not make ambiguity disappear by adding more generator metadata.

## 7. Alignment and completeness

Gold rows align to the document using `document_id`; mentions align by exact spans and type, clusters compare as partitions invariant to arbitrary IDs, and records compare by predicate plus role-to-entity assignments and independent qualifiers. Record and event IDs are not semantic labels. Alternative evidence sets are scored as acceptable alternatives. The declared ontology is exhaustive for this campaign; unlabeled items are not confirmed negatives beyond the annotated document, and no closed-world claim is made about the hidden graph.

## 8. Adjudication precedence

When a validator and generated target disagree, read the English first. Classify the cause as generator, renderer, validator, policy, schema, scoring/alignment, or genuine ambiguity. Repair shared mechanisms, not isolated rows. If a record cannot be supported from the observable text under this policy, quarantine it rather than preserving a hidden-world label.
