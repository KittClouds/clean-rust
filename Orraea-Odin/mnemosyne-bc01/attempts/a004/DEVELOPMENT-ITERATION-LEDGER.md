# a004 Development Iteration Ledger

This ledger preserves failed and superseded engineering attempts. Development executables remain under `G:/mnemosyne-bc01-target/` with `_dev_NNN` or `_build_NNN` names.

| Run | Result | Finding and follow-up |
|---|---|---|
| dev-016 | Build failed | One compile invocation reported an Odin bit-set parse error in the read-only `kitsune-fst` collection. No dependency source was changed. The same command immediately succeeded on dev-017; this was recorded as non-reproducible and was not treated as an a004 source fix. |
| dev-017 | 21/21 passed | Initial WAL-tail, a001/a002 wire interoperability, and active-manifest controls passed with the inherited suite. |
| dev-018 | Build failed | New multi-generation tests used invalid Odin local declaration syntax. The test source was corrected before execution. |
| dev-019 | 1 assertion group failed | The G6 duplicate marker targeted G0 and correctly invalidated the proposed G5 checkpoint; the fixture was changed so the duplicate stays within the G5 suffix. The retraction-of-retraction check also ran after total capacity was reached; it was moved before capacity. |
| dev-020 | 24/24 passed | Eight-generation restart, full 16-generation rollovers, bitemporal parity, bounded cache, zero-allocation query checks, and post-rename recovery passed. |
| dev-021 | 24/24 passed | Added a WAL flush before seal and required recovery to compare a valid unlisted seal against its committed WAL. Added full-capacity reopen and divergent-WAL refusal. |
| dev-022 | 24/24 passed | Added explicit post-manifest stale-WAL cleanup and duplicate-sequence protection. |
| bench-build-002 | Build and execution passed | Functional runner reported 16 sealed generations, 4,096 records, eight shared cache slots, 32 cursor queries, and 9,728 fixed cache/overlay bytes. |
| closeout-001 | Packaging halted | Windows PowerShell treated Odin's stderr status line as a terminating native-command error before the test exit status could be captured. The generated build binary was retained; this run is not test evidence. |
| closeout-002 | Tests passed; package sealing halted | 24 tests passed and both final binaries were built and run, but packaging stopped because Windows PowerShell 5's .NET Framework lacks `System.IO.Path.GetRelativePath`. The final binary pair was preserved and rechecked by the resumed closeout. |

No failed attempt modified a001–a003, cbwa-v2, kitsune-fst, Rust, systems, or other sibling package sources.

### Closeout audit repair 001

- Independent hash readback found all 25 existing artifact rows and all 19 source rows matched their recorded sizes and SHA-256 digests.
- The first RESULTS.md rendering retained literal `$receiptHash` and `$sourceHash` placeholders because the PowerShell here-string escaped those variables. The generator now emits the expanded hashes; the corrected report and all dependent sidecars/manifests were regenerated without changing compiled source behavior or binaries.
- `DEVELOPMENT-ITERATION-LEDGER.md` and this repair script are included in the final artifact manifest.
- No test or benchmark was rerun for this documentation/manifest-only repair; the sealed executable hashes remain unchanged.
