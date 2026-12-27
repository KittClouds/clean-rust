# SYNAPSE-LAW-A002 optimization experiment

Proposed / HOLD. This directory is an isolated successor. The frozen A001 sources, release and output files are read only. The V1 fixture SHA-256, raw JSON and full snapshot must match before either race. The independent Python checker, allocator control, byte flip, tamper sweep and deterministic pair repeat for every full build.

## Measurement

The two timing methods answer related questions.

- The combined executable compiles both the original source and candidate with the same release flags. The candidate has a distinct Odin package name to permit linking. The harness alternates order within a process and rotates kernel order. Each cell contains 41 batches of 16 calls per kernel. Warmup and timed checksums must agree. The 15 percent host gate samples the second before the benchmark and the benchmark plus one second afterward. A blocked window contributes no latency. For each build, paired-summary.json gives the median of window p50s and p95s in nanoseconds per call and the median of within-window original/optimized p50 ratios.
- The direct run launches the pinned A001 executable and optimized law.exe in separate processes on the same fixture copies using the original --timing mode. A pair counts only if both gates pass, all six metrics appear and both JSON outputs match the frozen digest. Order alternates after each accepted pair. Different binaries, process placement, code layout and scheduling can change the outcome. No core isolation is claimed.

Each submitted timing is a batch average. The fit benchmark uses the supplied 128-row clean oblique task, with the ideal projection appearing early in the dictionary. It does not measure the full noisy sweep or the time to fit an arbitrary bank. The interval benchmark uses a symmetric two-dimensional box and three neurons. Adapter folding measures the original four-to-three fixture. Review component regressions as well as wins.

## Candidate history

R1 searched a sorted residual order per value projection. Each threshold filters this order to get the same upper median. Clipped losses for inactive rows are a lower bound, and zero loss cannot be beaten. A strictly smaller score is still required to replace a previous choice. Feistel shares one bitplane conversion per shear, validates each neuron and keeps block receipts. LoRA uses two slices in a single compaction pass. Top-2 scans the scores once.

R2 added fixed-width unrolling, a smaller router workspace and a branch-free dyadic interval product. Standalone samples were too noisy to establish improvement. R3 adds an exact radius shortcut for equal symmetric two-coordinate bounds. R4 adds an 8-by-8 bit transpose for byte input groups, plus a specialized eight-expert Top-2 selector. The low three key bits prefer smaller indices. The remaining signed bits order certified bounds. Other shapes retain their checked paths. R5 only repeats R4 binaries.

## Reproduction

From this directory, use PowerShell 7 and Odin dev-2026-12 with Python 3. The build script accepts a fresh r-number and refuses to overwrite an existing trial. It accounts for prior usage and checks frozen A001 hashes. The timing-only replay script is bound to the R4 binaries. summarize.ps1 -Attempt r3 produces paired and direct summaries. Each trial retains its binary, per-process logs, output copies and candidate kernel source snapshot under C:\orraea-odin-target\synapse_law\a002. To recover an earlier version use that trial's src snapshot. Earlier per-run manifest entries pointing at evolving A002 working sources describe their state at that time. The terminal manifest covers retained files at closeout. It excludes itself.

Host CPU admission is a sampled system-wide gate. CPU and wall accounting covers the measured script children and invocation times, excluding editing, compiler descendants and ad hoc inspections. Peak working set is sampled per child. No clocks or system services were adjusted.
