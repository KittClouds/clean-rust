# REPRODUCIBILITY-ALLOWLIST-V01

Directive: `LEXICON-CHRYSALIS-V02` · Branch: `lexicon-chrysalis-v02-2026-12-05` · Date: 2026-12-05
Scope: `experiments/chrysalis-v02-20261205`

Status: **proposed**. The owner decides the tracking method for each class below. This pass changes no ignore rule, force-adds nothing, and pushes nothing. The lists are based on the file inventory taken on 2026-12-05.

## 0. How each class was assigned

- **Identifier scan.** Every file in this folder was searched for SID-shaped values, GUID-shaped values, the user-account name, user-profile paths and the key names that `receipts/sanitized/SANITIZATION-MANIFEST.json` removes. Files with any hit are excluded from tracking (section E). Their sanitised derivatives are in sections C and D.
- **Credential scan.** Every file was searched for `KAMMI_TOKEN`, `phoenix_native.token`, bearer, password, secret and api key strings. No file matched.
- **Ignored and untracked status** comes from `git ls-files` and `git ls-files --others --ignored --exclude-standard` run in this folder.

## A. Tracked now (20 files; no action)

- `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md`
- `ch00/negative-controls/chrysalis_negative_controls.rs`
- `manifest.json`, `manifest.json.kammi-request.json`
- `manifest-n1-fix.json`, `manifest-n1-fix.json.kammi-request.json`
- `manifest-n9-arena-fix.json`
- `manifest-n9-probe-rewind-disabled-failed.json`
- `receipts/library-register-attempt2.json` (conflict record; scanned clean)
- `v02/CHRYSALIS-ADMISSION-CONTROLS-V01.md`, `v02/CHRYSALIS-CHECKPOINT-RECEIPT-V01.md`, `v02/CHRYSALIS-MMAP-SAFETY-AUDIT-V01.md`, `v02/CHRYSALIS-MUTATION-OUTCOME-CONTRACT-V01.md`, `v02/CHRYSALIS-SHELL-CONTRACT-V01.md`, `v02/CHRYSALIS-V02-CLOSEOUT.md`, `v02/LIBRARY-REGISTRATION-V01.md`, `v02/N1-FIX-PASS-V01.md`, `v02/N9-ARENA-FIX-PASS-V01.md`, `v02/QUICKENING-ATLAS-V01.md`, `v02/TERMINAL-GATE-RECONCILIATION-V01.md`

## B. Propose to track now (untracked; identifier-free)

| Path | Reason | Proposed action |
|---|---|---|
| `manifest-n9-arena-fix.json.kammi-request.json` | Request sidecar for the N9 manifest. Matches the N1 pattern. | Add |
| `manifest-n9-probe-rewind-disabled-failed.json.kammi-request.json` | Request sidecar for the failed control manifest. | Add |
| `receipts/sanitized/SANITIZATION-MANIFEST.json` | Derivation record: source and derivative SHA-256, removed key names, redaction counts. No values. | Add |
| `v02/EVIDENCE-CORRECTIONS-V01.md` | Correction register for N2 to N8, with before and after hashes. | Add |
| `v02/GATE-MATRIX-AND-LEDGER-CURRENT-V01.md` | Current gate matrix, treatment changes and residual ledger. | Add |
| `v02/REPRODUCIBILITY-ALLOWLIST-V01.md` | This file. | Add |

## C. Owner review before tracking: sanitised JSON derivatives

These are identifier-free by scan, but each is still a full Library receipt: run metadata, artifact lists, source hashes and repo-relative paths. The directive excludes unrestricted receipt dumps, so none of them is proposed for tracking as a whole. The owner may select one or more.

- `receipts/sanitized/library-receipt-a001.sanitized.json`
- `receipts/sanitized/library-receipt-a001-recheck.sanitized.json`
- `receipts/sanitized/library-receipt-a002.sanitized.json`
- `receipts/sanitized/library-receipt-n1-fix.sanitized.json`
- `receipts/sanitized/library-receipt-n9-fix.sanitized.json`
- `receipts/sanitized/library-receipt-n9-probe-failed.sanitized.json`

## D. Ignored and identifier-free: tracking method is the owner's choice (N6)

These files are excluded by `.gitignore` line 13 (`*.log`) or line 69 (`*.txt`). They are not force-added in this pass. They are the evidence that the closeout's `receipts/` references point to.

