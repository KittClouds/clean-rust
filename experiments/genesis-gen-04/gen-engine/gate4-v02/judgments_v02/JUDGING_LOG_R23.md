# Gate 4 V02 — judging log (R2.3 §11 step 3)

Inputs given to every annotator: rubric `experiments\neon-standalone\instrument\s01_annotation_rubric.md`, `questions_v02\ANNOTATOR_QUESTION_VIEW_R23_V01.json` (`29dfe01b…`), `selection_v02\G4V2_AUTHOR_VIEW_R23_V01.json` (`221a17b3…`). Frozen question set `ff62c81f…`.

Sessions: N1 and N2, six batches each (B1 Q01–Q10 … B6 Q51–Q60), twelve separate AI sessions (model claude-haiku-5-5). Output: one file per question under `N1\` or `N2\`.

## Batch completions

| Annotator | Batch | Status | Notes |
|---|---|---|---|
| N1 | B1 (Q01–Q10) | complete | No unresolved. Inline scripts, no scratchpad files. |
| N1 | B2 (Q11–Q20) | complete, batch provenance checked | Q20 DOC-047 unresolved (template placeholder). Helper script `gen_n1.py` was later overwritten by N1 B5 (see deviation 4); B2's output files are intact (provenance batch B2 on all ten). |
| N1 | B3 (Q21–Q30) | complete | No unresolved. Script `N1_B3_write.py`. |
| N1 | B4 (Q31–Q40) | complete | No unresolved. Inline scripts. |
| N1 | B5 (Q41–Q50) | complete | No unresolved. Overwrote `gen_n1.py` (deviation 4). |
| N1 | B6 (Q51–Q60) | complete | No unresolved. Uses non-rubric tag `background` for grade-1 context, justified in notes. |
| N2 | B1 (Q01–Q10) | complete | No unresolved. No scratchpad use. One stray extra record in Q04 removed before validation. |
| N2 | B2 (Q11–Q20) | complete | No unresolved. No helper files. |
| N2 | B4 (Q31–Q40) | complete | No unresolved. No scratchpad use. One provenance timestamp for the whole batch. |
| N2 | B3 (Q21–Q30) | complete | No unresolved. Zero-fill after a topical scan, not per-pair annotation (reported by the annotator); all ten files written in one run. |
| N2 | B5 (Q41–Q50) | complete | No unresolved. Non-rubric tag `background`. All ten files written in one run. |
| N2 | B6 (Q51–Q60) | complete | No unresolved. |

## Mechanical validation and agreement (all 120 files)

- All 120 files valid: correct query_id, annotator, batch, exactly 200 unique doc_ids each, grades in {0,1,2,3,unresolved}.
- Exact agreement 11,899 / 12,000 pairs (grade 0: 11,556; 1: 242; 2: 50; 3: 51). Disagreements: 101, all adjacent grades (0/1: 73, 1/2: 19, 2/3: 8, 1/unresolved: 1). No 0-versus-2-or-3 disagreement anywhere, including N2 B3's batch.
- Identical non-empty notes across N1 and N2: 2 (Q14 DOC-185, Q30 DOC-025), both close paraphrases of the excerpt's own wording. Treated as convergent paraphrase; no other sign of copying.
- Both annotators are the same model family (claude-haiku-5-5). High agreement may partly reflect shared model behaviour rather than independent human-like judgment; this limits what the agreement rate shows.
- Corpus-absent finding: 7 of 8 corpus-absent questions have at least one excerpt graded 2 or higher by at least one annotator; on Q25, Q26, Q51, Q53 and Q54 both annotators did so. Sent to adjudicator review (R2.3 §5).

Adjudication pack: `ADJUDICATION_PACK_R23.json` (`642940b1…`), built by `BUILD_ADJUDICATION_PACK_R23.py`; neutral A/B labels, map in `ADJUDICATION_LABEL_MAP_R23.json` (`c3691c65…`, withheld from the adjudicator). Author answer keys withheld.

## Adjudication v01 and the annotator-view defect

- Adjudicator J (AI, separate session) resolved the 101 disagreements: 100 adjudicated, 1 unresolved (Q22|DOC-057); agreed with A 52, B 48. Corpus-absent review retained all 8 as corpus-absent; all 12 complementary questions have every component established (all alternative-type).
- **Conflict found:** after adjudication, 6 of the 8 corpus-absent questions (Q25, Q26, Q51, Q52, Q53, Q54) still held final grades of 2–3, contradicting the adjudicator's "retain" decisions.
- **Cause (preparation defect):** the annotator view exposed `requested_operation`. For all 8 corpus-absent questions it read `absence_check`, which revealed the category and redefined the task as finding an absence statement. For Q55–Q60 it held answer guidance written under the A3 brief's wording.
- **Fix (operational discretion, R2.3 §10):** authors relabelled `requested_operation` with neutral operation labels (Q24–Q27, Q51–Q54: value_lookup, fact_lookup or count_lookup; Q55–Q60: operation labels, guidance moved to notes). No query_text changed. Question freeze v02: `5afc86c1…`; annotator view v02: `f61e6ef0…`. v01 freeze, view, adjudication outputs and the 14 questions' raw judgments are preserved in `superseded_v01\` folders.
- The 14 affected questions are re-annotated by fresh N1 and N2 sessions (batch R1); then a fresh adjudicator handles their disagreements, corpus-absent review and Q59/Q60 components. Adjudication v01 for the other 46 questions stands.
- A3's relabel run ended on a usage-limit error after it had finished writing; its file was checked field by field against v01 (only `requested_operation` and `notes` changed, guidance moved verbatim).

## Re-annotation R1 (14 questions, annotator view v02)

- N1 R1 and N2 R1: fresh sessions, model claude-opus-5-5 (the session model changed from Haiku to Opus before these runs; original batches were Haiku). All 28 files valid.
- Agreement 2,794 / 2,800; 6 disagreements, all 0/1.
- Both annotators independently: no excerpt supplies the value or fact requested by any of the 8 corpus-absent questions. Both graded premise-refuting excerpts 2 with tag `contradiction`: Q25 DOC-157, Q26 DOC-155, Q51 DOC-009, Q54 DOC-157 and DOC-160. Q24, Q27, Q52, Q53 have no excerpt above grade 1.
- Both wrote plain-text excerpt dumps and writer scripts to the scratchpad (N1_R1_*, N2_R1_*).
- Subset pack `ADJUDICATION_PACK_R23_R1.json` (`b231074e…`); fresh adjudicator J2 resolves the 6 disagreements and Q59/Q60 components. The corpus-absent classification of Q25, Q26, Q51 and Q54 is held for an owner interpretation decision (R2.3 §10, scientific interpretation).

## Adjudication R1 (J2)

- J2 (fresh AI session, claude-opus-5-5): 6 of 6 disagreements adjudicated, all to grade 1 (agreed with A 4, B 2); none unresolved. Q59: 2 components (C1 alternatives DOC-029, DOC-048; C2 DOC-032), complete. Q60: 2 components (DOC-106; DOC-107), complete. Corpus-absent section deliberately not given to J2.
- J2 reported garbled characters in some excerpt text. Checked: the corpus, the author view and the pack contain no mojibake sequences; the corruption was in J2's own read (console codepage). No judgment changed, per J2.

## Owner decisions at final freeze (2026-11-30)

- Completed adjudication accepted. The J2 console encoding incident is preserved above.
- Corpus-absent rule: explicit non-execution → answerable, tagged `explicit_negative_knowledge` for descriptive analysis only (no new primary category); no evidence about execution → corpus-absent; inconclusive → unresolved.
- Applied: Q25, Q26, Q51, Q54 → answerable (explicit non-execution, witnesses agreed by both R1 annotators at grade 2 and stated in adjudicator J's review). Q24, Q27, Q52, Q53 retained corpus-absent (no excerpt above grade 1). None inconclusive.
- All 60 questions preserved; no replacement questions or quota changes.

## Deviations

1. **Shared scratchpad.** All annotator sessions share one temp scratchpad folder. N1 B2 wrote its helper script there as `gen_n1.py`, which holds its grades, so it was readable by N2 sessions. On discovery, every running annotator was told not to open any scratchpad file it did not write, and to name helper scripts by annotator and batch. Whether any N2 session read N1's script cannot be verified directly. The adjudication step compares N1 and N2 notes for verbatim overlap as a check.
2. **Seed file in scratchpad.** The selection seed hold file (`g4v2_seed_HOLD_do_not_commit.txt`) is in the same scratchpad. Selection is complete and the corpus is frozen, so the seed has no bearing on judging; recorded for completeness.
4. **Overwritten helper script.** N1 B5 wrote its helper to the name `gen_n1.py` before the naming rule arrived, overwriting N1 B2's script without opening it. The copy the coordinator made (`N1\_scripts\N1_B5_gen_n1_copied_after_overwrite.py`, `fc9e7ad1…`) is B5's script, not B2's; B2's generator is lost. B2's ten output files were checked: all carry batch B2 provenance and 200 unique doc_ids. N1 B5 wrote only Q41–Q50.
5. **Absence-question grading.** Annotators gave positive grades on some apparent corpus-absent questions where an excerpt states that the item was not measured, not authorized or only planned. Resolved per question in adjudication and the reclassification pass (R2.3 §5).
6. **Non-rubric tag.** Some annotators used `background` for grade-1 same-subsystem context. Treated as a grade-1 relation tag; notes justify each use.
3. **Helper-script annotation.** Annotators write grades through helper scripts with zero-fill for excerpts they judged unrelated. This is a recording method, not a grading rule; each annotator states it scanned all 200 excerpts per question.
