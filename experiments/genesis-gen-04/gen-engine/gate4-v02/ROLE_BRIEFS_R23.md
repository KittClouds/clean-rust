# Gate 4 V02 — role briefs (protocol R2.3)

Supersedes the allocation and input rules of `ROLE_BRIEFS_R22.md` and `ROLE_BRIEFS_R21.md` (both kept unchanged). Isolation and output rules carry forward.

**Author input (R2.3 §4):** `selection_v02\G4V2_AUTHOR_VIEW_R23_V01.json` (SHA-256 `221a17b36df5109c544ac461dc0a403054a14e8f4d13ba984be533937587a814`). This is the corpus with `origin_path` and `revision_family` removed. It holds `doc_id`, `title`, `text` and `text_sha256` for all 200 excerpts. **Authors and annotators must not receive `origin_path`.** Note: authors A1 and A2 wrote their questions under the earlier R2.2 brief against the full corpus file (which includes `origin_path`); this is recorded as a deviation in the freeze receipt (§D below).

Common isolation rules:
- Read only the author view (for authors) or the frozen question file and the excerpt view (for annotators). Do not open `gate4\`, any `results\` folder, `experiments\genesis-gen-04\`, any flight artifact, or any origin document under `experiments\`.
- Do not read other authors' question files until your own output is written.
- Do not contact the network or any Library tool.
- Record provenance on every output: role, session identifier (use `unknown` if none is available), model identity, UTC date.
- Write only into your designated output file.

---

## A. Question authors (R2.3 §3)

**Allocation (60 total across all authors):** answerable including low-overlap 14; directional 10; identifier cross-notation 8; complementary and multipart 12; ambiguous 8; corpus-absent 8. **No revision-sensitive category.**

- A1 and A2 (already written, 27 each): 6/4/4/5/4/4 and their counterparts; these are recorded as written.
- **A3 (this brief): exactly 6 questions, IDs Q55–Q60:** answerable +2 (at least one low-overlap), directional +2, complementary +2.

**Rules:**
- A question must be one a researcher might naturally ask. Do not quote an excerpt verbatim in a question.
- Answerable questions must be answerable from the author view alone.
- Complementary questions list `required_components`. Each component is one set of alternative witnesses (any single member establishes it), or a joint set (members must be combined), recorded as such. Redundant passages are not extra components.
- Directional questions depend on a role or direction (which entity gates, produces, supersedes or depends on which).
- Corpus-absent questions are plausible for this material but not answered by any excerpt; state the `absence_reason`. Do not write them for the A3 slot unless the allocation requires them (it does not).
- Do not fabricate relationships, identifier collisions or dependencies to meet a quota.
- Observability note per question: `lexically_observable`, `low_overlap` or `corpus_absent`.

**Output:** `questions_v02\QUESTIONS_A3.json`, a JSON object with `questions` (array). Each record: `query_id`, `primary_stratum`, `query_text`, `requested_operation`, `observability`, `intended_reading` (ambiguous only), `required_components` (complementary only), `multipart`, `notation_used` (identifier only), `supporting_doc_ids` (answer key, excluding nothing), `absence_reason` (corpus-absent only), `notes`, `provenance`.

**Prohibited:** retrieval output, judgments, run logs, arm names, origin documents.

---

## B. Annotators (R2.3 §11 step 3)

**Inputs:** the author view and the frozen question file. Nothing else.

**Task:** grade every question × excerpt pair (60 × 200 = 12,000) on the S01 rubric (`experiments\neon-standalone\instrument\s01_annotation_rubric.md`): grade 0–3 with a relation tag (`unrelated`, `support`, `equivalence`, `alias`, `scope_difference`, `modality_difference`, `contradiction`, `role_reversal`, or another tag justified in notes).

**Rules:**
- Grade the excerpt's text for the question's requested operation. No credit for bare lexical overlap, wrong entity, wrong polarity or wrong direction.
- Ambiguous questions: grade against the stated `intended_reading`.
- Corpus-absent questions: grade 0 for every excerpt unless the excerpt answers the question; a positive grade must be justified in notes and triggers reclassification (R2.3 §5).
- Complementary questions: record each excerpt's component match (which component, alternative or joint).
- `unresolved` (not a guessed grade) when the rubric cannot grade a pair; record the reason.
- Annotators grade independently in separate sessions and never see each other's output.
- Work in batches of question IDs (for example 10 questions × 200 excerpts) to keep each session's output manageable. Record the batch in provenance.

**Output:** `judgments_v02\RAW_N1.json` and `judgments_v02\RAW_N2.json`, one record per pair: `query_id`, `doc_id`, `grade` (0–3 or `unresolved`), `relation_tag`, `component_id` (complementary only), `notes`, `provenance`.

---

## C. Adjudicator (R2.3 §11 step 4)

**Inputs:** the two raw annotation files, the mechanically generated disagreement list, the frozen question file and the rubric. Excerpt text only for pairs named in the disagreement list.

**Task:** resolve each disagreement by reasoning from the rubric and the excerpt text. Record one of: `agreed`, `adjudicated` (with reason), or `unresolved` (kept in the unresolved list with reason). Also record the final component definition for each complementary question (alternative or joint witnesses).

**Rules:**
- Do not average grades. Do not default to either annotator.
- `unresolved` is a valid result and is kept separate from corpus-absent classification.
- Adjudication is recorded as adjudicated. Do not describe any result as human-adjudicated unless a human performed it.

**Output:** `judgments_v02\ADJUDICATED.json`, `judgments_v02\UNRESOLVED.json` and `judgments_v02\COMPONENT_DEFINITIONS.json`, with provenance on each record.

---

## D. Freeze (mechanical, run by someone who is not an author, annotator or adjudicator)

Checks: category counts against §3 of R2.3 (actual distribution recorded where it differs); unique question IDs and text; no excerpt quotation in questions; every corpus-absent question has an `absence_reason` and no unresolved positive grade; exhaustive unique pairs; unresolved list separate and excluded from primary metrics; complementary components recorded; provenance on every role.

Deviations to record in the freeze receipt:
1. A1 and A2 authored against the full corpus file containing `origin_path` (R2.2 brief). Questions must not rely on origin path information; the freeze check verifies this by reviewing each question's `supporting_doc_ids` against the author view only.
2. The `notes` and `session` fields were added by the authors beyond the original schema.
3. The revision-sensitive category was removed after question authoring began for A1 and A2; both wrote none (A2 confirmed: `version_identity` absent in all 27 records).
4. `C3` metadata block dropped (R2.3 §2).

Then write the freeze receipt with corpus, author view, question set, judgments, unresolved list, component definitions and protocol hashes, and return it to the owner before any scored run.
