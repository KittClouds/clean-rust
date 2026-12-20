# Syve a014 catch closeout

This is an isolated retrieval-scoring lab. It is not wired into ORRÆNIX or a production index.

## Disposition

- **Catch 1 — windowed SIMD TAAT:** implemented and differential-tested. It remains an explicit traversal mode. `Adaptive` uses dense SIMD TAAT because the repeated synthetic crossover did not show a repeatable W-TAAT win.
- **Catch 2 — real-corpus quality:** HOLD. No admitted human relevance judgments were found for the requested GEN-00, Foxglove Hall, or Foundry comparisons. Synthetic K3 results are not a substitute.
- **Catch 3 — MLM spam saturation:** implemented and covered by the fused LXQ+/BXQ+ spam-ceiling regression fixture. This is a bounded fixture result, not a universal proof.

Scientific qualification remains **HOLD** until Catch 2 is completed with frozen corpora, judged queries, and an independently reviewed relevance set.

## Reproduce

Run from the repository root in PowerShell:

```powershell
& '.\Orraea-Odin\syve\scripts\Invoke-SyveBakeoff.ps1' -Reps 5
& 'C:\Tools\Odin\dev-2026-12\odin.exe' test '.\Orraea-Odin\syve\src' `
  -out:'C:\orraea-odin-target\syve-test.exe' -keep-executable `
  -o:speed -microarch:native -vet -vet-packages:syve
```

The live session exposed C: and D:, not G:. The benchmark script therefore puts generated binaries and Cargo outputs in `D:\orraea-odin-target`; the retained test runner is emitted on C:. Both target directories are outside this repository. The bake-off receipt stores every raw repetition, all crossover repetitions, compiler identity, binary hashes, and the source-manifest hash.

See [the closeout report](reports/SYVE-A014-CATCH-CLOSEOUT-V01.md) for results and limits.
