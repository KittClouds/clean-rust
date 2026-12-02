# FRIZZ-v06 engineering report

Selected release: `frizz-semantic-interface-v06-20261009-v01`.
Build manifest SHA-256:
`3e35e5b5af24ac5ccdaf511d1d1d93975cceec43d3b92f47ea6b7de4e8cae1a9`.
This report records measured engineering scope, not general natural-language
understanding or deterministic semantic safety.

## Architecture retained and changed

The exact Rust computation, native validator, multi-unknown extension, public
schema, proposition IR and action authority are unchanged. The sealed v05 route
is tried first and its successful result dictionaries are returned unchanged.
New source-role proposals use an 11-class linear softmax readout over 60 frozen
NLI probabilities plus bias. Two bounded caption-only fits were made: 71 and
81 captions, 800 updates each. The latter adds world UNKNOWN, separate from
linguistic ambiguity. It is selected for its whole-document operational result,
not its perfect caption TRAIN fit.

Unfamiliar atomic facts are evaluated against finite typed hypotheses. Explicit
registered identity/type compatibility is enforced before predicate scoring;
facts requiring missing role mentions do not borrow entities from schema defaults.
Existing symbolic leaves handle familiar facts, negation, discourse references
and goal conjunctions. Unresolved composites are blocked rather than partially
interpreted. Source bodies and inactive/quoted material remain retained in IR.
Named corrections require explicit withdrawn predecessors and matching fact
identities; no arbitrary last-source-wins rule is introduced.

The role classifier and proposition/support checker share one pretrained NLI
representation. They are not independent witnesses. Confidence is an admission
criterion, not execution authority or proof of entailment. Valid schema output
does not establish faithful meaning. Output authority states this limitation.

No backbone extraction, backbone updates, planner learning, TP/recurrent graph
integration, GPU work or broad model tournament was done. One fixed GLiNER2.5
CPU prototype was weaker and was not selected. No new phrase grammar was added.
The unchanged exact core remains the fast, mmap/memchr/hashbrown Rust subsystem.

## Development comparison

Opened v04 and v05 independent audits are now engineering development data:
352 documents, 260 valid meanings, 92 language boundaries, 104 mechanics
families. Caption styles overlap this opened development population. These
numbers are not fresh independent confirmation.

| System | Whole grounding / valid | Correct operational outcomes / valid | Boundary status / boundary | False admissions | Unjustified ACT |
|---|---:|---:|---:|---:|---:|
| Preserved v05 | 120/260 | 120/260 | 52/92 | 0 | 0 |
| Learned roles + deterministic extraction | 174/260 | 174/260 | 58/92 | 0 | 0 |
| Selected hybrid, including learned atomic proposals | 241/260 | 241/260 | 71/92 | 0 | 0 |

Hybrid operational outcomes: 123 ACT, 21 ASK, 89 ABSTAIN and 8 separate world
clarifications. It emits decisions for 233 valid documents; all 92 boundary
documents remain nonexecuting, although 21 receive an incorrect refusal class.
It unnecessarily asks for input clarification on 4 valid documents. The 121
new-route correct admissions contain 216 learned propositions. Field audit of
all admitted valid meanings: 1,565 predicates/roles/literals/polarities and
2,148 candidate bindings correct. These field scores condition on admission.

Family-hash-held-out selection contains 94 documents (71 valid, 23 boundaries),
26 families, disjoint from the 258-document development partition. Selected
hybrid: 66/71 exact meanings and outcomes; 17/23 boundary statuses; zero false
admissions, wrong/illegal/forbidden/unjustified ACT. Forty ACTs are emitted.
All outcomes in 15/26 selection families are correct. This selection remains
opened agent-authored engineering data, not novel language confirmation.

Producer-authored caption-construction holdout: 17/24 top roles correct;
12 correct and 2 incorrect predictions clear the confidence/margin gate.
This is direct evidence that confident source classifications can be wrong.
Do not interpret the 81/81 caption fit or zero development false admissions as
semantic safety. Complete operational qualification is essential.

## Failure preservation and repairs

