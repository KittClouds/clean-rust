# ENGINEERING-CLOSEOUT-V01

Successor: `experiments/genesis-foundry-i-b-assayer-return-20261205-v01`
Commission: GENESIS-FOUNDRY-I-B-ASSAYER-RETURN-V01 (predecessor: GENESIS FOUNDRY I Casting, CASTING_PARTIAL)
Recommended disposition: **CASTING_ASSAYER_PARTIAL** (see `ASSAYER-TERMINAL-DISPOSITION-V01.md`)

This closeout is for independent engineering review. It states what the evidence supports, what it does not, and what remains open. It does not present the predecessor as successful.

## 1. What was done

The successor is an isolated copy of the Casting seed. Its workspace differs from the seed in four source files only: `native.rs`, `refinery_tests.rs`, `compiled_format/v2.rs`, `kernel/direct_runtime.rs` (see `receipts/ASSAYER-RELEASE-MANIFEST-FINAL-V01.json`). The Casting folder was not modified during this closure; no file under it has a write time at or after the successor's first file (17:44:12 local).

| Item | Scope | Result | Evidence |
|---|---|---|---|
| CR-00 lineage | seed identity, parent manifest, delta inventory | seed identical 50/50; parent manifest matches; **delta inventory document missing locally (AR-G1)** | `receipts/ASSAYER-LINEAGE-RECEIPT-V01.json` |
| CR-01 independent verifier | SCALE100K, S01, LONGPROSE | SCALE100K full validation **pass**; S01 and LONGPROSE **pass**, 32/32 controls each; SCALE100K controls not run | `receipts/verifier-v02/*.json` |
| CR-02A directory counts | count equality before state decode | implemented, tested, passing | `reports/ADMISSION-BOUNDARY-ATLAS-V01.md` |
| CR-02B decode budget | charge before allocation | implemented, exact-threshold test passing | same |
| CR-02C writer crash safety | staging and no-clobber finalisation | fault injection at every stage leaves no artifact or staging debris; no-clobber test passing | same |
| CR-03A capability truthfulness | reports the activated format | fixed (None for source build, 1 for v1, 2 for v2) | same |
| CR-03B parallel regression | build-counter race | root cause fixed (per-thread counter); **40 of 40** final-code stress repeats pass | `reports/PARALLEL-REGRESSION-INVESTIGATION-V01.md` |
| CR-03C default build | dangling cfg attribute | fixed; default lib 64 passed, 0 failed | `reports/ASSAYER-NATIVE-REQUALIFICATION-V01.md` |
| CR-04A nonempty channels | alias, stem, compound populated where reachable; morph unreachable | pass on a tiny synthetic fixture; morph documented as unreachable | `receipts/ASSAYER-NONEMPTY-CHANNEL-RECEIPT-V01.json` |
| CR-04B golden requalification | dense, W256, W2048, W16384, A1-P; v1 and v2 | 9 of 9 runs `checked 7120, mismatches 0` | `receipts/golden/runs/*.json` |
| CR-04C format stability | dense golden vs Casting pins | 10 of 10 byte-identical; SCALE100K not regenerated | `receipts/ASSAYER-FORMAT-STABILITY-RECEIPT-V01.json` |
| CR-04D economics | matched wall, CPU and memory | no slowdown observed at this resolution; apparent speedup not attributable; release and corpus scale not measured | `receipts/ASSAYER-ECONOMIC-NONREGRESSION-V01.json` |
| CR-05 closure | reports, manifest, Library | this closeout, manifest, passport, Library registration | see below |

## 2. What the evidence supports

- The successor writer produces byte-identical v1 and v2 artifacts to the Casting pins for the five supported configurations on the dense golden corpus (10 of 10).
- The independent verifier accepts the pinned SCALE100K v1 and v2 artifacts (`result: pass`, canonical computational state equal across formats).
- The GNRF v2 admission path rejects the defects covered by its tests (directory counts, decode budget, identity, framing), and the writer does not clobber an existing artifact.
- The default and diagnostics library suites pass on final code (64 and 64 tests, 0 failed), and the parallel race is fixed under 40 repeats.
- No slowdown is observed in matched golden timing at this resolution.

## 3. What the evidence does not support

- **SCALE100K byte identity from the successor writer.** The successor has not regenerated SCALE100K. The verifier result is for the predecessor's artifacts (R-SCALE-REGEN).
- **Lineage of the candidate delta.** The delta inventory document is missing locally. Source correspondence is verified independently, but the document-level lineage is not (AR-G1; C-G0 stays PARTIAL pending owner adjudication).
- **Negative controls at scale.** Controls were run only on small fixtures (R-4).
- **Runtime admission of SCALE100K.** Not loaded through the native admission path. The golden tool's 512 MiB decoded-state limit has not been checked against SCALE100K (G3).
- **Morph channel.** Unreachable under supported construction; not a validated channel (R-8).
- **Query latency, serving economics, release-profile runtime.** Not measured (R-10, R-11).
- **The 5 GiB envelope.** Named in the commission; not enforced by any code path (R-15).
- **The "98 versus 95" count.** Recorded in the working summary as unexplained (R-12). Its cause has not been identified.

