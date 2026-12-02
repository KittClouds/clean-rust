# Applying the inference-optimisation skill to Phoenix Forge

Reviewed 2026-11-28 against the upstream `inference-optimisation` skill. Its
examples target local text-generation servers; Forge runs finite GLiNER encoder
inference and source-backed Rust stages. The method transfers better than its
serving-specific knobs.

## Keep

- Measure a baseline and stage breakdown before choosing a lever. Here the
  integrated Enoch run spends about 103.1 s in NER out of 119.9 s end to end;
  parsing and the evidence/index stages are not the first speed target.
- Change one cause at a time, keep a frozen CPU reference, interleave
  control/candidate runs, repeat wins, and record failures.
- Treat output integrity as a gate alongside latency: pinned source/model,
  labels, precision, threshold, windows, coverage, spans, identity, and stable
  repeated fingerprints.
- Sample process and device memory under a cap; serialize GPU work and reject
  runs on an active device or changing environment.
- Pin source, assets, runtime, runner and build; copy a winner to a new
  immutable artifact path. Keep parsed Enoch content, mention surfaces, cache
  payloads, and raw profiles transient.

## Translate the measurements

Use model-load/startup time, NER seconds per full source, windows per second,
source words per second, stage-by-stage end-to-end latency, CPU working set,
GPU memory/utilization, and parity against the frozen CPU generation. Separate
warm resident inference from cold model loading and cache-hit refreshes. A fast
cache hit is not full-generation throughput.

Theoretical ceilings should be expressed in runner terms: fixed model/window
work, measured host/device bandwidth and kernel throughput, plus unavoidable
tokenization, decode and source-coordinate work. The skill's autoregressive
tokens/sec, KV-cache sizing, speculative decoding, decode graphs, and LLM-server
flags do not apply to this finite NER pipeline. Measure device bandwidth and
kernel ceilings before using hardware spec-sheet estimates.

## Current application and diagnostic closeout

The repeated CPU cache edit benchmark already uses alternating paired runs,
exact candidate-to-clean parity, a process memory monitor, and metadata-only
receipts. The next F01 action is a correctness diagnosis, not another speed
claim: classify the CPU/CUDA mismatches as same-span label disagreement,
boundary shifts, or different spans while retaining no mention text or raw
coordinates. The 11.93x CUDA timing remains diagnostic only until that passes.

R5 completed a matched CPU/CUDA correctness diagnostic on Complete Enoch.
It reports 4,423 identities per provider, 4,421 exact matches, two unmatched
identities on each side, and one shared-coordinate label-set disagreement.
Both outputs differ from frozen B08 (4,427 mentions). Thus CUDA execution is
operational, but exact parity is not achieved. The single cold-pass timings
(95.200 s CPU, 8.988 s CUDA) are not a performance qualification: there were
no warmups or repeated alternating pairs, and system-wide GPU utilization
reached 57% during the run. Strict provider registration also does not prove
operator placement.

The initial R4 loader failure was traced to the child process not searching
the staged CUDA 13/cuDNN 9 directories. R5 added those directories only to its
child `PATH`, recorded SHA-256 pins for all 20 runtime DLLs, and verified the
pins were unchanged after execution. R1–R4 failure/deferral receipts remain
preserved. No foreground process was stopped to create an artificial window.

Next research is specified in `NEXT_RESEARCH_PASS.md`. It prioritizes adaptive
inference and extending dependency-aware reuse; heterogeneous CPU/GPU routing
waits for a qualified output contract. Any KESTREL connection remains a later
design study. Parsed Enoch products stay transient until a final winning run.
