# ORRÆNIX Foundry — Agent Frozen Clone (FDR-11 R2, v02)

**Status:** isolated clone candidate; callable qualification remains `HOLD`  
**Upstream candidate:** `orraenix-foundry-fdr11-v02` / `FDR-11-R2`  
**Purpose:** provide agents an isolated, read-only Foundry MCP surface over a frozen source snapshot.

## What is included

- The frozen FDR-11 R2 `foundry-host-v11.exe` (SHA-256 is recorded in `manifests/FROZEN-CLONE-MANIFEST-V01.json`).
- A clone-only MCP adapter exposing the 14 read/search/evidence Foundry tools. It does not import or call the live Workbench, Hall, Liber, Phoenix NER, or their pins.
- Three local Git snapshots reconstructed from R2's pinned root revisions and remote-agent-visible working-state counts: 120 `clean-rust`, 29 `orraea`, and 59 `phoenix` source files. The 12 untracked `foundry-archive` files, modified and untracked ORRÆA/Phoenix files, and protected/custody material are excluded.
- The FDR-11 v01 and R2 reports, results, receipts, and release manifests needed to inspect the registered benchmark lineage.

The snapshots use new, single-commit local Git repositories so the frozen content is classified as committed by the host. The manifest maps every copied source file back to its original repository commit and blob. The R2 freeze did not include a per-file benchmark-input manifest, so the clone's own 208-file inventory is hashed and frozen, but exact file-set parity with the original 267-file owner-visible benchmark corpus is not established. Clone-local history is only the snapshot commit; it is not a substitute for upstream history.

## Evidence status and limits

The upstream FDR-11 R2 release freeze and its 36 manifest-listed files were hash-checked before copying. Its Library registration is verified as proposed evidence, with `scientific_qualification: HOLD`. The registered R2 report still lists the 24-hour soak and owner visual GUI sign-off as pending. The clone inherits those limitations; packaging does not complete either gate or qualify the clone.

No benchmark was rerun to make this package. The R2 benchmark numbers describe the upstream candidate and its broader 267-file owner-visible evaluation surface, not this 208-file remote-agent snapshot. This MCP adapter and package have not been launched or smoke-tested in this staging step.

The upstream host defaults to enabling its live Jina backend. This adapter explicitly passes `--fixture-embed` and never passes `--use-live-jina`; it fences both `codebase_search` and `codebase_peek` to `exact`, `fuzzy`, and `lexical` modes, defaults an omitted mode to `lexical`, and rejects `semantic`, `hybrid`, and `adaptive` before starting the host. Witness Calculus use is therefore limited to deterministic exact/FST, fuzzy automata, positional BM25F, byte-slice source reads, and CSR graph operations. No Witness parsing, scope, or truth decision is routed through Jina.

## Agent connection

`mcp/agent-config.example.json` contains a single-server example. Add it to an agent's local MCP configuration when you want that agent to use the clone. Each MCP process starts its own host in stdio mode, bound to `RemoteScientificAgent`; only the 14 read/search/evidence tools are published. No live base tools, telemetry, shutdown, maintenance, or token routes are exposed.

`ORRAENIX_FDR11_CLONE_STATE_DIR` is mandatory and must name a dedicated writable clone base path. The adapter creates a `process-<adapter-pid>` subdirectory and passes that isolated path as the host state directory, so separate MCP processes do not share host state. The source snapshots and reference evidence are never watched or modified. The project MCP configuration supplies a clone-specific base path; a separate smoke base path is used for `15B-00`.

## Registered upstream evidence

- FDR-11 v01: `research:run:orraenix-foundry:fdr11-v01-a001:c98c162d71c3d0455f82` (verified, proposed, HOLD).
- FDR-11 R2: `research:run:orraenix-foundry-fdr11-v02:a001:2bd694303323e5cd67aa` (verified, proposed, HOLD).

The clone's own manifest is local and does not imply a new Library qualification or deployment authorization. A bounded local smoke gate establishes clone-local adapter/host parity only; it does not inherit or reproduce upstream R2 benchmark claims.
