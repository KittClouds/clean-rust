# GR-04 exposure ledger

Everything seen before the terminal freeze that could have shaped the learner, the workload or the gates. Campaign `grimoire-gr04-abstraction-forge-v01`. Review: AI only.

## 1. Seeds used

| Use | Seed | Seen in |
|---|---|---|
| Development history | `0x67040001` | every development run |
| Development tasks (world seeds are derived from it) | `0x67040002` | every development run |
| Placebo | `0x67040003` | a001, a002, rehearsal |
| Conformance histories and libraries | 3, 4, 5 and other small fixed values in `tests/conformance.rs`; one greedy-gap case found by a search over seeds up to 168 | tests only |
| Equivalence sampling constants | `0x47523034`, `0x52454630` | fixed in the source; not population seeds. No certificate or row has needed sampling |

**No terminal seed exists.** Seeds derive from the manifest hash and a nonce the Owner GO will supply. `scripts/test_adjudicate.py` calls the derivation with a fake manifest hash and the literal nonce `"nonce"`; those values are not terminal seeds.

## 2. Runs, including failures

| Run | Status | What it showed |
|---|---|---|
| A0 design checks | succeeded | Restricted-model identities on the conjunction model |
| conformance a001 | failed | Reference counted a binder name as an operand (3 of 11 tests) |
| conformance a002 | succeeded | 11 of 11 |
| acquisition a001 | aborted | Command timeout during search-aware selection; nothing written |
| defect controls a001 | failed | 11 of 12; one clean run failed from a stale build. Output overwritten |
| defect controls a002 | succeeded | 12 of 12 |
| dev campaign a001 | succeeded, limited | 12 worlds: 7 of 128 identified; placebo inert |
| dev campaign a002 | succeeded | 48 worlds: 84 identified; T5 quantity 1.26; 10 confident wrong on mimics |
| optimum a001 | succeeded | Greedy equals the exhaustive optimum, 639 bits |
| arm memory a001 | succeeded | Rows equal a002 |
| conformance a003 | succeeded | 25 of 25 |
| defect controls a003 | succeeded | 12 of 12 |
| conformance a004 | succeeded | 25 of 25 on the freeze source |
| defect controls a004 | succeeded | 12 of 12 on the freeze source; same output as a003 |
| terminal rehearsal a001 | succeeded | The whole terminal pipeline on development seeds. Certificates and 1,024 rows equal a002; libraries equal those of a001 and a002; single-arm rows equal; reconstruction passed. New to see: wall times, peak memory and lifecycle figures of this pipeline. It does not exercise freeze verification, which is checked against the manifest |

Two further test iterations failed during development and were fixed: a restricted-model control needs a universe larger than the target, and a selection test set its universe too small.

## 3. Changes made after seeing results

| Change | Made after | Why |
|---|---|---|
| Quantifier operand and enumeration bound fixed in the reference | conformance a001 | Defect |
| Overlapping-cover test strengthened | defect controls a001 | The control was blind |
| Restricted-model controls use a universe larger than the target | Stage A results | A stated identity was conditional |
| 12 worlds to 48 | dev a001 | Too few tasks identified, computed by the reference independently of any arm |
| Placebo restricted to constants the reference library uses | dev a001 | The control could not be applied |
| T1 to T5 thresholds and the 90% validity floor | dev a002 | Proposals chosen **with the development values known** |
| Terminal contract clarifications (populations, correctness, harm, lifecycle, attempt limit) | dev a002 and the Scientist 1 disposition | Requested before freeze |
| Runner: seeds as arguments; `certify` and `terminal` modes; reconstruction check; B4-lifted not acquired; certification budget 5,000,000 to 50,000,000 | the disposition | Needed to run the contract. No learner, generator or search code changed |
| Driver and adjudicator written | the disposition | Frozen before any terminal value exists |
| Driver hashes text files with LF line endings | edited while rehearsal a001 ran | A checkout must not change the freeze identity. Only freeze verification uses it |

The adjudicator was applied to the a002 rows (with the a001 acquisition they reuse) and reproduces the report's T1 to T5 values. It labels that input `CORRECTNESS_FAILED` only because a002 recorded no reconstruction file.

## 4. Standing exposure that the terminal run does not remove

- The four template families, the task generator and the four task classes are fixed and fully known to the author of the learner, who wrote all of them.
- Every threshold was set knowing the development value it gates.
- The terminal seeds vary instances and worlds only. They do not provide unseen structure.

## 5. History identifiers

Commits were rewritten once, before any push, to remove committed build output; the map is in the development report, section 7. Records registered before the rewrite quote the old identifiers.
