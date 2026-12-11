# EVIDENCE-CORRECTIONS-V01

Directive: `LEXICON-CHRYSALIS-V02` · Branch: `lexicon-chrysalis-v02-2026-12-05` · Date: 2026-12-05
Source of the corrections: `TERMINAL-GATE-RECONCILIATION-V01.md` section 9 (findings N2 to N8) and section 12 (recommended corrections 1 to 6).
Owner decision applied: documentation-only corrections. Historical records are preserved, and resolved findings are not reopened.

## Rules applied

- A correction changes a live statement in place and carries a dated **Correction** note at that place. The wording it replaced is recorded verbatim in section 2 below, so nothing is lost.
- Historical records are not rewritten. These are the reconciliation (sections 1 to 15), the N1 and N9 fix-pass documents and `LIBRARY-REGISTRATION-V01.md`. Where they conflict with the current state, the current gate matrix and this register govern.
- Original logs and identifier-bearing evidence are left as they are. Sanitised derivatives were made separately, in `receipts/sanitized/` (section 4).
- `.gitignore` is not changed. Nothing is pushed.

## 1. Correction table

| ID | Finding | Target file | Before SHA-256 (HEAD) | After SHA-256 (working) | Status |
|---|---|---|---|---|---|
| N2 | Differential suite has 5 seeds per container type, not 6 | `v02/CHRYSALIS-SHELL-CONTRACT-V01.md` | `bce729315b66d62b9bc70dd6ca14be05d9e149c5c2dd8669175617abf955574e` | `a3e3bcb78cdd53801cdcfc13bb954915b366a4745d2b91e4cdc365844c7e6b2d` | Applied: S9 row |
| N3 | Buffer memory ratio: "about 4x" is run 0 only | `v02/QUICKENING-ATLAS-V01.md` | `4de8c14da4998a879033aa6f0354c32162c0a09fa4872f93b47c4299779efa32` | `a40b948bf54a1bf19484022dbb644189a471a97b3f5c900d83d5c6c9143f20cc` | Applied: section 3 bullet, with a Correction note |
| N4 | `len` scenario: 500 random inserts leave about 315 pending entries | `v02/QUICKENING-ATLAS-V01.md` (same file as N3) | (as N3) | (as N3) | Applied: section 2 row |
| N5 | V01 benchmark scratch copy is not byte-identical to `aeb19021` | `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md` | `070ad26b13a9f6702d015b3808bb6898398b58fc63e838760bd377a8b5c5b598` | `f9e1be4d443df49a919be50c6edad177cb590100c8e9e3b5aaec8600fbf690e3` | Applied: section 1 row 12 and a note under the table |
| N7 | F10: only a single-thread witness exists | `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md` (same file as N5) | (as N5) | (as N5) | Applied: F10 row |
| N6 | Evidence not in version control (`.gitignore` lines 13 and 69) | none | not applicable | not applicable | Recorded, no edit. Owner decides the tracking method (see the reproducibility allowlist) |
| N8 | Shell S1 cites `rollback_tests` (5 tests) and omits the bulk path | none | not applicable | not applicable | Already resolved by the N1 fix pass. S1 now cites `rollback_tests` (7) and `arena_failure_tests` (18). Not reopened |

The N3 and N4 rows share one file. The N5 and N7 rows share one file. The file-level hashes are shown for each. The before hash is the committed HEAD copy. Before this pass, the working copy of each file matched HEAD, so it is the same value.

## 2. Verbatim before and after text

### N2: `v02/CHRYSALIS-SHELL-CONTRACT-V01.md`, S9 row

Before: `` `v02_differential` (6 seeds, 3000 steps each) ``

After: `` `v02_differential` (5 seeds per container type, 3,000 steps each, 10 runs in total; corrected from "6 seeds", finding N2) ``

Basis: `tests/v02_differential.rs` runs `for seed in [1, 7, 42, 0xDEAD_BEEF, 0x1234_5678_9ABC_DEF0]` for set and `[3, 11, 99, 0xCAFE_F00D, 0x0BAD_C0DE_0000_0001]` for map, each for 3,000 steps.

### N4: `v02/QUICKENING-ATLAS-V01.md`, section 2 `len` row

Before: `len: 200 calls on a 100k base with 500 pending`

After: `len: 200 calls on a 100k base after 500 random inserts (about 315 pending entries; the original text said "500 pending", corrected per finding N4)`

Basis: `examples/bench_trace.rs` inserts `500` keys drawn from a 500-key range after a 100k base and a rebuild. The V02 buffer median is 315 entries (`receipts/bench-v02-matched-trace-7run.log`, `len` scenario, runs 0 to 6: 305, 323, 313, 316, 312, 315, 322).

### N3: `v02/QUICKENING-ATLAS-V01.md`, section 3 bullet

Before: `The buffer memory saving (about 4×) is larger than the time saving.`

After: `The buffer memory saving (3.4× as the ratio of seven-run medians; run 0 alone gives 3.9×) is larger than the time saving.` followed by a Correction N3 note giving 424,256 / 123,952 = 3.42, the paired per-run range (0.08× to 4.2×, median 3.31×), and the reason the end-of-run snapshot varies.

