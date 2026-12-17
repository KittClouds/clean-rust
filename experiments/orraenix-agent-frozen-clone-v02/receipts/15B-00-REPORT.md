# 15B-00 — Frozen Clone Isolation Smoke

**Disposition:** PASS, bounded local smoke only  
**Package:** `orraenix-agent-frozen-clone-v02`  
**Candidate:** FDR-11 R2 host, unchanged binary  
**No benchmarks, protected evaluation, or semantic evaluation were run.**

## Preflight repairs

The registered v01 package remains unchanged. Its adapter passed `--use-live-jina` even though the host defaults live Jina on, forwarded the public `orraenix_` tool names to a host dispatch table that expects unprefixed names, and left `codebase_peek` on the host's adaptive search default. The v02 adapter fixes these seams by:

- Requiring `ORRAENIX_FDR11_CLONE_STATE_DIR`, then placing each adapter process in its own child state directory.
- Passing `--fixture-embed`; never passing `--use-live-jina`.
- Translating MCP tool names to the host's unprefixed dispatch names.
- Restricting `codebase_search` and `codebase_peek` to `exact`, `fuzzy`, and `lexical`; omitted mode is explicitly `lexical`; semantic, hybrid, and adaptive requests are rejected before host dispatch.
- Mounting only the frozen local `clean-rust`, `orraea`, and `phoenix` snapshots and the clone's local reference-evidence directory.

## Attempt 02 result

The adapter-launched host completed the bounded MCP sequence in 6.147 seconds. The public MCP catalog exactly matched the frozen 14-tool catalog. The runtime returned successful host responses for discovery, status, exact/FST search, fuzzy automata search, lexical positional BM25F search, byte-slice source read, CSR references, and lexical-default peek. The returned 128-byte source slice matched the frozen local file bytes. Explicit semantic requests to both search and peek were rejected by the adapter.

The runtime status did not report a live Jina backend. Watcher and recovery worker were off. The host process exited when the adapter closed; no resident host remains.

Attempt 01 is retained as limited preliminary evidence. Attempt 02 adds the omitted peek-route check and is the final 15B-00 smoke receipt.

## Boundaries and limitations

The clone has 208 committed snapshot files (120 `clean-rust`, 29 `orraea`, 59 `phoenix`). The upstream R2 report describes a 267-file owner-visible benchmark corpus and does not provide a per-file benchmark-input manifest. This smoke does not establish that the two file sets match, and it makes no claim to reproduce upstream benchmark results.

Only the tool catalog and the routes listed above were exercised; this is not a complete 14-operation qualification. No live Workbench, Hall, Liber, or Phoenix NER route was configured or called. Upstream R2's 24-hour soak and owner visual GUI sign-off remain pending; the clone remains proposed and unqualified.
