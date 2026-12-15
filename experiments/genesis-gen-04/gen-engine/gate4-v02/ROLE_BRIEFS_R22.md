# Gate 4 V02 — role briefs (protocol R2.2; supersedes ROLE_BRIEFS_R21.md for counts)

Revised for R2.2 amendments A2 and A3: complementary questions 10 (was 8); revision-sensitive questions 6 with at most two per revision family (was 8). Totals remain 60. Other rules are unchanged from R2.1.

These briefs are issued to fresh, isolated sessions. Each session receives only its brief and its declared inputs. No session receives system outputs, arm names, run logs, or any file under `results\` or `experiments\genesis-gen-04\`.

Common isolation rules for every role:
- Work only from the corpus file `selection_v02\G4V2_CORPUS_V01.json` (after the selector receipt is accepted), and from the role's own outputs.
- Do not open `gate4\` (the original Gate 4 material), any `results\` folder, or any GEN flight artifact.
- Do not contact the network or any Library tool.
- Record provenance on every output: role, session identifier, model identity, UTC date.
- Write only into the role's designated output file.

---

## A. Question authors (two independent authors, A1 and A2)

**Inputs:** the corpus file only.

**Task:** write 60 questions in total, split by category (protocol R2.2 §3): 12 answerable (including low-overlap), 8 directional, 8 identifier cross-notation, 10 complementary, 8 ambiguous, 6 revision-sensitive, 8 corpus-absent. Each author writes 30; the split is recorded. Revision-sensitive questions: at most two per revision family in the corpus manifest, so with three families the six questions are two per family.

**Rules:**
- Each question must be a question a researcher might naturally ask. Do not quote any excerpt verbatim in a question.
- Identifiers may appear as written in the corpus or in another natural notation, and the notation used must be recorded.
- Corpus-absent questions must be plausible for this material but not answered by any excerpt. The author states the reason the answer is absent.
- Complementary and multipart questions list their required components, each as one set of alternative excerpts. Each component must be necessary for a complete answer.
- Ambiguous questions state the intended reading and mark the competing readings.
- Revision-sensitive questions name the version or date the answer depends on. Only use revision families present in the corpus manifest. Do not claim a revision relationship the documents do not state; a question may ask about a version difference only where the text of the excerpts shows it.
- Directional questions depend on a role or direction (which entity gates, produces, supersedes, or depends on which).
- Record an observability note for each question: `lexically_observable`, `low_overlap`, `zero_overlap` or `corpus_absent`.

**Output:** `questions_v01\QUESTIONS_A1.json` or `questions_v01\QUESTIONS_A2.json`, each with `query_id` (Q01–Q30 for A1, Q31–Q60 for A2), `primary_stratum`, `query_text`, `requested_operation`, `observability`, `intended_reading` (ambiguous), `required_components` (complementary and multipart), `version_identity` (revision-sensitive), `multipart` (true or false), and `provenance`.

**Prohibited:** looking at any retrieval output, any judgment, any run log, or any arm name.

---

## B. Annotators (two separate sessions, N1 and N2)

**Inputs:** the corpus file and the frozen question file (after the questions are frozen). No other input.

**Task:** grade every question × excerpt pair (60 × 200 = 12,000 pairs) on the S01 rubric (`experiments\neon-standalone\instrument\s01_annotation_rubric.md`): grade 0–3, with a relation tag (`unrelated`, `support`, `equivalence`, `alias`, `scope_difference`, `modality_difference`, `contradiction`, `role_reversal`, or another tag justified in the notes).

**Rules:**
- Grade the excerpt's actual text for the question's requested operation. Do not award points for bare lexical overlap or for a wrong entity, polarity, direction or version.
- Revision-sensitive questions: an excerpt from a wrong version is `scope_difference`, or `contradiction` where it conflicts.
- Ambiguous questions: grade against the stated intended reading.
- Corpus-absent questions: grade 0 for every excerpt unless the excerpt answers the question. A positive grade must be justified in the notes.
- Each annotator grades independently in its own session. Annotators never see the other annotator's output.
- Use `unresolved` (not a guessed grade) when the rubric cannot grade a pair. Record the reason.

**Output:** `judgments_v01\RAW_N1.json` or `judgments_v01\RAW_N2.json`, one record per pair with `query_id`, `doc_id`, `grade` (0–3 or `unresolved`), `relation_tag`, `notes` (short) and `provenance`.

**Prohibited:** seeing the other annotator's file, any system output, any arm name, or any retrieval result.

---

## C. Adjudicator (separate session, J)

**Inputs:** the two raw annotation files, the disagreement list (generated mechanically from the two files), the question file and the rubric. Not the corpus text beyond the excerpts named in the disagreement list.

**Task:** resolve each disagreement pair by reasoning from the rubric and the excerpt text. Record one of: agreed grade, adjudicated grade (with reason), or `unresolved` (kept in the unresolved list with reason).

**Rules:**
- Do not average grades. Do not default to either annotator.
- An `unresolved` outcome is a valid result and is kept separate from corpus-absent questions.
- Adjudication is recorded as adjudicated; no result is described as human-adjudicated unless a human performed the adjudication.

**Output:** `judgments_v01\ADJUDICATED.json` and `judgments_v01\UNRESOLVED.json`, with provenance on each record.

**Prohibited:** access to any system output, arm name, or retrieval result.

---

## Freeze after judging

Freezing is a separate, mechanical step, run by someone who is not an author, annotator or adjudicator. It checks: question quotas, exhaustive unique pairs, that every corpus-absent question has no positive grade, that unresolved judgments are listed and excluded from primary metrics, and that every role's provenance is present. It then writes the freeze receipt with the corpus, question, qrels and role-record hashes, and returns the freeze receipt and protocol hash to the owner before any scored run.
