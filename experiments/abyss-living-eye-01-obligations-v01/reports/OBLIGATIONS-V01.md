# Living Eye I · the seven scientific obligations

Campaign `abyss-living-eye-01-obligations-v01`, successor to `abyss-living-eye-01-v01`. Owner GO 2026-12-14.
**Qualification: HOLD.** AI-only, not human reviewed, nothing promoted. The predecessor is unmodified
(`results/original-hashes-before.sha256` still verifies); fixes live in `corrected/`.

## Summary

| obligation | disposition |
|---|---|
| Arithmetic contract | **Failed as shipped.** Defect found and fixed. Delivered rankings unaffected. |
| Reload independence | **Failed as shipped.** Fixed; cold restart is now bit-identical. |
| Repair accounting | **Resolved.** The 76 are repairs where the answer stayed false. |
| Creative Eye fixtures | **Resolved.** The reconstruction used a different population; the original one is recovered exactly. |
| Independent real parity | **Done** for all six steps and three arms. |
| TQ4 correspondence | **Reconciled.** A valid bound exists for the native scorer but excludes nothing on this cohort. |
| Historical inheritance | **Done.** Archive verified and replayed (a006); Pass II and III run natively (a007, §8). |

## 1. Arithmetic contract

`grow_expansion` in `le01_contract.rs` computes `(b - bv) + (a - av)`, which is not TwoSum. The "exact-real
Shewchuk" reference drops low-order parts. The same lines are in AFE-01's `e2_optimized_exact.rs`.

| check (exact big-integer reference) | shipped | corrected |
|---|---|---|
| 10,380 real pairs: not correctly rounded | 9,682 | 0 |
| 10,380 real pairs: outside the ±2 ulp enclosure | 7,640 | 0 |
| retained intervals not containing the exact value (LE05, six steps) | 5,816 of 11,020 | 0 of 11,020 |
| delivered exact scores not correctly rounded (step 5) | 12 | 0 |
| constructed exact ties reported unequal (20,000) | 3,451 | 0 |
| constructed one-ulp differences misordered (20,000) | 4,341 | 0 |

Errors on the real data are at most 1.3e-15; the smallest top-5 boundary gap in steps 0–4 is 3.8e-3. All 18
step-arm rankings were correct in both builds. The defect invalidates the certificate claim, not the delivered
answers. With corrected arithmetic every other LE01–LE05 summary value is unchanged.

Outward rounding: the directional and norm-bound terms in `evaluate_interval` round outward after each
operation; with a correct `s0` no enclosure failed. These were checked by reading and by the exact audit, not
proved. **One contract gap remains:** step 3's edit allowance is computed from the requested `f32` delta, not
the change actually stored. It covers the two rows edited here (`results/independent-check.json`), but not in
general: with x = 1.0 and a requested delta of 9e-8 the stored change is 1.19e-7. A receipt must carry a bound
on the realised change.

## 2. Reload independence

The crate builds `serde_json` without `float_roundtrip`, so parsed floats can differ by several ulps.

| cold restart: one process per step, only the state file carried over | shipped | arithmetic fix only | arithmetic + `float_roundtrip` |
|---|---|---|---|
| records identical to the uninterrupted run | 7 of 18 | 7 of 18 | 18 of 18 |
| state reserialises byte-identically | 0 of 18 | 0 of 18 | 18 of 18 |
| deliveries and acquisition counts identical | 18 of 18 | 18 of 18 | 18 of 18 |

So the shipped retained state did depend on whether it had been reloaded. Answers and acquisitions did not.
The shipped test `reload_succeeded` compared only the generation number. No `static`, `thread_local` or
`serde(skip)` state exists in the crate. Sources (vectors, edges, query) are external inputs by design.
LE03's integer state is unaffected by float parsing.

## 3. Repair accounting

209 repairs = 80 answer changed (27 false→true, 53 true→false) + 53 stayed true + **76 stayed false**. The
code had no counter for the last case. The original Pass II table (459 = 300 changed + 159 unchanged) is a
complete partition because its "unchanged" includes both.