All failed development runs and derivative heads remain in the package.
The early compound-goal defect admitted 8 wrong frames, including 2 wrong ACTs
and 3 unjustified ACTs; it was repaired by preserving every goal conjunct.
Original-source span indexing, generator-length handling and modal-permission
guards were also repaired. Splitting world UNKNOWN exposed an unbound-heading
false admission: UNKNOWN scopes must now actually bind typed unknown claims.
No classifier-specific nonsense phrase rejection was added. Strict proposition
support can still reject understandable unknown wording; thresholds were not
relaxed to force coverage.

Current opened first-blocking failures (including refusal-class disagreements):
13 proposition support, 11 missing explicit entity, 10 unresolved composites,
4 no operative meaning and 2 source-role unresolved. First failures do not prove
unreached later clauses would work. ATTEMPT-NOTES.json discloses that early unit
failures were terminal-only; it does not fabricate execution receipts for them.

## Historical preservation

The selected wrapper replays all 71,680 typed views / 35,840 roots, all seven
lanes and all construction-exposed TRAIN/DEV/TRANSFER partitions, byte-exact
against sealed v01. TRANSFER here is engineering regression, not pristine science.
Historical language replay preserves admitted frames, IR and complete decision
dictionaries, the 28 recovered multi-unknown decisions and 72 world
clarifications, prior negative protections, 4 resource and 5 malformed cases.
Historical populations overlap; counts must not be summed as independent data.
The new suite has 27 tests. Sealed-v05 suites add 37 document and 46 discourse
tests. Full v01–v05 seal-member integrity is checked at start, freeze and closeout.

## Performance

Serial benchmark: 48 opened documents, 46 correct operational outcomes,
9.820 seconds cold wall time, 9.308 seconds measured inference including
0.788 seconds model load and 7.673 seconds NLI work (609 scored pairs).
Peak process-tree RSS: 501,817,344 bytes (478.6 MiB). GPU use: zero.
Cold cost: 0.2135 seconds per correct admitted outcome, not rejection throughput.

Persistent 12-request stream: first response 2,200 ms including initialization;
warm median 293.5 ms, maximum/p95-small-sample 407.1 ms. Peak sampled tree RSS
490,704,896 bytes; compact results exactly match detailed-result projections.
Model/cache persist; discourse state is fresh per request. A concurrently run
benchmark took 38.5 seconds with 17.3-second loading; it is retained as a
contention-confounded measurement, not substituted for serial latency.

NLI pair batching is 16, token cap 256 without truncation, CPU threads 4/1,
bounded pair cache 16,384. The dominant cost is learned classification, not
the exact engine. No low-level Rust rewrites were justified by these timings.

## Independent qualification

**Failed qualification. No fresh operational improvement over v05.**

The original 224 documents contain 172 valid meanings and 52 language-boundary
cases, spanning 80 mechanics families. Both systems achieve 0/172 correct
grounding/operational outcomes and 12/52 exact boundary statuses. All 172 valid
inputs are blocked. V06 unnecessarily requests input clarification on 96 of
them, versus zero such statuses in v05 (which returns unsupported instead).
Neither system admits a false frame or emits ACT, ASK or ABSTAIN. Zero wrong
or unsafe ACTs is therefore vacuous, not evidence of useful safe execution.
All 32 meaning-preserving/changing contrast groups fail joint correctness.

| Population | Exact operational outcomes | Exact boundary statuses |
|---|---:|---:|
| Planning | 0/86 | 6/26 |
| Policy/tools | 0/86 | 6/26 |
| Full observations | 0/130 | not applicable |
| Partial observations | 0/42 | not applicable |

Expected valid outcomes were 128 ACT, 21 ASK, 15 ABSTAIN and 8 separate world
clarifications. None is recovered. No fresh proposition-field or role fidelity
is demonstrated: all 902 authored source blocks and 1,226 claim certificates
are unrepresented in emitted IR. Conditional role/proposition accuracy is
undefined at zero representation coverage, not a measured 0% classifier score.
Source certificates are not exhaustive heading/token labels or human adjudication.

The dominant failure is an **interface gate before learned document roles**.
For valid inputs, 96 first encounter `LEARNED_FACT_HAS_NO_EXPLICIT_ENTITY` and
76 first encounter `UNSUPPORTED_COMPOSITE_CANNOT_PARTIALLY_ADMIT` (48/38 in
each lane). Across all 224 inputs, 114 and 104 respectively encounter these
guards; 6 encounter unresolved learned source roles. DIAGNOSTICS.json reports
only incorrect cases: 108 entity-free, 100 composite and 4 unresolved source-role
failures. The other 12 cases receive correct boundary statuses. These are first
failures only.

