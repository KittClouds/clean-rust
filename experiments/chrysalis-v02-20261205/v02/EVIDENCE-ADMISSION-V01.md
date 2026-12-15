# EVIDENCE-ADMISSION-V01

Directive: `LEXICON-CHRYSALIS-V02` · Branch: `lexicon-chrysalis-v02-2026-12-05` · Date: 2026-12-05

Authority: owner GO, 2026-12-05, reproducibility evidence retention. Documentation reconciliation accepted at `65be0632`. Disposition `CHRYSALIS_PARTIAL` retained.

Nature of this record: documentary provenance for the existing research campaign `lexicon-chrysalis-v02`. It is not a computational experiment, and nothing in this pass was registered in the Library.

## 1. Method

- Each of the 32 ignored, identifier-free candidates was inspected: size, lines, SHA-256, test and summary lines, and an identifier and credential scan.
- Each admitted file's SHA-256 was matched against its applicable record. The records are the local Library receipt artifact lists (`receipts/library-receipt-*.json`, not tracked), the source manifests and the sanitisation manifest. A file with no record is self-recorded here.
- Admission used explicit paths with `git add -f`. No wildcard, recursive or blanket admission was used.
- Identifier scan of every admitted file: no SID-shaped value, no GUID-shaped value, no account name, no user-profile path, no credential pattern. Workspace paths of the form `C:\code land\clean-rust\...` appear in some admitted logs. They carry no account name and are retained, because the logs cannot be altered.

## 2. Admitted evidence (27 files)

