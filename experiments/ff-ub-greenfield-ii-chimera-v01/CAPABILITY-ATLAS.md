# Chimera capability atlas v01

**State:** early integrated developmental machine; qualification HOLD.

| Capability | State | Evidence / limit |
|---|---|---|
| Entity extraction | Python JointIE and native Rust runner both execute | Same synthetic input produced exact span/type overlap: 5/5 document occurrences and 1/1 query occurrence. This is implementation agreement on one fixture, not accuracy evidence. |
| Relation extraction | Working as proposal generation | Two source-linked relation candidates in smoke v06; one alternate phrasing yielded four entities and zero relations |
| Identity | Deterministic fusion organ selects or defers | Current resolver v03 requires exact source/revision/span binding for graph claim endpoints; same-sentence graph-only proposals defer, while explicit local text+graph or exact-endpoint cross-sentence bridge plus agreeing raw GFM rank can select. Eight targeted regressions, the preserved 15-case suite, and a seven-check replay audit pass. The v10 selected disposition is preserved historically but superseded for current policy interpretation: v03 replays its stored model output as deferred. Still developmental only; no accuracy/generalization claim. |
| Candidate identity state | Rust interface and Python resolver both available | Rust `IdentityHypothesisSet` preserves candidates and request/graph bindings. Python resolution emits `SELECTED` or `DEFERRED`, always retains candidate IDs, and preserves union-start behavior on deferral. Current Python organ is deterministic rules, not a learned/calibrated identity model. |
| Public query grounding | Working | GLiNER query mention `Alice` matched to a source graph node and supplied as start mask |
| Native perception to graph reasoning | Integrated for query-start and selected-identity feedback | Native Rust GLiNER occurrence previously drove the query start. In v10 the selected entity became the single G-reasoner start mask and its final ranking passed exact adapter/reference parity. No iterative graph/perception revision loop yet. |
| Request classification | Working as observer | GLiNER chose `entity_lookup` with 0.925 confidence for “Which organization employs Alice?”; not used for routing |
| Graph projection | Working in Python first-light path; Rust implementation written | Positive admitted claims produce direct and synthetic-inverse edges; negative/proposed claims excluded by Rust projector |
| Graph reasoning | Working on CPU | Strict G-reasoner load and direct forward produced five node scores; adapter/direct reference equality was exact in v07; no accuracy inference from one synthetic item |
| Typed answer view | Working deterministic post-filter | Public word `organization` filters raw rank; raw top is Alice, typed top is Acme |
| Source trace | Working for smoke graph | Relation spans point to source entity spans; paths are provenance, not proof |
| Structured field extraction | Not yet connected | Next engineering territory |
| Learned identity resolver | Not implemented | The current deterministic fusion organ does not fit parameters or output identity probabilities. |
| Graph-conditioned perception / identity revision | Partial integration | Identity selection feeds back into graph reasoning once; no repeated extraction, node merging, or self-correction loop. |
| Multi-document, real-document operation | Not yet evaluated | No genuine document panel in current smoke |
| Native Rust runner/projector | Source present | Build and unit tests blocked by G: storage |
| GPU execution | Not started | CPU-only; no Chimera GPU lease/allocation |

## First-light evidence

Synthetic smoke v06: 1 document, 1 query, 5 entity nodes, 2 JointIE relation claims, 4 directed/inverse graph edges. Both relation scores crossed the fixed developmental inclusion cutoff 0.5 (0.5180 and 0.7888); these are raw model scores, not probabilities. The graph model ranked `Alice` first at -3.7978 raw score and the linked `Acme` second at -7.2208. After an exact public query type filter (`organization`), `Acme` becomes the first candidate. The intent classifier instead labeled the request `entity_lookup`; that output is recorded and not used for routing.

Smoke v05 and v06 emitted identical JointIE results, classification, graph, raw scores and filtered candidates. This is repeatability on one fixed synthetic example, not generalization.

## Second Light · Identity Resolution v02

The v09 union-start computation and candidate-conditioned score vectors remain preserved as the unresolved baseline. The deterministic public-text baseline and fused identity organ were compared on 15 hand-authored synthetic cases covering context swaps, relation reversal, competing/contradictory targets, distractor edges, novel strings, graph-only evidence, text/graph disagreement, reverse query direction, cross-sentence graph support, GFM disagreement, and missing query intent.

The fused organ selected 6 of 8 uniquely resolvable fixture cases (6/6 selected correct; 75% coverage), selected none incorrectly, and deferred on all 7 unresolved/conflict cases. The text-only baseline selected 7/8 unique cases (7/7 selected correct; 87.5% coverage), selecting the cross-sentence case less often than graph fusion but accepting the text-only case that fusion deliberately deferred. This is a finite deterministic fixture suite, not statistical evidence; lower fusion coverage is an explicit conservatism tradeoff.

