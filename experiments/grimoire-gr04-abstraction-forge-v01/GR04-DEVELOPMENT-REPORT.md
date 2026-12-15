# GR-04 Abstraction Forge: development report

Campaign `grimoire-gr04-abstraction-forge-v01`, under `OWNER_GO__GRIMOIRE__GR04__DEVELOPMENT_A001`.
Development seeds only. No terminal run, promotion or release. Review: AI only (one agent).

## Bottom line

- **Representation:** parameterized definitions shorten the history description from 963 to 639 bits (34%). 639 is the proven optimum for four definitions from the candidate set. Reusing whole subprograms without parameters saves nothing.
- **Beneficial tasks:** the learned library evaluates about 1/20 of the candidates per task (geometric mean ratio 0.048, 31 pairs).
- **Mixed workload:** it is **not** a net saving. The per-task geometric mean is 0.45, but the total candidates evaluated are 1.26 times the no-library total, and wall time is 1.4 to 1.6 times (two runs).
- **Harm:** near-miss and irrelevant-but-applicable definitions cost more, and on all 10 observational mimics the library turns an ambiguous answer into a confident wrong one.
- **Bottleneck:** recruitment. All definitions are admitted to every task. An oracle that picks the right one gets 0.17 on the mixed set and no wrong answers.

## 1. Mechanisms and boundaries

| Mechanism | Implemented as | Boundary |
|---|---|---|
| Candidates | Typed anti-unification over all operand bijections; least general templates for their matched sites | At most 8 operands; 100,000 alignments |
| Definitions | Immutable, identified by a tagged hash of the canonical template; explicit dependency validation; capture-avoiding expansion | Internal degeneracy rejected; external overlap allowed |
| Rewriting | Exact operand-subset cover with calls | 16 operands |
| Acquisition | B1 exact reuse, B2 greedy, B3 bounded optimal (K=4), B4 search-aware forward selection, L lifted candidates, P placebo | B4 is greedy and is not an optimum |
| Recruitment | None, all, declared-vocabulary filter, oracle (diagnostic) | No learned applicability |
| Synthesis | Level-wise enumeration over one shared expanded-program universe; kernel `ask` per candidate and world | Inline cost at most 5, at most 4 operands, one quantifier in W3 |

The frozen K0 kernel is a dependency and was not modified. No sibling mechanism is integrated.

## 2. Exact reference and conformance

The reference (`grimoire-abstraction-ref`) depends only on the K0 kernel. It does not reuse the learner's alignment, enumeration or cover code. It does receive two inputs from the learner side: the ground atom alphabet of each universe, and definition templates as source text when pricing them.

- Learner and reference agree on candidate sets (8 populations, 0 missing, 0 extra), rewrite costs (270), bounded optima (8 populations) and minimum-cost levels (ground and quantified).
- The first conformance run failed 3 of 11 tests: the reference counted a binder name as an operand. The log is retained (`receipts/conformance-a001-FAILED.log`).
- 12 of 12 declared defects, applied as source patches to scratch copies, are detected (`receipts/defect-controls.json`). A first attempt detected 11: the overlapping-cover test could not tell overlapping from disjoint cover, and was strengthened. Stale incremental builds also made one clean run fail; copies now get fresh timestamps.

### Corrections to inherited statements

1. **The complete-level controls (2880, threshold 4/23, harm 10.31%) hold only if the universe admits programs larger than the target.** The reusable definition plus three atoms is a 5-atom program pulled down to the target's cost level. With the universe cut at the 4-atom target size, the library level counts are 2516, not 2880, the complete-level harm disappears, and the first-target nonreusable rank is 1652, not 1834.
2. **Doubling definitions are first refused at level 9** under the K0 syntax-node measure. A0 said level 11 from a toy measure.

## 3. Utility results

Metric: distinct canonical candidates evaluated to the end of the first consistent cost level, as a paired ratio against no library (B0), over tasks the reference certificate identifies and both arms solve. Below 1 is a saving.

### 3.1 Transfer, run a002 (128 tasks, 48 worlds, 84 identified)

| Arm | All | Beneficial | Irrelevant | Harmful | Total evaluated | Correct | Confident wrong |
|---|---:|---:|---:|---:|---:|---:|---:|
| B0 none | 1.00 | 1.00 | 1.00 | 1.00 | 1,141,552 | 86 | 0 |
| B1 exact reuse (0 definitions) | 1.00 | 1.00 | 1.00 | 1.00 | 1,141,552 | 86 | 0 |
| B2 greedy / B3 optimal (same library) | 0.45 | 0.048 | 1.51 | 1.83 | 1,440,952 | 86 | 10 |
| B4 search-aware | 0.51 | 0.073 | 1.51 | 1.67 | 1,363,592 | 85 | 10 |
| P placebo | 2.68 | 3.52 | 1.93 | 2.90 | 2,740,504 | 86 | 0 |
| O oracle (diagnostic) | 0.17 | 0.034 | 1.00 | 0.13 | 562,544 | 86 | 0 |