| # | Path | Bytes | SHA-256 | Applicable record | Role |
|---|---|---|---|---|---|
| 1 | `receipts/v02-test-all-features-debug.log` | 3854 | `d9dcb85d8364f003e8ee51f691d879ae1ebf61e5da65adb5b0e1ec54ed410d74` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | V02 debug test, all features, overflow checks on (closeout receipt) |
| 2 | `receipts/v02-test-all-features-release.log` | 3768 | `70a0080f579835a013bfdf348ad6befae878ec9484f153409410c22a3e75cd42` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | V02 release test, all features (closeout receipt) |
| 3 | `receipts/v02-test-no-default-features-release.log` | 3426 | `cc9f25b6fd4623ec3478eecd3f1508436960d0666ca947e2992f8eda8b449d05` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | V02 release test, no default features (closeout receipt) |
| 4 | `receipts/v02-clippy-all-features.log` | 152 | `c7392da6a4b5525f6874c25af96e08e25b51a4249d8b12bb9edb6833094071b3` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | V02 clippy, all features, -D warnings |
| 5 | `receipts/v02-clippy-no-default-features.log` | 152 | `918171796f983224cde918a619c1a03e7a6128f5358af88f0167d0b33f24891b` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | V02 clippy, no default features, -D warnings |
| 6 | `receipts/n1-fix-test-all-features-debug.log` | 4014 | `90a896eecb323e81c834e39c96a08a0f0af7b8ee9537836b49d649ca04bf2af2` | `library-receipt-n1-fix.json` | N1 fix pass, debug test, all features |
| 7 | `receipts/n1-fix-test-all-features-release.log` | 4011 | `9be69bf351c55c47f677b7552103392c4fc65ba37b45b6c5e6c1eed413f97700` | `library-receipt-n1-fix.json` | N1 fix pass, release test, all features |
| 8 | `receipts/n1-fix-test-no-default-features-release.log` | 3586 | `77a360b17338ee03b36e6bbcfa15e604893bfb040f9bffc1c3f9586679dcb76d` | `library-receipt-n1-fix.json` | N1 fix pass, release test, no default features |
| 9 | `receipts/n1-fix-clippy-all-features.log` | 145 | `c7d43ac8115a6dfdc57b107d5255397b9bdafa41e4e2f93858a0029a9c088e9b` | `library-receipt-n1-fix.json` | N1 fix pass, clippy, all features |
| 10 | `receipts/n1-fix-clippy-no-default-features.log` | 145 | `f787e35cc9fcb8037586a3a8c4a37f5f4ddf1e65096b93b5c517e372ca947b53` | `library-receipt-n1-fix.json` | N1 fix pass, clippy, no default features |
| 11 | `receipts/n9-fix-test-all-features-debug.log` | 5463 | `4b2ae51efea771b349c63703f75f551d56105e28556bd3edf51f9cfeb5342678` | `library-receipt-n9-fix.json` | N9 fix pass, debug test, all features (overflow checks on) |
| 12 | `receipts/n9-fix-test-all-features-release.log` | 5543 | `fbce90ed370f5aa430779458a0bd64398cc8f14883f3e4d92bed8e605cab2078` | `library-receipt-n9-fix.json` | N9 fix pass, release test, all features |
| 13 | `receipts/n9-fix-test-no-default-features-release.log` | 5118 | `28d7f1edde47813e7210ab8fe1634910e9b19273aea3463ea617a942d5485afe` | `library-receipt-n9-fix.json` | N9 fix pass, release test, no default features |
| 14 | `receipts/n9-fix-clippy-all-features.log` | 145 | `d9edd0387f777a13e2b67cc6d8cbffe81fce92e05a6cf2eb7c2c1cea83eda8ad` | `library-receipt-n9-fix.json` | N9 fix pass, clippy, all features |
| 15 | `receipts/n9-fix-clippy-no-default-features.log` | 145 | `7fa6cd04a979ec0c88bb9b4f1e32ea733863ec5ce53ade90490491a362669f12` | `library-receipt-n9-fix.json` | N9 fix pass, clippy, no default features |
| 16 | `receipts/bench-v01-matched-trace.log` | 1748 | `81f7b4296ab5aec2f279ef3169393a391b15349647e07d1399dfd4ca58ca36a2` | none (self-recorded here) | Matched-trace benchmark, V01, single run (historical; superseded for claims by the 7-run log) |
| 17 | `receipts/bench-v01-matched-trace-7run.log` | 4083 | `c6319489a27f25a118739e6a19212c928ededff5902d5d88a4a093c76ab1ffbe` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | Matched-trace benchmark, V01, 7 runs per scenario (basis of atlas section 2 and 3) |
| 18 | `receipts/bench-v02-matched-trace.log` | 1686 | `be567f531459c9cb2d56beb4826237ae683a80b7ebc169884a33b291c53e8286` | none (self-recorded here) | Matched-trace benchmark, V02, single run (historical; superseded for claims by the 7-run log) |
| 19 | `receipts/bench-v02-matched-trace-7run.log` | 3932 | `f775fc66298c8e93d6b791ef42d52a9f51847b1cd6af73282838d1c2f1a6883e` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | Matched-trace benchmark, V02, 7 runs per scenario (basis of atlas section 2 and 3) |
| 20 | `receipts/v01-negative-controls-run-against-v02.log` | 1156 | `de9604e823420fc7ff194d66be9fe73a6e887907abd9fea10c798986022234a4` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json`, `library-receipt-a002.json` | V01 negative controls run against V02 (NC1 and NC2 reproduce; NC3 and NC4 fail as expected) |
| 21 | `receipts/n9-probe-rewind-disabled-FAILED.log` | 8926 | `06180d9a22bc00223cf811db15efa93ae285b9dd87114b508115113e6c5f78c4` | `library-receipt-n9-probe-failed.json` | Failed control: rewind disabled on post-fix code. Proxy for the N9 defect, not the original pre-fix receipt |
| 22 | `receipts/v02-source-manifest.sha256.txt` | 2369 | `90fa4850ee9c1247166a9c7e485db39af7d53b220fa9b41fa87a04c454e2c215` | `library-receipt-a002.json` | Current 22-entry V02 source manifest (N1 and N9 fixes are superseding identities; see below) |
| 23 | `receipts/v02-source-manifest.sha256.superseded-a001.txt` | 2271 | `861cfdbf1865f855466af689a01ef6aaa785d86270e8a68f3789519ab1958164` | `library-receipt-a001-recheck.json`, `library-receipt-a001.json` | Superseded 21-entry source manifest, kept as history |
| 24 | `receipts/v02-n1-fix-source-manifest.sha256.txt` | 2349 | `25b935365835b5bdb74913adf9bfc5160d5c62a583a7d8600220436d9c81bf45` | `library-receipt-n1-fix.json` | Source manifest at the N1 fix pass |
| 25 | `receipts/v02-n9-arena-fix-source-manifest.sha256.txt` | 2463 | `065a3d35ed2952ffc0d390a968814d32b6c6d35b86226670d965e9f7b45bf431` | `library-receipt-n9-fix.json` | Source manifest at the N9 fix pass |
| 26 | `receipts/library-register-attempt1-rejected-artifact-class.txt` | 114 | `72a0d63b42ba1c4eb24ac8938b3ee547f49e5ddd2fb61c03c40f578e443d5d66` | none (self-recorded here) | Rejected Library registration attempt (invalid artifact class), kept as history |
| 27 | `receipts/sanitized/ch00-v01-release-all-features.sanitized.log` | 2120 | `bcfe2f615196c4aea3cc7412a4186ba13383052996857fb17464f5237477af94` | `SANITIZATION-MANIFEST.json` | Sanitised derivative of the V01 baseline release test log (user-profile path replaced); original not tracked |

## 3. Excluded candidates (5 of 32)

| Path | SHA-256 | Reason for exclusion |
|---|---|---|
| `receipts/sanitized/library-doctor-n9.sanitized.txt` | `0667d8568efeeca8d3ed1b980038179e122ae8fb5cfe84358822ab396f07eb0b` | Access-check output of the Library doctor command, not evidence for a scientific claim; residual identity fields remain (observed_app, permitted_scopes, authority) |
| `receipts/sanitized/library-register-a002.sanitized.txt` | `61c290bc6e65cadc1174cc4ba5fcb72b7cc7f9f6842e8526b246ba148091f633` | Full Library write-response body; same content class as the six sanitised JSON receipts that stay local; carries request identifiers |
| `receipts/sanitized/library-register-n1-fix.sanitized.txt` | `e325aa3c02d6abd7befe871a26b4f321e2c88b2d70d913793a61a91cc505fdb2` | Full Library write-response body; same content class as the six sanitised JSON receipts that stay local; carries request identifiers |
| `receipts/sanitized/library-register-n9-fix.sanitized.txt` | `a9ecd916d8a6755842f1e89f83bbee1870ffec5849ae1340b3017b268416226f` | Full Library write-response body; same content class as the six sanitised JSON receipts that stay local; carries request identifiers |
| `receipts/sanitized/library-register-n9-probe-failed.sanitized.txt` | `b8ad6b6f9ba249b17e1eabd7431807b9bfdb4c36478195d7f2202a81c3ccd8dd` | Full Library write-response body; same content class as the six sanitised JSON receipts that stay local; carries request identifiers |

## 4. Full sanitised Library receipts kept local (not tracked)

These are the owner's six full sanitised Library JSON receipts. Each is identifier-free by scan, but each remains a full receipt dump. They are kept untracked, with hashes in the sanitisation manifest.

| Path | SHA-256 |
|---|---|
| `receipts/sanitized/library-receipt-a001.sanitized.json` | `220a98f7949226c5a78009c6abd5f4c24eea3e1fdedf07c349a50b1d1d9956d6` |
| `receipts/sanitized/library-receipt-a001-recheck.sanitized.json` | `ca8b0870a710c3f619707ba57f83513fcea80dc3675eb4c8c46ae600c542f834` |
| `receipts/sanitized/library-receipt-a002.sanitized.json` | `02c93b3f81c9011104a0991ccddab2aee117fa503ccda82bc2948f695a3b57d8` |
| `receipts/sanitized/library-receipt-n1-fix.sanitized.json` | `e81c486dbe8470a2e3110feff5a4b081bb078c291fd8690af74a8a0c00898435` |
| `receipts/sanitized/library-receipt-n9-fix.sanitized.json` | `9f2f765f3bb7b5014d2a6eb76a93f8d3f38158e8bec15b93b0cc020ab9491bb5` |
| `receipts/sanitized/library-receipt-n9-probe-failed.sanitized.json` | `4d183f17ece063d5ec7788e17ae04ed1770e162900bdb6942b62a3c4178387a2` |

## 5. Identifier-bearing originals (never tracked; unchanged)

| Path | SHA-256 (current) |
|---|---|
| `receipts/library-receipt-a001.json` | `50fcbccdcef84699dd34be6b98a2f43f0f53f636dd2d8bc3727fc097c1d3f29e` |
| `receipts/library-receipt-a001-recheck.json` | `ec0e2222bb186d0ca6f02ea71a9824a0770a0245c1159774a5fda828bbe97ef7` |
| `receipts/library-receipt-a002.json` | `28620e5cefde3cc81234ee6a83baace7cd708137abc9b9fd11cd8f7f675a5403` |
| `receipts/library-receipt-n1-fix.json` | `e396acc75e76d72f8b010dace2dbd3c14bd71de9c82df38021fc71f4cc948f07` |
| `receipts/library-receipt-n9-fix.json` | `afcd2a0a47354fba7ddf8bb45afda2d5e5b8c56793e9a0471cf0fc3b6759db4c` |
| `receipts/library-receipt-n9-probe-failed.json` | `cf19aa90cc88b784ea7a3da79999a2d029cc257b7a82ab7405c6dcafff055347` |
| `receipts/library-register-a002.txt` | `da096e1607daed713ab9c87dfb71c63c7563607326e57dcca51c574ac7eebe01` |
| `receipts/library-register-n1-fix.txt` | `d76e59e0bbd6fe334af970d365a97402b0609521decc94f4bcb08b0150064ab6` |
| `receipts/library-register-n9-fix.txt` | `50f59f0fba65ce436873808692682a6d5d72626a6c05355e61fb0678c6dc744e` |
| `receipts/library-register-n9-probe-failed.txt` | `fe98c3abd8707e3f44d161907ac298bc6a56f9addb47f6ef136c6d0db01ed226` |
| `receipts/library-doctor-n9.txt` | `b9177041f9d1fe4238fd39d8140f2c308fd4abb29fea2056e2eac97c52ff12f4` |
| `ch00/receipts/v01-release-all-features.log` | `1933907f6dd9971e267443b283b35fe9a0c57acb363ecd8845740a926017e1a1` |

## 6. Request sidecars reviewed

Four `*.kammi-request.json` sidecars were reviewed against the same exclusion criteria. Each holds only a schema, a list of attempts (run key, request identifier, start time, retry link) and no principal, SID, connection, session, installation, process, credential or path field. The request identifier is a per-submission token. It is not in the exclusion list and is kept.

| Path | Committed in | Decision |
|---|---|---|
| `manifest.json.kammi-request.json` | earlier commit | retained |
| `manifest-n1-fix.json.kammi-request.json` | earlier commit | retained |
| `manifest-n9-arena-fix.json.kammi-request.json` | `65be0632` | retained |
| `manifest-n9-probe-rewind-disabled-failed.json.kammi-request.json` | `65be0632` | retained |

## 7. Campaign provenance

Run keys recorded in the request sidecars, under the campaign `lexicon-chrysalis-v02`:

- `research:run:lexicon-chrysalis-v02:chrysalis-v02-n1-fix-20261205t234123z:a001`
- `research:run:lexicon-chrysalis-v02:chrysalis-v02-n9-arena-fix-20261205t235819z:a001`
- `research:run:lexicon-chrysalis-v02:chrysalis-v02-n9-probe-rewind-disabled-20261205t235819z:a001`
- `research:run:lexicon-chrysalis-v02:chrysalis-v02-verify-20261205t231232z:a001`
- `research:run:lexicon-chrysalis-v02:chrysalis-v02-verify-20261205t231232z:a002`

The admitted files are the evidence for these run keys. The runs were recorded earlier; this pass did not run anything. The historical manifests and receipts are kept as they are.

## 8. Limits

- The logs do not record the toolchain. The toolchain is recorded in `CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md` section 1 and in the closeout correction (`rustc` and `cargo` 1.96.0). Toolchain pinning remains open (RL-15).
- No clean-clone build was run (RL-16). Clean-checkout reproduction therefore remains open under CH-G13.
- Six full sanitised receipts and the twelve identifier-bearing originals are not in git. A clean checkout cannot check their hashes without the owner's local copies (RL-14).
- The two single-run benchmark logs have no Library record. They are kept as history and are not used for the claims.