The model-backed v10 fixture preserved both identical-name candidates, selected the occurrence at UTF-8 byte span `[16,20)`, retained the alternative at `[42,46)`, and linked the selected occurrence to Paris via the extracted `located_in` claim and public text. The post-run audit passed 14/14 checks. The selected identity was fed back into G-reasoning as a single start; its direct-reference parity was exact. The answer-type pool had one location node, so the GFM top-rank check was nondiscriminating on this item. Measured CPU run: 27.88 s reported wall time, 3.25 GiB peak working set, 28.95 s user + 9.42 s system CPU, 9.93 GiB host memory available at start and 6.79 GiB at end. No CUDA was used.

This is one reused synthetic development fixture and does not establish general identity accuracy, calibrated confidence, or relational truth. GLiNER relations remain proposals. The organ defers when support is ambiguous, contradictory, text-only, or opposed by GFM; it uses source-linked graph evidence to recover the cross-sentence synthetic bridge. See `runs/identity-resolution-v02/RESULT-SUMMARY.md` and its execution/audit receipts.

## Context-swap result v03

The second model-backed identity run used two same-name candidates and Paris/London answer-type nodes. The text matcher selected from bare `in`, but the graph extractor admitted only `works_for(Alice, Acme)` and no `located_in` claim. Raw GFM ranked London above Paris. Fusion returned `TEXT_ONLY_SUPPORT`, retained both candidates, preserved union-start reasoning, and did not make an additional forward. The declared sidecar expected a Paris selection, but “Alice works for Acme in Paris” does not uniquely assert Acme's location; preserve the 10/16 audit failure as an unsupported oracle expectation, not a model false negative. The text matcher false positive motivated the v02 cue fix. Full resources and receipts are in `runs/identity-resolution-v03/RESULT-SUMMARY.md`.

## Identity cue guard v04

The exact v01 resolver and stress helper are saved under `source-snapshots/identity-resolution-v01/`. Current resolver v02 removes bare `in` as sufficient evidence for `located_in` or `lives_in`. The prior 15-case synthetic suite still passes with 6/8 unique-case coverage, 6/6 selected correct, zero wrong selections, and all 7 unresolved cases deferred. The text-only baseline selects 7/8 unique cases with 7/7 correct in this fixture set. Four additional cue tests pass: bare-preposition deferral, explicit-text-only deferral, explicit-text+typed-graph+matching-raw-rank selection, and GFM disagreement deferral. The first helper attempt failed due to a missing fixture field and is preserved; corrected attempt 02 passes. CPU tests used about 22 MiB process working sets; no model/CUDA contact. A model-backed explicit-relation/distractor test remains below its 8 GiB memory preflight threshold. See `runs/identity-resolution-v04/RESULT-SUMMARY.md`.

## Identity resolver v03 · exact endpoint binding

The v02 resolver still allowed a same-sentence graph-only `located_in` proposal to select a candidate when public text did not disambiguate the attachment. The successor requires both exact endpoint spans in the claim evidence and text corroboration for local same-sentence relations. A graph-only bridge can cross sentence spans only in the same source revision with endpoint-exact evidence. Eight focused checks, the retained 15-case synthetic stress set, and an independent replay audit pass. Applying v03 to the preserved v02 model output now defers on `Alice works for Acme in Paris` and retains both Acme hypotheses. This one saved output shows a safer disposition, not a correctness/generalization estimate. First Light's pure adapter test and Windows-native resource fallback pass without installing psutil. Host memory remains below the 8 GiB model gate. Full receipts: `runs/identity-resolution-v05/`.

## Context-swap and distractor result v03

The second model-backed identity run used two same-name candidates and two location nodes. Its deterministic sentence matcher chose the second Acme via the broad token `in`, but the graph extractor did not produce a `located_in` claim for Acme; it produced only `works_for(Alice, Acme)`. Candidate-conditioned raw GFM rankings placed London above Paris. The fusion organ returned `TEXT_ONLY_SUPPORT`, retained both candidate IDs, kept the union-start graph computation, and correctly did not issue an extra selected-start pass. This is conservative deferral, not a resolved identity.

The frozen development sidecar expected a positive Paris selection, but the sentence “Alice works for Acme in Paris” can describe Alice's work location and does not unambiguously establish Acme's location. The declared-oracle audit remains preserved as FAIL 10/16; it is not counted as a model false negative because its positive expectation was underspecified. This run exposes a public-text matcher false positive on bare `in` and supports keeping text-only matches insufficient without stronger evidence. Measured CPU cost: 23.77 s wall, 3.25 GiB peak working set, 25.05 s user + 9.30 s system CPU; host available memory 7.95 GiB at model start and 5.50 GiB at end. No CUDA. See `runs/identity-resolution-v03/RESULT-SUMMARY.md`.

## Ambiguous identity diagnostic v09

On one synthetic query whose public surface matched two distinct `Acme` organization nodes, v09 retained the original union-start score vector and computed one extra G-reasoner score vector per candidate. Both vectors cover all five graph nodes and their stable rankings reconstruct under independent audit (18 checks passed). The graph/request hashes bind the diagnostic. This establishes that candidate-conditioned scoring runs through the current adapter; it does not show that the scores identify the intended occurrence. No candidate was selected, and no correctness labels were present. Both additional forwards took 46.37 ms in this single CPU run; end-to-end wall time was 27.36 s and peak working set was 3.49 GB.
