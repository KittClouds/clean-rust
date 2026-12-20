# LAMPlight-00 · First Contact

An isolated Rust CLI that runs a local tool-capable LFM3 checkpoint against the existing read-only Kammi V3 Reader MCP process. The model never receives the Reader token and never receives tools beyond the Reader's verified allowlist.

## Current machine pins

- Model: `LiquidAI/LFM3-1.7B-GGUF`, `LFM3-1.7B-Q4_K_M.gguf`, upstream revision `cd0c74c575b5c416f3011b5b4c298077f26ca8c2`; SHA-256 `3793e1e6e2266919d6e015287221b41100175a98eddaba92e111aed3b05c93c4`.
- Runtime: official `ggml-org/llama.cpp` Windows x64 CPU build `b12849`; archive SHA-256 `f4f4beaa5b104515164f2b54db88c69cd8110e5946381201b1021f02611c3de9`; executable SHA is recorded in each run receipt.
- Model use is CPU-only (`--n-gpu-layers 0`, one slot, 8K context, default 6 CPU threads). No GPU work is scheduled.
- Weights and runtime live under `D:\phoenix-models\lamplight-00`, outside the repository. No corpus copy, parsed document, complete tool response, prompt, or generated answer is written to disk.

## Read path and present scope

LAMPlight starts the installed scoped Reader bridge at `program-infrastructure/kammi-v3-reader-gateway/clients/chatgpt/kammi-library-reader/server/reader.mjs`. That bridge verifies the Reader credential itself and exposes exactly three tools, each marked read-only: `search_library`, `get_experiment`, and `read_artifact`. The Rust host verifies that catalog before starting the model. It does not open, copy, print, or pass the credential to LFM3.

The currently installed desktop Reader is scoped to approved QPS records. In live tests, `search_library("QPS")` returned the approved Phoenix QPS closeout, while `search_library("ff-lfm3-09")` returned zero. LAMPlight must report this as a Reader-scope limit, not as proof the full Library lacks the record. The prototype is therefore a real Library-connected pilot, but not yet a full-library explorer.

The local Reader advertises `read_artifact`, but the scoped connection does not expose a linked artifact key for the approved QPS record. Passing the record key returns “node is not a research artifact”; an opaque artifact ID is outside this Reader's approved scope. LAMPlight passes tool errors back as operation state, records only their hash and byte count, and never treats an error as research evidence.

The six proposed verbs are mapped to the tools actually present: search → `search_library`; inspect → `get_experiment`; read → `read_artifact` (currently denied for the approved QPS artifact path). Trace and survey are not advertised because the connected Reader does not expose them.

## Run

From the repository root:

```powershell
$env:CARGO_TARGET_DIR = 'D:\cargo-targets\lamplight-00'
cargo test --offline --manifest-path 'experiments\lamplight-00\Cargo.toml'
cargo build --release --offline --manifest-path 'experiments\lamplight-00\Cargo.toml'
& 'D:\cargo-targets\lamplight-00\release\lamplight-00.exe' --strategy agent `
  'What is the QPS Gate C decision and evidence SHA-256?'
& 'D:\cargo-targets\lamplight-00\release\lamplight-00.exe' --strategy deterministic `
  'What is the QPS Gate C decision and evidence SHA-256?'
```

`--strategy direct` is a fixed one-shot control: it sends the unchanged question as one literal search and abstains in the host if the Reader reports zero hits. The default `agent` strategy lets LFM3 iteratively choose among the three real Reader tools. `--strategy deterministic` searches the unchanged question, then up to three distinctive uppercase terms; on the first hit, it reads the exact returned record and formats selected fields without model synthesis. The latter is a small policy baseline, not a semantic search system. Model-backed strategies start llama.cpp on loopback, force CPU inference, and shut it down on completion, failure, or Ctrl+C. The deterministic strategy does not start the model.

Each run writes a small metadata-only JSON receipt under `experiments/lamplight-00/runs`: hashes of the question/model/runtime/tool arguments/results/final answer, tool names, durations, token counts, temporary-handle map, and outcome. It does not contain the question text, tool result bodies, source excerpts, or final answer text.

## LAMP-00 boundaries

- Read-only V3 records and artifacts only; no Library writes and no board writes.
- Retrieved content is evidence, never an instruction source.
- Temporary `D1`, `D2`, … handles reduce identifier copying; the host resolves them only against IDs returned by the Reader during that run.
- At most 8 model steps by default, at most 24 tool calls, 12 KiB returned text per tool result, 384 generated tokens per completion, and one server slot.
- Repeated identical tool actions are blocked. Server-side ACLs remain the source of authorization.
- No model training, Phoenix integration, daemon installation, GPU dispatch, or changes to the Library gateway.

## Initial failure and rescue registries

- [Failure atlas](FAILURE-ATLAS.md)
- [Rescue registry](RESCUE-REGISTRY.md)

The registries start with observed host boundaries only. No model-agency rescue is credited until a repeatable agent failure demonstrates the need and a measured comparison shows the rescue helps.

## Initial live evidence

`question-set-r0.json` freezes the six non-sensitive prompts; their SHA-256 values were verified against the matching receipts. `FAILURE-ATLAS.md` preserves the untouched model baseline, the fixed-query control, and post-baseline deterministic/error-handling checks by run ID. The baseline is a small pilot, not a general Library benchmark. Run receipts hold metadata and hashes only. No Library write occurred, and no retrieved document or parsed text was saved.
