# KESTREL Phase II / II02 — Scientist Handoff

**Status:** Developmental evidence consolidated; not a qualification or promotion record.  
**Population exposure:** R13 DEV and parent predictions were previously exposed.  
**Protected evaluation / QUAL:** Not accessed.  
**Backbone:** Frozen UltraBERT; zero new encoder forwards in the RCAO pilot.  
**Library registration:** Pending; this session has no Worker write route.

## Decision in brief

II02 identifies a real identity-repair opportunity and a compact post-proposal filter that improves candidate selection on its small continuity panel. Neither result yields a qualified callable extractor. Gold identity repair increases record recovery but also increases tuple work and false emissions. The 50-update RCAO fit improved calibration candidate F1 while violating its predeclared recall-preservation gate. On DEV, RCAO improved eligible candidate-binding F1, yet retained only 12 of 120 gold records as valid candidates and produced only one exact complete record. Stop this RCAO fit; do not promote it or continue its checkpoint.

## Identity and downstream evidence

The main N1-R comparison covers 640 DEV documents, 160 roots, eight families and three repeated model seeds. The three seeds are repeated views of the same document population, not independent examples. N1-R is a gold identity-partition intervention over exactly aligned, eligible native occurrences; it is diagnostic, not an executable identity policy.

| Method, pooled across three seed runs | Coreference pairwise | Directed relation | Exact complete records | Predicted records | Tuple candidates, max arity 4 |
|---|---:|---:|---:|---:|---:|
| N0 native | 911 TP / 59 FP / 227 FN; F1 .864 | 106 / 1,091 / 1,214; F1 .084 | 18 / 2,757 / 3,582; F1 .0057 | 2,757 | 19,345 |
| I4 exact-additive partition | 912 / 34 / 226; F1 .875 | 110 / 1,095 / 1,210; F1 .087 | 18 / 2,798 / 3,582; F1 .0056 | 2,816 | 19,697 |
| N1-R preserve-ineligible | 1,138 / 0 / 0; F1 1.000 | 154 / 1,011 / 1,166; F1 .125 | 42 / 3,117 / 3,558; F1 .0125 | 3,117 | 23,797 |

The oracle corrects 227 observed false-split pair errors and 59 false-merge pair errors in the eligible matched-occurrence metric. It recovers 24 exact-record run rows, representing 20 distinct document/record identities: 19 B3 `meet`, four B7 `operational`, and one B8 `inside` occurrence. Those are repeated-seed outcomes, not 24 independent records. N1-R preserve gains 24 exact records but adds 336 false records and about 23% more tuple candidates than N0. I4 repairs 25 false-merge pair events and 12 false-split events, introduces 11 false-split events, and leaves the aggregate false-split count essentially unchanged.

The gold-upstream comparison isolates identity’s downstream effect. Across three repeated seeds and 3,600 record-scoring instances (1,200 corpus records repeated per seed), G0/D2 (gold typed mentions, learned identity) yields 309 exact records, 8,402 false records and 3,291 misses. G1/D3 (also gold resolved identity) yields 492 exact, 2,640 false and 3,108 missed; complete documents rise from 131 to 137 of 1,920 repeated document runs. Directed relations move from 503/1,684/817 to 895/448/425 TP/FP/FN; events from 426/5,263/774 to 809/236/391. This demonstrates an identity-repair opportunity, not native identity capability.

The record-conditioned role-view diagnostic did not justify further deterministic member selection: maximum role confidence scored 470/490 slots versus 469/490 for the mean view, with no exact-record change. Local and global hypothesis top-K coverage were identical at K=1,2,4 for every seed. Gold unresolved-participant obligations remain 40 per seed and are not covered by resolved-identity scores.

## RCAO post-proposal pilot

RCAO uses a 22,593-parameter `351→64→1` MLP over cached P2 features, trained on seed 101 for 50 updates. It used 0.634 seconds of optimizer time and no new encoder forwards. Fit and calibration used 137 and 124 eligible TRAIN-side candidates. Calibration F1 improves from .719 to .769, but recall falls from .926 to .833; the frozen continuation gate required no recall loss, so the fit stopped at 50 updates.

The locked DEV scoring is the previously exposed 64-document / 16-root continuity subset, with one model seed. All outputs were committed before DEV targets were opened. There are 93 proposed records, 90 resolved candidates and three unresolved candidates passed through unchanged. Only 15 of 120 gold records have a valid predicate/participant-binding proposal in this inventory (12.5% proposal coverage); no filter can recover the other 105.

| DEV policy | Eligible candidate binding TP/FP/FN | Candidate binding P/R/F1 | Exact complete-record TP/FP/FN | Exact docs |
|---|---:|---:|---:|---:|
| R0 native | 15 / 75 / 0 | .167 / 1.000 / .286 | 1 / 92 / 119 | 0/64 |
| R1 raw predicate threshold | 5 / 19 / 10 | .208 / .333 / .256 | 0 / 27 / 120 | 0/64 |
| RCAO1 learned compatibility | 12 / 19 / 3 | .387 / .800 / .522 | 1 / 33 / 119 | 0/64 |

RCAO suppresses 56 of 75 eligible invalid candidates while removing three valid candidates; it retains the sole exact complete record. The raw filter suppresses the same 56 invalid candidates but removes ten valid candidates, including that exact record. Despite this candidate-level gain, RCAO leaves full-record F1 at .013 (one exact record) and complete-document exactness at zero. Directed-relation TP falls from five under R0 to two under RCAO; event TP remains zero. Mention and identity outputs are unchanged by construction. Candidate filtering is therefore a bounded useful mechanism, not a complete extraction repair.

The family pattern is highly concentrated: B7 supplies 10 of the 15 valid binding proposals and RCAO retains all 10, but only one becomes a fully exact record; B8 supplies five and RCAO retains two, with zero exact full records. B1, B2, B3 and B6 mainly contribute false proposals; B4 and B5 contribute none, including no proposals against B5's 24 gold record obligations in this subset. This small subset cannot establish population-wide family performance or seed stability.

## Recommended next decision

Retain N1-R as an oracle diagnostic, I4 as an experimental deterministic comparator, and RCAO1 as a versioned experimental filter. Keep the native P2 path as the reference. The most informative next developmental question is proposal coverage: for missing record obligations, separate missing participant mentions, missing identity combinations, absent tuples, predicate rejection and record-cap loss before designing another filter. If a new fit is justified, it needs its own frozen contract and must preserve the failed RCAO continuation gate; the present checkpoint receives no more updates. No conclusion about backbone adaptation follows from these results.

## Evidence and custody

The principal receipts are listed in `II02-SHA256-MANIFEST-V01.json`. The RCAO scoring contract, predictions and result bind to the existing Phase 0 population lock and accepted R13 v04 scorer. Three implementation failures are retained under `receipts/` and superseded by explicit v2–v4 corrections; no scientific result was edited. The RCAO score result is `D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\rcao_pilot\attempt-002\scores\seed-101\II02-RCAO-DEV-SCORES-V01.json`.

The connected Library surfaces in this session are read-only; no registration is claimed. The accompanying registration script defaults to a local hash dry run and refuses to write until an authorized Worker route is available.
