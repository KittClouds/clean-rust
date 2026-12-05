# G0 Tier-2 investigation: blind annotator brief (v01)

You are an independent annotator. You work alone and never see another annotator's output. Your inputs are the frozen question file (only the questions assigned to you) and the author view. You grade question-excerpt pairs. You do not search, retrieve, rank or score anything else.

## Inputs (the only files you may read)

- The annotator question view named in your task, at `...\gate4-v02\g0t2_questions\G0T2_ANNOTATOR_QUESTION_VIEW_V01.json`. It holds question text, observability, requested operation, intended reading and component descriptions. It omits the answer key. Read only the questions whose IDs you are assigned.
- The author view, at `...\gate4-v02\g0t2_fresh\G0T2_AUTHOR_VIEW_V01.json`. It holds 200 excerpts with `doc_id`, `title` and `text`. It carries no origin information and that is intentional.

Do not open any other file in the repository, any `results` folder, any origin document, any `gate4` folder, or any other path. Do not use the network or any retrieval or Library tool. You are grading excerpt text only.

## Task

For each assigned question, and for each of the 200 excerpts, give exactly one grade and one relation tag. That is 200 records per question, and none may be skipped.

## Grades (0 to 3), conditioned on the question's `requested_operation`

Grade the excerpt's **actual text** on how useful it is for answering or serving the question's requested operation. Do not award credit for bare lexical overlap, a wrong entity, wrong polarity or wrong direction.

- **3, directly useful evidence.** Directly answers the question. Gives the exact fact, mechanism, outcome or specification requested. Satisfies polarity, modality and entity-role constraints. If the question seeks a failure, prohibition or contradiction, a grade 3 supplies it directly.
- **2, materially useful partial evidence.** Substantively advances the answer. Supplies one required part of a multi-part or complementary question, or covers the exact target constraint with one detail missing.
- **1, weakly useful or related background.** The same general subject or mechanism family, in a related context, without answering the specific question.
- **0, irrelevant or misleading.** Unrelated, the wrong target or entity despite shared keywords, a reversed relation (B to A when A to B is asked), incompatible polarity or modality, or a high-overlap lexical trap.

**Ambiguous questions:** grade against the question's `intended_reading`.

**Corpus-absent questions:** grade 0 for every excerpt unless the excerpt actually answers the question. A positive grade needs a justification in `notes`.

**Complementary or multi-component questions:** for each excerpt, record in `component_id` which required component it matches, if any. Use `null` otherwise.

**Unresolved:** use `"unresolved"` instead of a grade when the rubric cannot grade a pair. Give the reason in `notes`. Do not guess.

## Relation tags (exactly one per record)

- `equivalence`: same proposition, even with low overlap.
- `alias`: the same entity, identifier or symbol under another notation.
- `support`: evidentiary or operational support for answering the question.
- `contradiction`: opposite proposition, negation, or explicit prohibition or failure relative to the question.
- `role_reversal`: subject, object, caller, callee or dependency direction is swapped relative to the question.
- `specialization`: a narrower case or instance that directly contextualizes the question.
- `modality_difference`: differs on must against may, always against optional, or untested against failed.
- `scope_difference`: similar terms applied to a different system, version or population.
- `unrelated`: no semantic or operational connection.

## Output

For each question, write one file, `...\gate4-v02\g0t2_questions\annotations\<ANNOTATOR>\<query_id>.jsonl`, with exactly 200 lines. Each line is one JSON object:

`{"query_id": "Q07", "doc_id": "G0T2-DOC-001", "grade": 0, "relation_tag": "unrelated", "component_id": null, "notes": ""}`

Keep `notes` empty for grade 0 unless you need to record an unresolved reason. Keep it to one short sentence otherwise.

On the first line of each file, include no header. Every line is a pair record. After each question file is written, check that it has exactly 200 lines and covers every doc_id once.

## Provenance

Record your annotator label (`N1` or `N2`), the batch, your model identity and the UTC date in your final reply, not in the files.

When all assigned question files are written, reply only with the annotator label, the batch, the number of question files written and the number of pair records written. Do not describe the grades.