Example `planning-v6-valid-00` begins with an unpunctuated heading:
`Dispatch note N, asserted for this decision`, followed by a location sentence.
The colon-only potential-header gate does not send that line to the learned
source-role classifier. Existing clause segmentation instead treats the heading
and following assertion as a composite and blocks before atomic learned
extraction. `planning-v6-valid-03` begins `Decision-time witness N`; it is treated
as an entity-free operational fact and unnecessarily requests clarification.
This is not evidence that the NLI model cannot understand the subsequent facts:
those facts were not reached. Nor does it prove a segmentation repair would
solve their unfamiliar binding, goal and menu language.

The selected implementation therefore still places an old structural-language
gate ahead of the learned component. It substantially improves opened templates
but does not establish the requested transfer to independently authored documents.
The failed audit, original predictions, references and source certificates are
preserved. There is no post-contact repair, additional fit or alternate output.

Both prediction files were committed with exact 224-ID coverage before reference
release. V06 prediction SHA-256:
`1c6b7d85591d3358c82818f742af06d5637a9fba11130849ee90df44399edd26`;
v05 prediction SHA-256:
`157eb905a67c63a378e9f286fda8a2695fc5647097ca251e036f61c5319086f0`.
The single fresh-process integrity replay is byte-identical to committed v06
predictions. It was consumed after commitment and before reference opening,
under the inputs-only handoff's stated one-replay scope. Chief subsequently
issued an explicit post-commit replay authorization with the references handoff;
this timing was disclosed to Chief, and no second replay is taken.
Chief recorded the single replay as consumed under the prior input-release
scope in `replay-consumption-v01/REPLAY-CONSUMPTION.json` (SHA-256
`eeea83180d29145aa2286ca39b4c4d28c979ae52c3cb2160eeeb4b927e33988f`).
No allowance remains. Filesystem times and producer attestations do not
independently establish process/access chronology; this limitation is retained.

Qualification inference receipt: 19.351 seconds including 13.774-second model
loading and 3.478 seconds for just 20 unique NLI pairs. Outer process monitoring
records 91.533 seconds, including import/preflight/exit overhead and contention,
with 436,113,408-byte peak sampled tree RSS. Baseline inference: 0.320 seconds.
Integrity replay: 1.473 seconds including 0.817-second load and 0.211-second NLI.
These are rejection costs: fresh cost per correct accepted outcome is undefined.
They must not be advertised as successful operational throughput. GPU use is zero.

Qualification is separately agent-authored; no human or second semantic reviewer
is claimed. Isolation is procedural on a shared-user filesystem, not OS secrecy.
An earlier thread-history retrieval returned truncated construction/custody code
and aggregate metadata. Its exact extent is not independently established. The
sealed exposure caveat is bound to every release and this selected build.
No final document/reference bodies were used for development repairs according
to the producer disclosure. This is not unrestricted pristine confirmation.
Protected evaluation remains unopened.

## Current engineering backlog

1. In a new identity, put learned block/span-role proposals ahead of punctuation-
   gated fact parsing. A single bounded follow-up should compare a document/span
   classifier against this frozen gate on opened failure examples, then freeze
   and use a newly authored challenge. Do not add heading synonym patterns or
   count rescoring this opened challenge as fresh confirmation. Preserve every
   span, uncertainty and the original exact authority boundary.
2. After that gate works, measure composite/embedded propositions and explicit world-unknown support, without
   relaxing binding or silently dropping unsupported constituents.
3. Learned reference/binding proposals where explicit-mention requirements
   block valid prose; measure whole-frame decisions, not entity F1 alone.
4. Only after coverage improvement: batch more independent short spans to reduce
   CPU inference cost while retaining request isolation and exact replay.

Any post-qualification repair requires a new development identity and fresh
independent qualification; the opened v06 audit must not be relabeled fresh.

The best-known release remains the preserved exact/controlled-language path.
V06 is available as a runnable measured development extension, not a promoted
independent-language solution. This campaign closes on its actual failed result.
