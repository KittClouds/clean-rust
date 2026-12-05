# IA05 computational-consumption consistency

## Source-grounded interfaces

The source map and stored/consumed/exported ledger trace the path from cached token states through span scoring, candidate admission, identity clustering, tuple enumeration, predicate admission, multiplicity, role and field heads, attribution pointer, evidence rank, and record assembly.

- Mention confidence and entity-type outputs are stored/exported but are not consumed by `decode_records` in the tested decoder path.
- Mention and entity representations, candidate ordering, tuple positions, predicate score, role-slot index, and node order are consumed.
- Candidate caps can remove candidates before downstream processing. Tuple candidates are combinations in node order; directed orientation is left to role heads.
- Role predictions are independent per tuple member and have no global uniqueness constraint.
- Evidence candidates are scored per record and top-count evidence is selected; the output confidence remains the predicate score alone.
- The record confidence is not calibrated as complete-record correctness. On native DEV, mention Brier scores were 0.135–0.183 for P2 and 0.140–0.155 for IA04, while record-confidence Brier scores were 0.743–0.796 and ECE 0.844–0.879.

## Controlled consumption evidence

P2 and IA04 V2 share the same seed-matched parent checkpoint; the added IA04 verifier changes mention admission only. On 64 common-input documents, all shared parent tensors matched. Gold mention representations, entity-node representations and order, per-call hashes/shapes for downstream neural modules, and assembled semantic records matched exactly 64/64. This establishes downstream equivalence under the supplied common input, not equivalence of native predictions or general performance.

D1/D2 changed the mention-type fields but their semantic-record payloads were exactly identical on 640/640 documents for each seed, consistent with the type field not being consumed by the downstream decoder. D3/D3U changed record payloads on only 3/1,920 rows; unresolved candidate sets have little demonstrated downstream effect under these inputs. The full all-gold ceiling assembled exact outputs on 64/64, so no assembly defect was observed with complete valid input fields.

## What remains unresolved

The tests do not establish whether a neural record operator should consume types or unresolved sets; they establish the current code path's behavior. They also do not fully separate predicate acquisition from candidate enumeration, record multiplicity, and caps, because the available D4 anchor seam combines predicate and unordered operands. Field acquisition and final record matching interact; cumulative oracle improvements are not additive causal contributions.
