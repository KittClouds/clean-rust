# GR-00 · Terminal readiness, V05 (2026-12-08)

**Verdict: `GR00_SISA_K0_HOLD`.** No terminal seed was drawn, no terminal population was generated or run, and no benchmark was run.

## R3 reference

Zip `GR00-ChatGPT-Reference-R3.zip`, SHA-256 `5534e81980ed9d516a84d9f8b3172ad3b7f7d0e100e922d6ee0ca1b2bb1f19d2` (computed here; none was stated), identical to the supplied folder. 15 of 15 receipt hashes match; its 25 tests pass. The only code change from R2 is typed domain-member ordering, which is owner decision B1.

## What now agrees

| Check | Result |
|---|---|
| Seven development fixtures, Rust (A) / v03 (B) / R3 (C) | byte-identical, before and after the fixes below (`receipts/GR00-THREEWAY-R3-A001.json`, `-A002.json`) |
| 18 targeted probes | agree |
| 5,856 mutants | A = B; 34 A-C code differences on multi-fault inputs, allowed by decision B4 |
| Dev-seed harness run 3: 10,000 valid, 2,000 invalid, 2,000 pairs, 60 format files | all expected results met; one differential, finding 1 below |
| Rust tests, clippy, fmt | 121 pass, clean |

## Defects found here and fixed (A and B)

Earlier comparisons never exercised declaration errors.

1. A wrong-kind or colon-less domain member aborted the file as a format error. Packet 6.3: `RegistryRejected:MEMBER_TYPE`.
2. Bad member literals reported `BAD_MEMBER`, which is not in packet 12.8. Packet 1.2: `BAD_LITERAL` or `BAD_UTF8`.
3. Bad entity members reported `UNKNOWN_ENTITY`. Packet 2.1: identifier errors.
4. `STATE` accepted an invalid context name. Packet 2.1.
5. A duplicate fixture identifier was accepted. Amendment 04: format error.

Probe receipts: `receipts/GR00-DECLARATION-PROBES-A001.json` (before), `-A002.json`, `-A003.json` (after).

## Open: owner decision

| # | Case | A and B | C (R3) | Packet |
|---|---|---|---|---|
| 1 | Line reported for conflicting definition, duplicate role, duplicate member, wrong member kind | the declaration | `PUBLISH` | 6.2 says duplicate role is raised at publication; silent on the others |
| 2 | Malformed identifier in `ENTITY`, `CONCEPT`, `PREDICATE`, role, `DOMAIN` | `RegistryRejected:BAD_IDENTIFIER` | `InvalidExpression:BAD_IDENTIFIER` | 2.1 supports C; 12.8 also lists the A form |
| 3 | Predicate version `01` | format error | `InvalidExpression:BAD_IDENTIFIER` | unclear |
| 4 | Malformed query identifier | accepted | `InvalidExpression:BAD_IDENTIFIER` | 2.1 does not list query identifiers |
| 5 | Malformed fixture identifier | accepted | format error | 2.1 lists it; outcome unstated |

**Recommendation:** adopt R3's behaviour for all five and change A and B. No new reference revision would be needed. These choices would then come from comparing with C rather than from the packet alone.

## After the decision

Apply it; rerun the regressions, probes and defect injection (not rerun since today's source changes); lock sources; commit the generator; draw the terminal seed; run once; then benchmarks.

The terminal harness (`scripts/terminal/`) is built and exercised on dev seeds only. Its oracle predicts statuses, step counts, FIND classes, snapshots and error codes, not identity digests. Dev-run results are in `receipts/terminal-harness-dev/`; run 1 failed on an oracle error (terms were charged steps, against the step-accounting decision).

## Residuals carried

Completeness-matrix rows still partial for representational reasons (field names, no separate unvalidated type, no role registry) were not treated as blockers by V04 and have no explicit owner ruling.

All review is `ai_only`.
