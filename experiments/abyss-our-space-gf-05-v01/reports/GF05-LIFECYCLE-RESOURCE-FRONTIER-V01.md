# GF-05 Lifecycle and Resource Frontier v01

## Resource admission

Frozen source: 25 files, 6,144,332 bytes. Estimated working set: 183,372,384 bytes under an enforced 536,870,912-byte admission guard. The estimate is not a measured peak. No OS process-memory cap was applied. Available memory and drive space are observations. Build target was D:\abyss-gf05-target-20261212; G: was left untouched because it had 245,760 bytes free and belongs to another campaign.

The fixed-universe all-pairs graph body is limited to 256 vertices and 1,114,112 bytes per generation. Ranking reaches the frozen 16,384-candidate stress population. Storage tests cover 1 MiB payload on STRESS and 4 KiB to 64 KiB pages.

## Comparative frontier

- Graph insertion/decrease and selected-row deletion/increase maintenance beat the one-run reconstruction aggregate before publication/I/O costs; deletion/increase reachability reconstructs.
- Ranking frontier reduced exact coordinate products in this bounded trace; no actual source-I/O savings or cap exhaustion was measured. Full exact rescore remains the fallback.
- Page COW wins on some localized workloads and loses on others; full immutable copy remains the simplest measured baseline.
- DEV-fit topology selector had 13.46 ms SELECT and 64.50 ms STRESS regret relative to retrospective best. The oracle is diagnostic, not executable. No selector is admitted.
- Generation restore and pinned-reader controls pass at process scope; durability and retirement economics remain unavailable.

One-run timings are not distributions. Physical I/O, genuine cold-cache effects, peak private memory, complete source acquisition, warm/cold separation, production evidence delivery, long retention and full publication economics remain unmeasured. No unconditional economic winner is established.