Basis: `receipts/bench-v01-matched-trace-7run.log` and `receipts/bench-v02-matched-trace-7run.log`, `mixed` scenario, `buffer_bytes` per run. V01 medians 424,256; V02 medians 123,952. Run 0 gives 424,256 / 108,744 = 3.90.

The two summaries are both reported because they differ. The reconciliation's 3.42 is the ratio of medians. The paired median, 3.31, is a different statistic and is not used as the headline.

### N5: `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md`, section 1 row 12, and a note under the table

Before: `| Pristine export used for baseline | `git archive aeb19021 rust/incremental-fst` (outside the repo) |`

After: the same row, followed by: `The benchmark copy is not byte-identical to this export; see Correction N5 below the table.` A Correction N5 note sits below the table. It says the V01 scratch copy differs from `aeb19021` in `src/set/arena.rs` and `src/map/arena.rs` (an appended `#[cfg(test)]` layout-size module in each), that release examples do not compile those modules, and that an earlier CRLF-tolerant match claim was wrong.

### N7: `ch00/CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md`, F10 row

Before: `Code inspection; deadlock test not yet written`

After: `Code inspection; deadlock test not yet written. Correction N7 (2026-12-05): `live_stream_does_not_block_writers` now exists as a single-thread witness with a timeout. F10 is resolved for that case only; no concurrent-writer evidence exists (RL-06)`

## 3. Items recorded without an edit

- **N6.** `.gitignore` line 13 (`*.log`) and line 69 (`*.txt`) exclude the test, clippy, benchmark and negative-control logs, the source-manifest receipts, and the Library register outputs. A clean checkout cannot resolve the closeout's `receipts/` references. The rule is not changed here. The reproducibility allowlist sets out the options for the owner.
- **N8.** Already resolved by the N1 fix pass (`N1-FIX-PASS-V01.md`, reconciliation section 14). The shell contract S1 row cites `rollback_tests` (7) and `arena_failure_tests` (18). It is not reopened.

## 4. Sanitised derivatives of identifier-bearing evidence

The originals are unchanged. Their hashes were checked before and after the derivatives were written (`originals_unchanged: true`). The derivatives are in `receipts/sanitized/`, with the manifest `receipts/sanitized/SANITIZATION-MANIFEST.json`.

Removed in every derivative: `principal`, `principal_sid`, `connection_id`, `session_id`, `installation_id`, `process_chain`, `process_id`, `pid`, `parent_pid`, `immediate_process`, `image_sha256`, `app_build_fingerprint`, `process_created_filetime`, `executable_name`, `identity_sha256` (a digest of the identity block), `agent_id` and `authenticated_identity`. Redacted in strings: user-profile paths, the user-account name, SID-shaped and GUID-shaped values.

Retained: run keys, statuses, artifact keys, content and evidence hashes, operation, schema, graph revision, the `attribution_basis`, `confidence`, `observed_app` and `rules_version` fields, and the source hashes.