## 4. Discrepancies carried forward, not corrected silently

- Two Casting report files differ from the Casting release manifest (`reports/CASTING-ADMISSION-AND-INTEGRITY-CONTRACT-V01.md`, `reports/CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md`). They predate this closure. The successor did not change them (R-2).
- The earlier claim of "40/40 stress after fix" was not supported by an artifact (empty log). It is withdrawn and replaced by the final-code run (N-2).
- The earlier claim of "4 of 40 stress before fix" is not supported; the pre-fix log shows 36 explicit failures (N-3).
- Bash `time` user and system columns are invalid for native children (N-7).
- Partial golden directory `receipts/golden/out-dense-v2/` remains from an aborted run (R-14).

## 5. Reproduction

Commands are run from the successor root. Cargo runs should go through the supervised runner, which enforces `--locked --offline` and the resource ceilings.

Default library suite:

```powershell
.\scripts\Invoke-CastingBoundedCargo.ps1 -CargoArgsJson '["test","--lib","--locked","--offline"]' -RunLabel repro-default-lib
```

Diagnostics library suite:

```powershell
.\scripts\Invoke-CastingBoundedCargo.ps1 -CargoArgsJson '["test","--lib","--features","refinery_diagnostics","--locked","--offline"]' -RunLabel repro-diag-lib
```

Independent verifier on S01 with controls (uses the pinned artifacts under `receipts/verifier-v02`; adjust paths to your copy of the fixtures):

```powershell
python -I .\scripts\assayer_verifier_v02.py <v1.gnr> <v2.gnr2> --out <result.json> --log <progress.jsonl> --controls small
```

SCALE100K verification against the pinned hashes (no controls, as run here):

```powershell
python -I .\scripts\assayer_verifier_v02.py <scale100k-v1.gnr> <scale100k-v2.gnrf> --out <result.json> --log <progress.jsonl> --workers 6 --expected-v1-sha256 d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c --expected-v2-sha256 48a69520fee3aa13465b117a9cd7577ff2e37ca34d9ea1e4189d92d8d3057dca
```

## 6. Supported configuration matrix

| Configuration | Alias | Morph | Stem | Compound | Golden formats |
|---|---|---|---|---|---|
| GEN | yes | unreachable | no | no | v1, v2 |
| GEN-ACQ-v01 | yes | unreachable | yes | yes | v1, v2 |
| GEN-ACQ-v01.1-posthoc | yes | unreachable | yes | yes | v1, v2 |
| GEN-ACQ-v02 | yes | unreachable | yes | yes | v1, v2 |
| GEN-ACQ-v02+META | yes | unreachable | yes | yes | v1, v2 |

Source: `workspace/crates/genesis-core/src/refinery_config.rs` (`SUPPORTED_CONFIGURATION_IDS`) and the nonempty-channel receipt.

## 7. Library registration

| Attempt | Run key | Status | Receipt |
|---|---|---|---|
| Pre-fix parallel stress | `research:run:genesis-standalone:casting-assayer-return-v01-failed-prefix-stress:a001` | failed | registered, read back |
| Default build breakage | `research:run:genesis-standalone:casting-assayer-return-v01-failed-default-build-cfg:a001` | failed | registered, read back |
| Aborted dense golden | `research:run:genesis-standalone:casting-assayer-return-v01-aborted-dense-golden:a001` | aborted | registered, read back |
| Successor run | `research:run:genesis-standalone:casting-assayer-return-v01-20261205:a001` | succeeded (executed to closeout; disposition CASTING_ASSAYER_PARTIAL) | pending, see section 8 |

The `execution-ledger.jsonl` was registered by the failed attempts with its content hash at that time (`197d4d47…e52`). The ledger is append-only and will change; the successor registration records its later hash.

## 8. Open items for independent review

1. AR-G1: owner adjudication of the missing candidate delta inventory document.
2. R-2: the two Casting report files that differ from the release manifest.
3. R-SCALE-REGEN: regenerate SCALE100K with the successor writer and verify it.
4. R-4: negative controls at SCALE100K scale.
5. G3 and R-16: admission of SCALE100K under the golden tool's 512 MiB decoded-state limit.
6. R-10 and R-11: release-profile runtime and query latency, if they are in scope.
7. R-12: identify the "98 versus 95" count.
8. R-13: 30 inherited clippy warnings in `direct_runtime.rs`.
9. R-14: the partial golden directory.
10. R-15: the 5 GiB envelope, if it is to be enforced.

## 9. Scope limit

This closure does not authorise production use, deployment, promotion, GE-05, SCALE1M, The Lexicon or The Living Image. The evidence is developmental and proposed research only, with AI-only review.

## Sources

- `reports/` (all closure reports) and `receipts/ASSAYER-*.json`
- `receipts/ASSAYER-RELEASE-MANIFEST-FINAL-V01.json`
- `reports/ASSAYER-RESOURCE-PASSPORT-V01.md`
- `reports/NEGATIVE-AND-RESIDUAL-LEDGER-V01.md`
