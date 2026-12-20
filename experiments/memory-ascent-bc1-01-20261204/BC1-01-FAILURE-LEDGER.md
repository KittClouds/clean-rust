# BC1-01 Failure and Deviation Ledger

Append-only record for this bounded development run. Failed attempts remain visible; the successful final run is not substituted for them.

| Attempt | Outcome | Resolution / evidence |
|---|---|---|
| Initial dependency resolution with the first `thiserror` pin | Build failed: `rusqlite 0.43.0` resolved a dependency requiring a newer 2.x `thiserror` than initially pinned. | Pin advanced to `thiserror = 2.0.21`; exact resolution recorded in `Cargo.lock`; subsequent builds passed. |
| Early implementation compile iterations | Compiler caught a malformed format string, an unsupported SQLite integer conversion, a fault-injection closure mismatch, and a test string escaping error. | Corrected in the new workspace before gate execution; no parent artifacts or production files changed. Final check/test/clippy all pass. |
| First corruption-test fixture | The tamper changed the BLOB length, so SQLite's schema CHECK rejected it before digest verification. This did not test the intended digest guard. | Fixture changed to same-length tampering (`oops bytes`); the dedicated digest-tampering test then passed, followed by the full suite. |
| One test invocation used a nonmatching filter | Command exited successfully but ran zero selected tests. It was not counted as evidence. | Replaced with the complete serial test command; final result was 8 integration tests passed, 0 failed. |
| First release economics launch | Failed before database creation because the caller-specified output parent directory did not exist (`os error 3`). | Runner now creates the parent and a unique run directory. The failed attempt produced no database. Successful runs are retained under `results/`. |
| Early developer-target economics runs | Two completed source-consistent runs used `D:\memory-ascent-bc1-01-target` before the repository's `G:` target convention was applied. | Preserved in their run folders as descriptive preliminary runs. Canonical final test/clippy/release workload used `G:\memory-ascent-bc1-01-target`; final report is `results/bc1-final-g-b2ef7ea6280c4d1da0b8b8fff303eb8e/BC1-01-ECONOMICS.json`. |
| Formatting check after schema edits | `cargo fmt --all --check` reported formatting differences in the schema validator and one test. | Applied `cargo fmt --all`, then final `--check` passed on the canonical target workflow. |

## Scientific and operational deviations

- No mandatory gate was waived. The process-interruption test is not a power-loss test, as required by the contract.
- The workload is synthetic and one-shot. Its timings are descriptive; they are not confidence intervals, throughput guarantees, or a comparative database result.
- No SIMD, mmap, arena, or additional performance crates were added. BC1-01 has no measured compute-heavy kernel or persistent serving index that would justify this machinery. This follows the contract's minimal-responsibility rule.
- No source text, synthetic database, payload, credential, or production data was registered externally. The metadata-only Library registration is tracked separately if completed.