Test, clippy and benchmark logs:
- `receipts/v02-test-all-features-debug.log`, `receipts/v02-test-all-features-release.log`, `receipts/v02-test-no-default-features-release.log`
- `receipts/v02-clippy-all-features.log`, `receipts/v02-clippy-no-default-features.log`
- `receipts/n1-fix-test-all-features-debug.log`, `receipts/n1-fix-test-all-features-release.log`, `receipts/n1-fix-test-no-default-features-release.log`
- `receipts/n1-fix-clippy-all-features.log`, `receipts/n1-fix-clippy-no-default-features.log`
- `receipts/n9-fix-test-all-features-debug.log`, `receipts/n9-fix-test-all-features-release.log`, `receipts/n9-fix-test-no-default-features-release.log`
- `receipts/n9-fix-clippy-all-features.log`, `receipts/n9-fix-clippy-no-default-features.log`
- `receipts/bench-v01-matched-trace.log`, `receipts/bench-v01-matched-trace-7run.log`, `receipts/bench-v02-matched-trace.log`, `receipts/bench-v02-matched-trace-7run.log`

Negative controls and the failed control:
- `receipts/v01-negative-controls-run-against-v02.log`
- `receipts/n9-probe-rewind-disabled-FAILED.log` (a proxy for the N9 defect. It is not the original pre-fix probe receipt. See `N9-ARENA-FIX-PASS-V01.md`, clarification.)

Source manifests (sha256 lists):
- `receipts/v02-source-manifest.sha256.txt` (current)
- `receipts/v02-source-manifest.sha256.superseded-a001.txt` (superseded; kept as history)
- `receipts/v02-n1-fix-source-manifest.sha256.txt`
- `receipts/v02-n9-arena-fix-source-manifest.sha256.txt`

Library register output that scanned clean:
- `receipts/library-register-attempt1-rejected-artifact-class.txt` (114 bytes; rejected attempt, kept as history)

Sanitised text derivatives (identifier-free by scan):
- `receipts/sanitized/ch00-v01-release-all-features.sanitized.log`
- `receipts/sanitized/library-doctor-n9.sanitized.txt`
- `receipts/sanitized/library-register-a002.sanitized.txt`
- `receipts/sanitized/library-register-n1-fix.sanitized.txt`
- `receipts/sanitized/library-register-n9-fix.sanitized.txt`
- `receipts/sanitized/library-register-n9-probe-failed.sanitized.txt`

## E. Never track: identifier-bearing originals and unrestricted receipt dumps

Keep these local and unchanged. Their hashes are recorded in the Library registrations and in `SANITIZATION-MANIFEST.json` (`source_sha256`).

- `receipts/library-receipt-a001.json`, `receipts/library-receipt-a001-recheck.json`, `receipts/library-receipt-a002.json`, `receipts/library-receipt-n1-fix.json`, `receipts/library-receipt-n9-fix.json`, `receipts/library-receipt-n9-probe-failed.json`. These are unrestricted Library receipt dumps. They carry principal SID, connection, session, installation and process evidence.
- `receipts/library-doctor-n9.txt`, `receipts/library-register-a002.txt`, `receipts/library-register-n1-fix.txt`, `receipts/library-register-n9-fix.txt`, `receipts/library-register-n9-probe-failed.txt`. Same content class as above.
- `ch00/receipts/v01-release-all-features.log`. Line 14 carries a user-profile path. The sanitised copy in section D is the one that may be tracked.

No credential was found in any file. No credential is to be added to any file.

## F. Checks the owner can repeat

- Each file's SHA-256 matches the `source_sha256` or `derivative_sha256` value in `receipts/sanitized/SANITIZATION-MANIFEST.json`.
- Each original's SHA-256 matches its `source_sha256` value. The originals were not modified.
- The identifier scan (section 0) finds no SID-shaped, GUID-shaped or user-account matches in any file in sections B, C, D or A.

## G. Consequence for a clean checkout (N6, residual RL-14)

Without the section D files, a clean checkout cannot resolve the closeout's `receipts/` references. Gate CH-G13 therefore cannot be reproduced from the repository alone. The options are:

1. Track the section D files with an explicit `git add -f` in a later commit. This needs no ignore-rule change, and it is an owner decision.
2. Keep them local and rely on the hashes in the manifests and the Library registrations. This is the current state.
3. Add scoped exceptions to `.gitignore` for this folder. This changes an ignore rule, which this pass does not do.

Recommendation: option 1 for section D, option 2 for section E.