## 4. Creative Eye fixtures

The original Pass I population: `random.Random(20261213)` drawing, per system, required answers, transitions,
four probes, partial receipts. This order was first found by search, before the archive arrived, and the archive's
`abyss_living_eye_pass_i.py` confirms it. `scripts/creative_eye.py` reproduces every published statistic and the
check counts 14,400 / 194,880 / 15,360 with 0 mismatches against word enumeration.

**The LE04 compiler is correct on the original population.** Fed the 64 original systems
(`results/native-pass-i.json`), the shipped `compute_conflicts` matches the archive's own conflict sets on all 960
(64 systems × 3 receipt modes × 5 depths); all 9,623 witness words distinguish their pair; the 194,880 partition
and 15,360 probe-subset checks agree. Only LE04's fixtures and checks differed.

LE04 differs in five ways:

1. Required answers take three values, not two (mean conflicts at depth 0: 9.64 against 7.19).
2. **Its "partial" receipt is the successor's required answer, which can never add a conflict.** Equal
   receipts put the successor pair outside C₀, so C_d = C₀ for all d (0 of 12,800 systems add one). The regime
   is vacuous; the original used random binary receipts and added conflicts in 42 of 64 systems.
3. A different generator and draws.
4. No random probes, so no menu-coverage result.
5. The 203 partitions are enumerated and counted but used in no check; there is no word-enumeration oracle.

LE04's two analytical controls do match the original. Related population differences: Pass II numerics 221,184
interval checks against 884,736 and no ordered-rank checks against 18,432; Pass II structure n = 16 with 24
traces against n = 20 with 64; Pass III 1,152 tasks against 6,144 ordered comparisons. The original Passes II and III
have since been run through the Rust crate (§8).

## 5. Independent real parity

`scripts/check.py` rebuilds the six worlds from the admitted bundle, uses exact integer dot products and
shares no code with Rust. Rankings and underfill: 18 of 18 step-arm points; step 5 witness paths valid, 0
errors; exact scores as in §1. The shipped oracle and delivered lists also equal the exact ones at all six
steps. It was written after reading the Rust, so it is an independent implementation, not an independent author.

**Limit on what parity shows:** the top five is the same list at steps 0–4. The query, vector and edge
perturbations never changed an answer, and step 4's edge deletion left the eligible set at 26. Only step 5
(a different root) changes it.

## 6. TQ4 correspondence

Three different objects had been called "the TQ4 bound":

| object | status |
|---|---|
| native `phoenix-turboquant` scorer output | ships no bound; this is what LE05 left open |
| AFE-01 E3d2/E3d8 kernels (their own lookup tables over the same codes) | deterministic enclosures of q·x; rechecked here with exact arithmetic: 0 violations in 10,380 each, top-10 correct 12/12. Not a bound on the native scorer's number. |
| GF07 per-row bound on the native kernel (same scan code; only artifact storage differs) | run on this cohort: 0 violations in 10,380 |

The native bound is valid and useless here: median interval width 0.34 (maximum 0.43), so the median query
cannot exclude a single one of the 865 rows from its top 10. E3d8's median width is 0.19 and AFE-01 reports
15.4 % refinement. AFE-01's derivation was not re-proved; GF07's is "certified under stated numerical
assumptions", not hardware-certified. AFE-01's correctness tests used the defective reference; they still hold
under the exact one.

## 7. Historical inheritance

The archive arrived on 2026-12-14 (after attempts a001–a005, which record it as absent). It is 22,412 bytes with
SHA-256 `96d315406ee80c3c6ab3994efb27815c33bc6e91a8f00ecbe4a95208c9b4fa9f`, the identity pinned in the Library; all
11 manifest entries verify, and the eight source and result files and the Owner GO match the hashes pinned in the
notes. The four scripts were read, then each was run alone in a new directory with `python -I` (3.13.15, Windows).
All exit 0 and reproduce their recorded output; the only byte difference is CRLF line endings from Windows text
mode (`results/archive-replay.json`). The scripts use exact integers, so the defect in §1 does not touch them.