B4-lifted chose the same library as B4. The declared-vocabulary filter (B4-declared) changed nothing measurable.

No search ended incomplete or exhausted, and no equivalence check was sampled.

- **Where it costs more (B3):** 33 of 84 paired tasks. Irrelevant definitions in the task vocabulary: 2.23. Near-miss tasks: 3.40, all 11 worse. Cost-level competitors: 0.99, 6 of 11 worse.
- **B4 against B3:** worse per task on beneficial tasks and it lost one correct resolution; better on total expenditure and on cost-level competitors (0.54); worse on near-misses (5.14). Neither dominates.
- **Placebo:** same shapes with scrambled content costs 2.4 times B0 in total. Extra callable definitions are expensive by themselves, and the learned content is what recovers the cost.
- **Changed interpretation:** on the 10 mimic tasks B0 reports `MINIMAL_AMBIGUOUS` with the target among the answers. B3 and B4 report `MINIMAL_CONSISTENT` with a different program. These tasks are not identifiable, so this is an inductive preference of the library, not a failed proof, but the outcome label alone would mislead.
- **Other measures (B3 total / B0 total):** generated encodings 5.8 times, K0 steps 1.6 times. Geometric mean paired ratios: first-target expected rank 0.44, generated 0.76, wall time 0.52.

### 3.2 Diagnostics, run a002

| Workload | Result |
|---|---|
| Sharing (24 tasks) | The library learned from positions that always varied together: 0.096 on shared-position tasks, 1.44 on independent ones (all 12 worse). Adding refinements: 0.25 on both. Re-acquiring from history that separates the positions: 0.135 on both. No correctness loss. |
| Lifting (W2) | **Null.** Lifted candidates never changed the selected description length at any share of differing constants. Larger definitions dominated both probe definitions, so the workload did not isolate the question. |
| Quantified (W3, 24 tasks) | Instances of learned templates: 0.0022 (16 pairs). This is the best case. The 8 other-quantifier tasks are not identified, so **harm was not measured here**. |
| Near-identical definitions (W5, 12 variants) | 0.69 against 0.21 for B3; 12.3 million encodings generated against 279 thousand with no library. History description 1190 bits, worse than no library (963). |
| Library size (W6) | 1 definition: 0.48, total 0.80 times B0, no wrong answers. 2: 0.40, total 1.16. 4, 8, 16: 0.21, total 1.15, 5 wrong answers. No change above 4. |

### 3.3 Run a001, retained

a001 used 12 worlds, and its placebo used constants that no task declares. Two consequences: only 7 of 128 tasks were identified, so its headline ratios (B3 0.134, B4 0.165) rest on 7 pairs; and its placebo was inert (ratio exactly 1.00), so it controlled nothing.

**Both changes for a002 were made after seeing a001.** The world count was raised because identification, computed by the reference independently of any arm, was too low. The placebo was changed because it could not be applied. Acquisition was not repeated: a002 reuses a001's libraries.

## 4. Economics

### Acquisition and representation

| Method | Seconds | Total bits | Definitions | Search complete |
|---|---:|---:|---:|---|
| B0 | 0 | 963 | 0 | |
| B1 | 0.02 | 963 | 0 | yes |
| B2 greedy | 0.18 | 639 | 4 | greedy |
| B3, 400,000 nodes | 245 | 639 | 4 | no |
| B3 exhaustive (3,926,175 libraries) | 1,959 | 639 | 4 | yes |
| B4 search-aware | 7,155 | 677 | 4 | greedy |
| B4 lifted | 6,903 | 677 | 4 | greedy |

Greedy found the optimum on this history. The four definitions of B2 and B3 are exactly the four templates that generated the history.

### Execution and break-even (a002, wall seconds)

| Arm | Total wall, 128 tasks | Break-even, beneficial only | Break-even, mixed |
|---|---:|---:|---|
| B0 | 112 | | |
| B2 | 177 | 1 task | never |
| B3 | 180 | 348 tasks | never |
| B4 | 167 | 12,514 tasks | never |
| O | 57 | | |
| P | 279 | never | never |

