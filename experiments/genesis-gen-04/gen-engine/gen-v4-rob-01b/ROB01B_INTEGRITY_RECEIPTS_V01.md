# ROB-01B Integrity Receipts v01

## Freeze

`receipts/ROB01B-FREEZE-RECORD.json` records sha256 for the generator, verifier, analysis scripts, packets, labels, preregistration and manifest,
and the three frozen engine sources. The audit was run after the freeze with the same verifier file.

Post-freeze check: the audit verifier output (`raw/rob01b/verify_all.json`) was regenerated from the frozen code after the freeze record was written.

Disclosure of the pre-audit printouts: development calibration printouts included audit-split decisions (preregistration §11). The earlier
pre-fix verifier outputs were overwritten; only their effects are recorded (D1–D3, L1). They were not registered as separate superseded attempts.

## Defect controls

| Split | Result |
|---|---|
| development | 22 of 22 PASS |
| audit | 21 of 22 PASS; control 1 FAIL |

Control 1 (positive explicit same-identity binding): audit 12 of 15 correct. The three failures are the F8 out-of-vocabulary sentences
"is recorded as the same as". This failure withholds the conclusion that explicit binding generalises to unseen phrasings. It does not
withhold the conclusion for in-vocabulary binding (F5 renamed, F12 reversal, F12 binding are correct).

Control 5 (adjacent versions) and control 19 (correspondence destruction) PASS on both splits. Control 16 (document-ID substitution)
checked 151 audit and 149 dev decisions with 0 mismatches.

Limitation recorded by the audit: the F5 out-of-vocabulary sentence "is listed as an alias of" is masked on decision d0 by a
"was renamed to" sentence for the same pair. Control 1 therefore does not count it. This is a construction defect discovered
after the audit (see the findings). It is not corrected here.

## Native isolation (H8)

| File | sha256 |
|---|---|
| gen-engine-rob-01a/src/direct_runtime.rs | 6402b49c3faca09563e84106a903fe2e51770234b57714623357fa8c720c32b9 |
| gen-engine-rob-01a/src/pipeline.rs | f7a9a0bb081049cf32807582b7c022eecb53a286a009e7e95e3f99dee8d4b931 |
| gen-engine-rob-01a/src/bin/rob01a_export.rs | 6decb56bcd355c7c09643c3d07955f0d1f6a358acb2c252461c0ec809dbf18f4 |

The flight is offline. No engine was built, and no native output was compared, because no native route was used. The
golden verifier (7,120 checks) was not run because no native build was produced. H8 holds by construction, not by parity test.

## Historical reuse

`raw/rob01b/historical_notation.json`: 198 NOTATION observations (99 audit, 99 dev, same composition). The surface shortcut P commits SAME
on all 198: 96 correct, 70 on distinct identities (false SAME), and 32 with unresolved identity (unsupported SAME). Per split: audit
35 false SAME and 16 unsupported; dev the same counts. ROB-01A packets contain no identifier-specification passage (count 0), so the
grammar verifier cannot authorise any notation equivalence on this population.

## Retained attempts

- verify run 1 (pre-D1–D3): superseded, overwritten, effects recorded in preregistration §11.
- verify run 2 (post-D1–D3, dev only): superseded by the frozen audit run after the C1 construction change.
- frozen audit run: final.

## Non-claims

No natural-source claims. No native parity claim beyond the absence of native use. No ROB-01C execution.
