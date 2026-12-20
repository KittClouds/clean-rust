# GR-02 · Experimental contract (A0, V01)

Prospective. Criteria become fixed at the terminal freeze.

## 1. Read this before the criteria

A finite version-space filter has several properties by mathematics. If it is implemented correctly:

- H2 (true hypothesis survives) and H3 (no unjustified singleton) **cannot fail**;
- H1 on the identifiable stratum is **100%**, so a 95% target cannot distinguish anything;
- H6 and H7 are conformance checks.

Those test the code, not an idea. The quantities this experiment can actually discover are:

1. how often an out-of-space meaning is **falsely published**, as a function of the number of qualification observations;
2. how many observations identification takes, and how many are redundant, under the passive sequence;
3. whether a published correspondence works through every GR-01 construction (mostly a test of GR-01's composition).

Results will be reported in that order of interest.

## 2. Population

16 candidate binary predicates; 32 unfamiliar lemmas; 64 worlds; 256 trials, each starting from an empty correspondence registry.

| Primary stratum | Trials | Construction of the stratum |
|---|---|---|
| Identifiable | 96 | A checker proves the sequence isolates the target |
| Initially indistinguishable | 48 | Half receive a later separating observation, half never can |
| Insufficient observations | 32 | Sequence stops with `|H| > 1` |
| Out-of-space target | 32 | Half eliminate everything; half mimic one in-space predicate on acquisition worlds |
| Inconsistent supervision | 24 | Same-key conflicting answers |
| Resource-limited | 24 | Prediction or total budget forced low |

The mimic half is split by qualification size (4, 8, 16 observations) and by how often the mimicked and true meanings differ in the world generator's distribution, which is declared. A false-publication rate is only meaningful relative to that distribution. There are only 16 mimic trials, split across three qualification sizes and the distribution conditions, so these results are **exploratory**: report raw counts with exact binomial intervals and draw no comparison the intervals do not support.

Strata are produced by the oracle and verified by an independent checker that does not call the learner. Development and terminal use different seeds, lemmas and worlds.

## 3. Transfer

For each correctly published lemma: unseen entities, unseen worlds, unseen construction combinations, negation, passive, quantification, `ASK` and `FIND`, and ambiguous recognition. No template is added and the construction snapshot digest and transducer source hash must be identical before and after. Lexical failure (wrong or no publication) and transduction failure are counted apart.

## 4. Baselines

- **B0, no acquisition.** The anchor stays unresolved.
- **B1, expression memorisation.** Stores observation key to status. It receives statuses only, never a program.
- **B2, first informative observation.** After it, picks the lowest predicate key among survivors.

**Limitation of the H5 comparison:** B1 never receives programs, so on program agreement for unseen expressions it scores zero by construction. Beating it on that measure shows nothing. B1 is compared on status prediction instead, split into seen and unseen keys. The informative comparison for acquisition quality is against B2.

## 5. Acceptance criteria

| H | Criterion | Nature |
|---|---|---|
| H1 | 100% on identifiable trials (the directive's 95% floor is implied) | conformance |
| H2 | zero incorrect eliminations | conformance |
| H3 | zero singletons in never-separable trials | conformance |
| H4 | every publication passes registry and integrity checks | conformance |
| H5 | at least 95% exact programs on supported unseen transfer, and status prediction above B1 on unseen keys | experimental |
| H6 | zero unauthorized changes | conformance |
| H7 | exact classification on deterministic failure fixtures | conformance |

Reported without a threshold: false identification and false publication on mimic trials; observation efficiency; B2's error rate.

## 6. Controls and ablations

| ID | Defect | Detected by |
|---|---|---|
| D01 | Target visible to generation | Permuting gold changes behaviour; API takes no gold |
| D02 | Eliminate a compatible hypothesis | Identifiable trial |
| D03 | Keep an incompatible one | Identifiable trial |
| D04 | UNKNOWN as REFUTED | Pair separable only by that difference |
| D05 | Collapse BOTH | Pair separable only by BOTH |
| D06 | Pick one of an indistinguishable set | Never-separable trial |
| D07 | Publish unqualified | Insufficient-qualification fixture |
| D08 | Eliminate on incomplete evaluation | Resource-limited trial |
| D09 | Learner writes evidence | World digest check and source check |
| D10 | Memorise instead of publish | Unseen-combination transfer |
| D11 | Publication alters an old mapping | Earlier-generation replay |
| D12 | Redundant observation counted as reduction | Repetition fixture |

Ablations: stop after one informative observation; skip qualification; return one survivor instead of the set; memorisation instead of publication.

## 7. Measurements and custody

As directive sections 14 and 21. P50 and P95 per stage; P99 only with at least 1000 samples. Freeze dependencies, registries, learner, generators, checker, scorer, baselines, criteria and populations in one manifest before the terminal run. A correction after exposure needs fresh trials. Failed runs are registered.
