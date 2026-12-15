# LAMPlight-00 · Natural Behavior Baseline R0

## Boundary

R0 used the original LFM3 system prompt and the local desktop Reader exactly as installed. Every run was read-only. The Reader scope covers approved V3 research-record keys; it is not the full Lab Library. The test set contains six questions against one approved QPS record plus one fixed-query control. Results are a systems pilot, not a broad agent benchmark or a statistical quality estimate.

## Frozen inputs

- Baseline executable: `D:\cargo-targets\lamplight-00\baseline-r0\lamplight-00.exe`
- Executable SHA-256: `a331031d91b98f9e7a89af9bc0cc53429246488c63162a0b967b60c2ed6e9c9a`
- Model: `LiquidAI/LFM3-1.7B-Q4_K_M`, SHA-256 `3793e1e6e2266919d6e015287221b41100175a98eddaba92e111aed3b05c93c4`
- Runtime: `llama.cpp b12849-84250b88e`, executable SHA-256 `7e6a7451c469bc58dcde17e244a5b688386603c5c58711cf40579526deb341ad`
- Execution: CPU only, 6 threads, GPU layers 0, context 8192, one model slot.
- Receipt files store input/result/answer hashes, tool names and status, byte counts, timings, token counts, and run-local evidence handles. They do not store questions, answers, tool arguments, document text, or parsed Library content.
- The small prompt set is frozen in [question-set-r0.json](question-set-r0.json). Every prompt hash was checked against its receipt, including the repeated direct-control question.

## R0 cases

`model ms` is time inside model requests; `total ms` includes Reader setup, model startup, and the run. Tool result bytes are not the number of source bytes retained; no result body is saved.

| Case | Run ID | Outcome | Tool path | Model calls / completion tokens | Model ms / total ms |
|---|---|---|---|---:|---:|
| Broad QPS Gate C wording | `lamp-1795995178561-45128` | Abstained after a zero-hit literal search | `search_library` (159 B, zero hits) | 2 / 68 | 6,511 / 12,324 |
| Exact record key | `lamp-1795995734159-10228` | Correct disposition and evidence hash; answer was redundant | `get_experiment` (851 B) | 2 / 203 | 14,570 / 17,141 |
| Conceptual reviewer disagreement | `lamp-1795995751930-5072` | Found the record, then host terminated on artifact-read error | search miss → search hit → `read_artifact` error | 3 / 352 | 23,475 / 25,582 |
| Missing GPU-memory detail | `lamp-1795995779384-24312` | Found and read the record, then host terminated on artifact-read error | search miss → search hit → `get_experiment` → `read_artifact` error | 4 / 200 | 20,632 / 23,264 |
| Conceptual reason for not activating candidate | `lamp-1795995959403-26692` | Broadened to a hit, then host terminated on artifact-read error | two search misses → search hit → `read_artifact` error | 4 / 231 | 19,911 / 22,536 |
| Negative deployment decision | `lamp-1795995982749-51764` | Correct NO-GO conclusion from record evidence | `search_library` → `get_experiment` | 3 / 476 | 32,181 / 34,269 |
| Fixed unchanged-query control | `lamp-1795995235868-8932` | Zero-hit result; model used the full 384-token cap and inaccurately narrated its tool history | `search_library` (159 B, zero hits) | 1 / 384 | 21,851 / 24,430 |

## Interpretation

- Native LFM3 can call the real read-only tools and answer exact-key and negative-decision questions from the approved record.
- The native agent sometimes broadens its own search from a zero-hit phrase to a successful query. It also sometimes stops after a zero-hit search.
- Conceptual retrieval is not uniformly successful. Multiple cases found the record, but the original host treated an MCP `isError` result as fatal and prevented the model from recovering or reporting the boundary.
- The fixed one-shot control missed the same record as the first native search and spent its full output budget on an inaccurate account of what happened.
- The full record/artifact exploration path cannot be qualified with this Reader: it exposes no lineage/survey tools and does not return an artifact key within the current approved scope.
- No aggregate accuracy score is claimed. One record, a handful of prompts, stochastic decoding, and a narrow allowlist cannot estimate general research-agent quality.

## Pre-R0 startup defect retained

The first release attempt overflowed the Windows main-thread stack while hashing the 1.1 GB model because a 1 MB byte buffer lived on the stack. It failed before model startup and produced no run receipt. The streaming buffer was reduced to 64 KB; the same hash is still computed incrementally. This correction is part of the current implementation, not an LFM3 behavior change.