| Source | Source SHA-256 | Derivative | Derivative SHA-256 | Removed key names | String redactions |
|---|---|---|---|---|---|
| `receipts/library-receipt-a001.json` | `50fcbccdcef84699dd34be6b98a2f43f0f53f636dd2d8bc3727fc097c1d3f29e` | `receipts/sanitized/library-receipt-a001.sanitized.json` | `220a98f7949226c5a78009c6abd5f4c24eea3e1fdedf07c349a50b1d1d9956d6` | app_build_fingerprint, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-receipt-a001-recheck.json` | `ec0e2222bb186d0ca6f02ea71a9824a0770a0245c1159774a5fda828bbe97ef7` | `receipts/sanitized/library-receipt-a001-recheck.sanitized.json` | `ca8b0870a710c3f619707ba57f83513fcea80dc3675eb4c8c46ae600c542f834` | app_build_fingerprint, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-receipt-a002.json` | `28620e5cefde3cc81234ee6a83baace7cd708137abc9b9fd11cd8f7f675a5403` | `receipts/sanitized/library-receipt-a002.sanitized.json` | `02c93b3f81c9011104a0991ccddab2aee117fa503ccda82bc2948f695a3b57d8` | app_build_fingerprint, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-receipt-n1-fix.json` | `e396acc75e76d72f8b010dace2dbd3c14bd71de9c82df38021fc71f4cc948f07` | `receipts/sanitized/library-receipt-n1-fix.sanitized.json` | `e81c486dbe8470a2e3110feff5a4b081bb078c291fd8690af74a8a0c00898435` | app_build_fingerprint, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-receipt-n9-fix.json` | `afcd2a0a47354fba7ddf8bb45afda2d5e5b8c56793e9a0471cf0fc3b6759db4c` | `receipts/sanitized/library-receipt-n9-fix.sanitized.json` | `9f2f765f3bb7b5014d2a6eb76a93f8d3f38158e8bec15b93b0cc020ab9491bb5` | app_build_fingerprint, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-receipt-n9-probe-failed.json` | `cf19aa90cc88b784ea7a3da79999a2d029cc257b7a82ab7405c6dcafff055347` | `receipts/sanitized/library-receipt-n9-probe-failed.sanitized.json` | `4d183f17ece063d5ec7788e17ae04ed1770e162900bdb6942b62a3c4178387a2` | app_build_fingerprint, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-register-a002.txt` | `da096e1607daed713ab9c87dfb71c63c7563607326e57dcca51c574ac7eebe01` | `receipts/sanitized/library-register-a002.sanitized.txt` | `61c290bc6e65cadc1174cc4ba5fcb72b7cc7f9f6842e8526b246ba148091f633` | app_build_fingerprint, authenticated_identity, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-register-n1-fix.txt` | `d76e59e0bbd6fe334af970d365a97402b0609521decc94f4bcb08b0150064ab6` | `receipts/sanitized/library-register-n1-fix.sanitized.txt` | `e325aa3c02d6abd7befe871a26b4f321e2c88b2d70d913793a61a91cc505fdb2` | app_build_fingerprint, authenticated_identity, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-register-n9-fix.txt` | `50f59f0fba65ce436873808692682a6d5d72626a6c05355e61fb0678c6dc744e` | `receipts/sanitized/library-register-n9-fix.sanitized.txt` | `a9ecd916d8a6755842f1e89f83bbee1870ffec5849ae1340b3017b268416226f` | app_build_fingerprint, authenticated_identity, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-register-n9-probe-failed.txt` | `fe98c3abd8707e3f44d161907ac298bc6a56f9addb47f6ef136c6d0db01ed226` | `receipts/sanitized/library-register-n9-probe-failed.sanitized.txt` | `b8ad6b6f9ba249b17e1eabd7431807b9bfdb4c36478195d7f2202a81c3ccd8dd` | app_build_fingerprint, authenticated_identity, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal, principal_sid, process_chain, process_id, session_id | none |
| `receipts/library-doctor-n9.txt` | `b9177041f9d1fe4238fd39d8140f2c308fd4abb29fea2056e2eac97c52ff12f4` | `receipts/sanitized/library-doctor-n9.sanitized.txt` | `0667d8568efeeca8d3ed1b980038179e122ae8fb5cfe84358822ab396f07eb0b` | agent_id, app_build_fingerprint, connection_id, identity_sha256, image_sha256, immediate_process, installation_id, principal_sid, process_chain, process_id, session_id | none |
| `ch00/receipts/v01-release-all-features.log` | `1933907f6dd9971e267443b283b35fe9a0c57acb363ecd8845740a926017e1a1` | `receipts/sanitized/ch00-v01-release-all-features.sanitized.log` | `bcfe2f615196c4aea3cc7412a4186ba13383052996857fb17464f5237477af94` | none (text log) | scratch_path x1 |

## 5. Checks performed

- Originals hashed before and after the derivatives were written. All unchanged.
- Derivative folder scanned for SID-shaped and GUID-shaped values, the user-account name, user-profile paths and the removed key names. Only `SANITIZATION-MANIFEST.json` matches, and only because it lists the removed key names. No values match.
- Every derivative keeps the same run keys and artifact keys as its original (`run_keys_retained` and `artifact_keys_retained` are `true`). Content and evidence hashes are retained. The only hashes lost are the `identity_sha256` values, which are counted in the manifest as `removed_identity_hashes`.
- The originals that still carry identifiers are listed in the allowlist as excluded. They are not to be tracked.

## 6. Clarifications without a finding ID (2026-12-05)

Three documents received a dated clarification. These are not findings and were not part of N2 to N8. They apply the owner's directive to keep arena length and allocated capacity distinct, and to label the rewind-disabled run as a proxy. Nothing in the record above was rewritten.

| File | Change | HEAD SHA-256 | Working SHA-256 |
|---|---|---|---|
| `v02/CHRYSALIS-MUTATION-OUTCOME-CONTRACT-V01.md` | Note under the outcome table (RL-24) | `5d84146d53d9ce8f770e2d2eb1c47c4bfc001320b57cfc200c4959344c73dc0d` | `395168bab9c42f4104dfb32a11c9a19cbce569b46d1cdd2a746fce4c2e3a73a5` |
| `v02/N9-ARENA-FIX-PASS-V01.md` | Append-only clarification: proxy, capacity, no performance claim | `b3f99c035c0ad6d6af7ade3ecddf73ef26978049fd53fe85f8b0d925b453e24a` | `f88d413d96ff25fe5ecc840579f8bef4cff5d2f1a534e034d899e1a653002368` |
| `v02/TERMINAL-GATE-RECONCILIATION-V01.md` | Append-only section 16 | `1326fe7c66313a2e869389d00c1503fea45ae1db13e09e6193ad2729d415341e` | `61456356688e5714578b0e96eea35545e785432b428670566577259f5f1fb618` |

The mutation contract's outcome table is unchanged. The note sits after the paragraph that follows it. The gate matrix (`v02/GATE-MATRIX-AND-LEDGER-CURRENT-V01.md`) carries the full before and after table for every changed document.