Wall time is noisy: the same arm moved by up to 13% between runs (B0 112 s, then 127 s), while every count was identical. Read wall figures and break-even counts as rough. B1 does the same work as B0, so the "break-even" values in its raw entries are noise. Recruitment time is negligible because no arm does more than filter.

### Peak memory

Each arm over the 128 transfer tasks in its own process, without the reference certificates (`receipts/arm-memory-a001/`):

| Arm | Peak working set | Wall seconds, this run |
|---|---:|---:|
| B0 | 141 MiB | 127 |
| B3 | 162 MiB | 176 |
| B4 | 167 MiB | 155 |
| O | 140 MiB | 51 |
| P | 171 MiB | 248 |

Every counted field of these 640 rows equals the corresponding a002 row. The peak includes building all 128 tasks, which every arm shares. Acquisition alone was observed near 41 MB during a001. Whole-campaign peaks (526 and 604 MiB) include the reference checker and are not attributable to an arm.

## 5. Limitations

- **Task families equal history families.** Unfamiliar means new entities, new worlds and, for some beneficial tasks, one extra conjunct. Nothing here shows transfer to new structure.
- One history seed, one task seed, one domain of small sizes. No uncertainty interval.
- Recruitment is not learned. Every definition is admitted to every task.
- The geometric mean and the total disagree on the mixed set. Neither alone describes it.
- Status observations are random four-valued draws per world, which is not a model of any real source.
- Wall times are from one Windows machine, single-threaded.
- AI-only review. Nothing here is human-adjudicated or independently replicated.

## 6. Proposed terminal thresholds and workload contract

A proposal for review. Nothing is frozen or authorized.

**Frozen before exposure:** source commit; K=4; universe inline cost 5 with 4 operands; 48 worlds; 32 tasks per class; search budget 3,000,000; three new history seeds, each with its own new task seed.

**Primary arm:** B2 (same result as the optimum here at a fraction of the cost). Per seed, one exhaustive B3 run certifies whether greedy was optimal. B4 is secondary and not gated. B0, B1, P and O are controls.

**Validity, decided from certificates before any arm result is read:** at least 90% of beneficial, irrelevant, near-miss and competitor tasks identified. Mimic and sharing tasks are unidentified by construction. A seed that fails this is invalid, not failed.

**Gates, each required on every seed without pooling:**

| Claim | Gate | Development value |
|---|---|---|
| T1 representation | B2 bits at most 0.80 of B0 | 0.66 |
| T2 beneficial synthesis | geometric ratio at most 0.25 and total ratio at most 0.50 | 0.048 and 0.13 |
| T3 no lost resolution | 0 identified tasks solved by B0 and not by B2 | 0 |
| T4 content, not call availability | B2 below P on both ratios | 0.45 vs 2.68; 1.26 vs 2.40 |
| T5 mixed net utility | geometric ratio at most 0.75 and total ratio at most 1.00 | 0.45 and **1.26, fails** |

T1 to T5 are reported as separate claims. Confident-wrong counts on unidentified tasks, wall time, peak memory and break-even are reported and not gated.

On development evidence, T5 would fail. Two choices for review: run the terminal test as specified and record that failure, or first authorize development of a recruitment (applicability) mechanism, which the oracle result suggests is where the headroom is.

## 7. Source and custody

| Item | Commit |
|---|---|
| A0, preserved unchanged | `83082a48` |
| A1, before implementation | `68015d22` |
| Stage A | `d92f89aa` |
| Stage B and reference | `1d12617a` |
| Run a001 and its source | `5c620251` |
| Source of run a002 | `7bafc91b` |
| a002 receipts, exhaustive optimum, single-arm mode | `0f37d13d` |

All commits are local. Nothing is pushed, merged or tagged.

History rewrite (2026-12-12, at the owner's direction, before any push): the original Stage B commit force-added about 512 MB of build output under `workspace/target`. The commits from Stage B onward were rebuilt without it. No other file, message, author or date changed. Records registered before the rewrite quote the old IDs:

| Old | New |
|---|---|
| `35ae5711` | `1d12617a` |
| `6a6bfa0e` | `5c620251` |
| `23496770` (only untracked the build output) | dropped |
| `278922c3` | `7bafc91b` |
| `2fd49299` | `0f37d13d` |
| `2219846b` | `b4e72858` |
| `b5d71cd8` | `7410dbcc` |

Receipts are under `receipts/`. Workbench registrations are metadata only (paths, sizes, client-computed SHA-256); no file is ingested. Record names, revisions and digests are in `manifests/library/GR04-DEV-REGISTRATION.json`.

Seeds: history `0x67040001`, tasks `0x67040002`, placebo `0x67040003`.
