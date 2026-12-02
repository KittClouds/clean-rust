# NEON-S01 Exhaustive Instrument — Operation-Conditioned Annotation Rubric

**Status:** Frozen prior to annotation and S01 retrieval execution.  
**Scope:** Strictly `DEVELOPMENT` instrument (`150` document units x `40` queries = `6,000` pairs). Annotators NEVER view retrieval arm names, rankings, or scores.

---

## 1. Retrieval Utility Grades (`0`–`3`, Conditioned on `requested_operation`)

Grade every document unit strictly on how useful its **actual text** is for answering or serving the query's `requested_operation` (do NOT award points for bare lexical overlap or wrong entity/polarity/direction):

- **`3` — Directly Useful Evidence:** Directly answers the query, gives the exact requested mechanism/outcome/specification/fact, satisfies polarity/modality/entity-role constraints, OR directly supplies the requested counterevidence/contradiction when the query asks for failures/contradictions/prohibitions.
- **`2` — Materially Useful Partial Evidence:** Substantively advances the answer — e.g., supplies one required half of a multi-part / complementary-evidence query, covers the exact target constraint with one partial detail missing, or addresses the requested exact subsystem operation with clear relevance.
- **`1` — Weakly Useful / Related Background Context:** Discusses the same general subsystem, mechanism family, or entity in a related context without directly answering the specific question or resolving the requested operation.
- **`0` — Irrelevant / Misleading Distractor:** Unrelated document, wrong target/experiment/entity despite shared keywords, reversed relational role (`B -> A` when `A -> B` is asked), incompatible polarity/modality (`permits` when asking what `prohibits`, `passes` when asking what `failed` unless the query explicitly seeks contrasting behavior), or high-overlap lexical trap.

---

## 2. Semantic Relationship Tag (`primary_relation_tag`, Recorded Separately from Grade)

Every pair receives one primary semantic relationship tag:
1. `equivalence` — Same proposition or truth-conditional meaning (even with low lexical overlap).
2. `alias` — Refers to the same entity, identifier, symbol, or cross-notation term (e.g., `VRAM` <-> `GPU memory`, `checkpoint-seal-v3` <-> `checkpoint_seal_v3`).
3. `support` — Evidentiary or operational support for answering/justifying the query (including one causal piece of a multi-evidence answer).
4. `contradiction` — Opposite proposition, negation flip, or explicit prohibition/failure relative to the query predicate (`Grade=3` when query specifically seeks failure/prohibition/counterevidence; `Grade=0` when contradicting the queried requirement).
5. `role_reversal` — Swaps subject/object, caller/callee, or dependency direction relative to the query (`Grade=0` for the queried directed relation).
6. `specialization` — Narrower subcase, parameter instance, or concrete subtype directly instantiating or contextualizing the query.
7. `modality_difference` — Differs on `must` vs `may`, `always` vs `optional`, `untested` vs `failed` (`Grade=0` when violating the queried modality/epistemic state).
8. `scope_difference` — Similar terms or pattern applied to a different system, version, experiment, or population (`Grade=0` or `1` depending on genuine transfer utility).
9. `unrelated` — No semantic or operational connection (`Grade=0`).

---

## 3. Calibration & Tie-Resolution Protocol

1. Two independent arm-blind `research` reviewers annotate overlapping splits (`Reviewer 1`: `Q01`–`Q24`, `Reviewer 2`: `Q17`–`Q40`, giving **`8` duplicate queries = `1,200` duplicate pairs = `20.0%` preregistered calibration overlap**).
2. Reviewers examine every document in the `150`-doc corpus against each assigned query without knowing retrieval scores or arm outputs, outputting non-zero utility/tag entries explicitly (and defaulting remaining explicitly reviewed unrelated docs cleanly to `(0, "unrelated")`).
3. Preserved raw reviewer outputs and disagreements are logged BEFORE adjudication into `s01_annotation_disagreements.json`, then reconciled deterministically into `s01_exhaustive_qrels_frozen.json` and SHA-256 locked BEFORE any S01 retrieval binary executes.