The GO asked for inherited controls to be reproduced in native exact integer arithmetic; §8 does that for
Passes II and III.

## 8. Original Pass II and III, natively

`scripts/export_pass_ii_iii.py` rebuilds both populations with the archive's own classes; it is accepted only
because re-running them reproduces every number in the archive's result files. `verify/src/fixtures.rs` then
drives the **shipped** crate over those events (integer paths, untouched by the fixes). Results:
`results/native-pass-ii-iii.json`.

**Pass II numerics** (294,912 intervals and 6,144 ordered answers per method; 0 wrong answers and 0 intervals
missing the exact value in every row):

| method | intervals differing from the original | exact refreshes, original → Rust |
|---|---|---|
| anchored | 0 | 33,478 → 33,478 |
| directional | 0 | 14,119 → 14,119 |
| rolling, updated in the original's order | 0 | 60,095 → 60,095 |
| rolling, in the order the shipped code uses | 21,073 (20,983 wider) | 60,095 → 60,101 |

`apply_receipt` and the LE02 study apply a row's edit before `step_rolling`, so the query-change term is
multiplied by a norm that already includes that edit. The bound stays sound and is looser than the original's
whenever a query change and an edit share a step.

**Pass II structure:** all tallies identical over 9,216 checks, 0 wrong answers, and each witness survives or
breaks on the same step as the original's.

**Pass III, shipped primitives with the original policy:** every figure of all eight family/arm rows is
identical, including 147,456 intervals, 6,144 ordered answers and 134,167 structural witness checks. No invalid
witness.

**Pass III, shipped `CoupledIntObserver`:** 6,144 of 6,144 answers correct, no invalid witness, no error. It
does **not** follow the original acquisition policy. The original refreshes the highest upper bound among all
unresolved or inexact rows; the observer targets the k-th winner or its strongest blocker.

| acquisitions, all four families | original | shipped observer |
|---|---|---|
| structural-first: structural / score | 6,818 / 10,526 | 6,818 / 7,448 |
| coupled: structural / score | 4,244 / 10,733 | 2,612 / 9,998 |

It acquires less in total, but not everywhere: coupled score acquisitions are higher than the original's in the
gate, sparse and ties families. The observer ranks the root node and the original does not, so the adapter gives
the root a reserved score dimension that keeps it last and drops it from delivered lists.

The a001 variant of Pass II was replayed in Python only.

## Corrections the predecessor's documents need

- "Exact-real Shewchuk" reference and "certified outward intervals": false as shipped (§1).
- "Serialized state reload succeeded": state was not preserved exactly (§2).
- H1: tested on a different population with a vacuous partial regime (§4).
- H7: the perturbations never changed the answer (§5).
- AFE-01's "exact Shewchuk oracle": same defect.
- Pass III acquisition counts from the shipped observer are not comparable with the original's: the policy differs (§8).
- The rolling bound as wired is looser than the original's (§8).

## Reproducing

`scripts/reproduce.sh` (Git Bash). Needs the admitted Wild Body bundle on this machine. Build targets and
dumps go to `D:/abyss-living-eye-01-obligations-*`.

**Overwritten artifacts (my error).** The a006 rebuild wrote the review packet over the V01 file that a005 had
registered (`b004139e…`), and reruns of `reproduce.sh` had replaced `results/reproduce.log` and the corrected
LE05 result. The LE05 file is restored byte for byte (`scripts/restore_le05.py`; only its timing field
differed). The a005 packet and log are not recoverable; the file named V01 is the a006 packet. Later packets get
new numbers, and `reproduce.sh` now keeps a copy of `results/` before it writes. Earlier records also list
source files as they were at the time; the report, `reproduce.sh` and `verify/src/main.rs` have changed since.
