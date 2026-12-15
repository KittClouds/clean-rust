# GF-05R attempt and correction log

- **a001 · superseded metadata binding.** The source fixtures were frozen and evaluated with zero reported ranking mismatches, but the manifest claimed 64 actions where the frozen main traces contained 62. The computation and bytes are preserved under `results/attempts/gf05r-continuity-reckoning-v01-a001/`. This attempt is not the terminal receipt.
- **Test attempt 1.** The isolated copy omitted inherited `data/gf05-frozen` fixtures; three inherited tests failed at file open. The exact 25 inherited fixtures were copied from GF-05 and SHA-256 matched.
- **Test attempt 2.** The isolated copy omitted the four inherited root manifests; two tests failed at file open. Exact copies were added and SHA-256 matched.
- **Test attempt 3.** New GF-05R tests exposed an inverted total-key boundary predicate. The predicate was corrected; focused controls and the full copied-workspace test suite then passed.
- **Resource-runner launch retry.** The first sampling script named the runner with an underscore, while Cargo emitted the hyphenated binary. Start-Process refused before launching any measurement. The script path was corrected; this produced no scientific observation.
- **Resource-runner argument failure.** PowerShell Start-Process split the workspace path containing spaces, so the runner exited before reading a fixture. The failed process receipt is preserved under `results/attempts/gf05r-runtime-root-argument-failure/`. The root argument is now explicitly quoted; the resulting resource observation is a separate receipt.
- **a002 · corrected metadata binding.** Uses the same frozen input bytes with V02 action counts verified from each JSON array, versioned source manifest, current implementation and a distinct run identity. No prior attempt is deleted or rewritten.

