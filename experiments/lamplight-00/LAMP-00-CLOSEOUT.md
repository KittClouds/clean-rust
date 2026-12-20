# LAMPlight-00 · First Contact Closeout

## Disposition

`LAMP00_WORKING_QPS_SCOPED_PILOT`

LAMPlight is a working, local, read-only Rust CLI using LFM3-1.7B on CPU and the existing desktop Reader MCP process. It has demonstrated live search and exact-record reads, honest zero-hit abstention, temporary evidence handles, metadata-only receipts, and safe handling of a Reader tool error after successful evidence retrieval.

This does **not** qualify a general autonomous Library researcher. The connected Reader currently exposes only the approved QPS research-record scope, three tools, and no usable linked-artifact, lineage, or campaign-list path. Its Desktop client scope is an exact allowlist of 1–8 research record keys, not namespace-wide Library search. Widening LAMPlight to the full Library therefore requires a separately authorized read-only Reader scope, not another local client setting.

## Implemented

- Provider-neutral `ChatModel` interface with the pinned local LFM3/llama.cpp implementation.
- CPU-only inference (`--n-gpu-layers 0`) and one local model slot; the agent does not compete for GPU resources.
- Stdio MCP connection to the existing `kammi-library-reader-desktop` shim. Startup rejects identity or tool-catalog drift and requires all three exposed tools to be marked read-only.
- Native iterative LFM3 tool loop, fixed unchanged-query control, and separately measured deterministic identifier search baseline.
- Host-resolved temporary evidence handles, duplicate-action guard, bounded step/call/result/token budgets, cancellation, and explicit failure states.
- Atomic metadata-only run receipts. Raw question text, answers, document bodies, parsed content, and tool arguments are not saved.
- R0 executable preserved separately from the current build so the original model behavior can be rerun.

## Verification

- `cargo test --offline`: **9 passed, 0 failed**.
- `cargo clippy --all-targets -- -D warnings`: **passed**.
- Release build: **passed**. Current executable: `D:\cargo-targets\lamplight-00\release\lamplight-00.exe`, SHA-256 `6798089d6f7c7b065e22b709e5251e7b9ebf81a962b52df2b2a6fcccacffdc3d`.
- Preserved R0 executable: `D:\cargo-targets\lamplight-00\baseline-r0\lamplight-00.exe`, SHA-256 `a331031d91b98f9e7a89af9bc0cc53429246488c63162a0b967b60c2ed6e9c9a`.
- Model SHA-256: `3793e1e6e2266919d6e015287221b41100175a98eddaba92e111aed3b05c93c4`; llama.cpp executable SHA-256: `7e6a7451c469bc58dcde17e244a5b688386603c5c58711cf40579526deb341ad`.
- Native R0: exact-key and negative deployment-decision cases retrieved the approved QPS record and answered from it. Other cases preserved zero-hit, artifact-read, and answer-verbosity failures.
- Deterministic comparison: the acronym case broadened from the exact question to `QPS`, read the returned record, and produced the record-backed fields with **0 model calls**. A conceptual question without an identifier abstained, preserving the heuristic's failure.
- Error path: after successful search and `get_experiment`, `read_artifact` returned a real Reader error. LAMPlight passed the error back as operation state; the model reported that no artifact content was returned. No document text was returned by that failed read.
- Direct control: an explicit zero-hit result now yields a host-generated abstention with **0 model calls** and no model server startup.
- Local model server and Reader subprocesses exited after each run; the model's loopback port was released. The production Library gateway and its data were not modified.

See [BASELINE-R0.md](BASELINE-R0.md), [FAILURE-ATLAS.md](FAILURE-ATLAS.md), and [RESCUE-REGISTRY.md](RESCUE-REGISTRY.md) for run IDs and the preserved failures.

## Next work

1. Approve and provision a **local read-only Reader identity** for LAMPlight that can search research-namespace metadata and retrieve explicitly approved artifacts. The existing Desktop Reader is deliberately limited to 1–8 exact keys; do not reuse a Worker/write credential or extract ChatGPT's OAuth token.
2. Add only read-only `trace_lineage`, campaign survey, and a valid linked-artifact lookup/read path to that Reader surface. Keep custody, Phoenix execution, and all write tools absent.
3. Freeze a question set with both identifier-led and conceptual queries, including version comparisons, negative findings, ambiguity, and missing-evidence cases. Then run the untouched LFM3 baseline against the broader Reader before changing the model prompt or query policy.
4. After that baseline, compare one rescue at a time: concise output policy, conceptual query broadening, then lineage/packing support. Preserve R0 and every failed attempt.
5. Build the inspectable workbench only after the local retrieval contract and evidence trace are stable.

## Containment

LAMPlight starts `llama-server.exe` as a temporary local child process; no service, daemon, tunnel, MCP gateway, Phoenix binary, production graph, or Library record was installed or changed. All Library operations in this flight were reads. Model/runtime files are local under `D:\phoenix-models\lamplight-00`; Rust build output is under `D:\cargo-targets\lamplight-00` because this machine has no mounted `G:` drive.
