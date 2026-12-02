# LAMPlight-01 · Open Library Exploration

LAMPlight-01 carries the LAMPlight-00 pilot into the existing permanent Kammi Lab Library. It is a local CPU-only client; it adds no gateway, daemon, service, worker token, or production integration.

## Connection boundary

The client uses the existing Streamable HTTP endpoint `https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1`. Its first run uses the server's existing `l0_readonly_probe` profile and requests exactly `board:read`. The local OAuth flow uses DCR and PKCE; the Owner approval page is opened in the normal browser. The Owner enters the PIN there. The bearer and refresh tokens are encrypted by Windows DPAPI for the current Windows user in `%LOCALAPPDATA%\LAMPlight-01\library-oauth.dpapi`; neither token is logged, written in plaintext, or sent to the model.

Before starting LFM3, the client verifies the authenticated identity and exact read-only scope, then verifies that the server exposes exactly these nine tools with `readOnlyHint=true`: `connector_whoami`, `board_ping`, `library_search`, `library_search_hybrid_exp`, `library_get_record`, `library_read_artifact`, `library_list_campaigns`, `library_find_pain_signals`, and `library_trace_lineage`. Any identity, scope, tool, or endpoint drift fails closed.

## Run

Build using the existing local model and CPU runtime already qualified by LAMPlight-00:

```powershell
$env:CARGO_TARGET_DIR = 'D:\cargo-targets\lamplight-01'
cargo test --offline --manifest-path 'experiments\lamplight-01\Cargo.toml'
cargo build --release --offline --manifest-path 'experiments\lamplight-01\Cargo.toml'
& 'D:\cargo-targets\lamplight-01\release\lamplight-01.exe' --authorize
```

After the Owner finishes the browser authorization, a live run is:

```powershell
& 'D:\cargo-targets\lamplight-01\release\lamplight-01.exe' --strategy agent 'Your Library question'
```

The model runtime is CPU-only (`--n-gpu-layers 0`), one slot, 8K context, bounded CPU threads. Run receipts include model/runtime/config hashes, question and prompt hashes, authenticated identity and connection, evidence ID handles, tool/result hashes and byte lengths, timings, tokens and peak model-process working set. They do not store the question text, Library text, parsed documents, answer text, model dump, or credential.

## Frozen evaluation

- Frozen question set, target map, and scoring protocol live under `%LOCALAPPDATA%\LAMPlight-01\private-eval-r1` rather than the Library-indexed `experiments/` tree. This prevents the model from retrieving its own prompts or answer targets.
- [LAMPlight-00 baseline reference](BASELINE-R0-REFERENCE.md)

Run receipts are written under `%LOCALAPPDATA%\LAMPlight-01\runs-r1` for the same reason. The question-set runner defaults to those private locations.

The native iterative batch runs first. Fixed one-shot retrieval and the deterministic query-expansion control run after native outputs are complete. The question and target files are not exposed to the model as tools. No rescue is added until the baseline exposes a repeatable failure.
