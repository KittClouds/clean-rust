# GR-02 · Results (terminal run A001)

Disposition: **CHARACTERIZED**. Conformance criteria H1–H4, H6 and H7 pass. H5 passes its transfer clause; its status-prediction clause is not independently tested (see §3). GR-03 is therefore **not** started: its entry condition (qualified GR-02) is not met.

Frozen source manifest: `manifests/terminal/GR02-SOURCE-MANIFEST.sha256` (39 files, manifest SHA-256 `d2a9d2e88c428d42cff8aa5044b004f77604a65228ca00ed0269dd8f1a49ff8d`).
Terminal seed: `7973802794254361261`, drawn with `secrets.randbits(64)` after the manifest was written.
Terminal receipt: `receipts/terminal-a001/GR02-TERMINAL-RUN-A001.json`. Replay: `receipts/terminal-a001/GR02-TERMINAL-REPLAY-A001.json`; the two runs match on every field except timings (identical core digest `f8fda5ac…393ae1`).

## 1. Out-of-space results (reported first, exploratory)

These are the figures the contract asks for first. The mimic population has 16 trials, so every interval below is wide and the result is exploratory.

| Quantity | Raw count | Exact 95% Clopper–Pearson |
|---|---|---|
| Mimic trials identified as a single predicate (false identification) | 16 / 16 | [0.79, 1.00] |
| Mimic trials published (false publication) | 6 / 16 | [0.15, 0.65] |

Breakdown of false publication by qualification size and by the number of differing pairs (declared in the population):

| Qualification observations | Differing pairs = 2 | Differing pairs = 16 |
|---|---|---|
| 4 | 2 / 3 | 0 / 3 |
| 8 | 2 / 3 | 0 / 2 |
| 16 | 2 / 2 | 0 / 3 |

Reading: a mimic that differs on few pairs is published, because qualification rarely samples a differing pair. A mimic that differs on 16 of 48 pairs was refused in all 8 of its trials. Qualification size did not change this split at these sizes. A false-publication rate is meaningful only for this generator's distribution. Under a different distribution of differing pairs the rate would change.

Acquisition alone does not exclude out-of-space meanings: every mimic trial reached a single survivor. Only qualification does, and only sometimes.

## 2. Criteria

| ID | Criterion | Result | Verdict |
|---|---|---|---|
| H1 | 100% on identifiable trials | 96 / 96 (outcome and survivor correct) | pass |
| H2 | zero incorrect eliminations | 0 | pass |
| H3 | zero singletons in never-separable trials | 0 / 24 | pass |
| H4 | every publication passes registry and integrity checks | 136 attempts, 0 publish errors | pass |
| H5 | ≥95% exact programs on supported unseen transfer, and status prediction above B1 on unseen keys | transfer 600 / 600 cases; 120 / 120 eligible trials end to end; status clause not independently tested | partial |
| H6 | zero unauthorized changes | 256 / 256 unchanged world digests and transducer digest | pass |
| H7 | exact classification on deterministic failure fixtures | 16 / 16 fixture tests pass; 12 / 12 defects detected (C0 control passes) | pass |

H5's status clause: B1 has zero predictions on unseen keys by construction (it stores only observation keys it has already seen), so "above B1" holds trivially and tells us nothing. The learner's own status predictions on unseen keys were checked only on the qualification observations, and those observations were the publication check, so they are not an independent test. A held-out status test would need new worlds and was not part of the frozen population.

## 3. Outcome by stratum (terminal)

| Stratum | Correct / n | Outcomes observed |
|---|---|---|
| identifiable | 96 / 96 | IDENTIFIED 96 |
| indistinguishable, separable | 24 / 24 | IDENTIFIED 24 |
| indistinguishable, never separable | 24 / 24 | UNDERDETERMINED 24 |
| insufficient observations | 32 / 32 | UNDERDETERMINED 32 |
| out-of-space, exhaust | 16 / 16 | HYPOTHESIS_SPACE_EXHAUSTED 16 |
| out-of-space, mimic | 0 / 16 | IDENTIFIED 16 (false identification, §1) |
| inconsistent supervision | 24 / 24 | INCONSISTENT_OBSERVATIONS 24 |
| resource-limited | 24 / 24 | INCOMPLETE 24 |

The mimic row is "0 correct" by construction of the gold label: the correct outcome is exhaustion, and the learner identified a predicate instead. It is reported, not hidden.

## 4. Efficiency and cost

- Observations to the first singleton (identifiable trials, count including that observation): P50 3, P95 6.
- Redundant observations (identifiable trials): P50 2, P95 3.
- B2 (first informative observation, then lowest key): wrong on 179 of 224 answered trials. The informative comparison is against B2, not against B1.
- B0 never answers. B1 is correct on 1080 of 1104 seen observations; the 24 misses are the inconsistent trials, where it kept the first status of a conflicting key.
- Timing (per trial, milliseconds): acquisition P50 3.48, P95 7.12; qualification P50 0.26, P95 0.54; transfer P50 0.00, P95 0.62.
- Peak working set was not measured in this run. Timings come from one process on one machine and are not comparable across machines.

## 5. Ablations (computed from the terminal records)

- Skip qualification: every identified survivor would be published. That is 16 / 16 mimic publications (versus 6 / 16 with qualification). The effect on in-space trials was not separately recorded in this run.
- Return one survivor instead of the set: 56 trials ended UNDERDETERMINED. Taking the first survivor would be the correct predicate in 19 of 56 of them.
- Stop after one informative observation: this is B2 (§4).
- Memorisation instead of publication: B1 cannot transfer any correspondence. Transfer falls from 600 / 600 to 0 / 600 (the D10 defect run reproduces this).

## 6. Controls

Twelve injected defects (D01–D12) and one unpatched control (C0) were run with the source patched in place and then restored (`receipts/restoration-2026-12-08/`, `receipts/controls/GR02-DEFECT-INJECTION.json`). The control passes; all twelve defects are detected. D10 is detected by the runner rather than by a fixture, because no fixture covers transfer.

## 7. Development history and deviations

- Development runs on seed 101 were executed four times. Attempt 1 failed on an invalid source label (`BAD_SOURCE`) and produced no summary. Attempt 2 completed, and showed that the resource-limited stratum completed rather than stopping, because budget 1 was enough for one atomic evaluation. Attempt 3 is the 64-world rerun with the lemma pool; its summary is `receipts/development/DEV-101-PRE-BUDGET-FIX.txt`. The budget was then set to 0, and attempt 4 is `receipts/development/DEV-101-POST-BUDGET-FIX.txt`. Terminal results were not used to choose any setting.
- Population: 256 trials, 20 registered predicates (16 in space, 4 out of space), 48 pairs. The contract text states 16 candidate predicates, 32 lemmas, 64 worlds, 256 trials. Those are the values used: 32 lemmas (trial `i` uses lemma `i mod 32`) and 64 worlds, split 32 for acquisition and 32 for qualification. The split is my choice; the contract does not state it.
- The four extra registered predicates have no role map, which is how the out-of-space meanings are represented.
- Transfer cases are five templates over the learned predicate (passive, negation, quantifier, ASK, FIND). They test composition with the frozen GR-01 constructions, not discovery of new constructions.
- Correct filtering (the qualification and the within-space survival check) is a correctness requirement. It is not presented as an empirical discovery.

## 8. Custody

No credentials, tokens or machine identity fields appear in any receipt. Receipts hold ids, outcomes, hashes and counts. They do not hold sentence text.
