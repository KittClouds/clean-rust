---
trigger: always_on
---

# Post-Run & Post-Design Kammi Library Ingestion Rule

Upon completion of EITHER:
1. Any authorized **experiment, benchmark, developmental flight, parity run, or qualification run** in `C:\code land\clean-rust` (whether `PASS`, `FAIL`, or stopped on a verified blocker), OR
2. Any **commissioned design pack, campaign charter, protocol specification, statistical plan, or architectural seam audit** committed under `C:\code land\clean-rust\docs` or `C:\code land\clean-rust\experiments`,

run post-completion Library + Notebook ingestion and readback verification before closing out the task.

Skip this workflow for routine code edits, build/unit-test checks, read-only exploration, or casual uncommitted scratch notes/hypotheses (record casual scientific thoughts via `/mcp/notebook/v1` `notebook_write` `hypothesis`/`observation`/`scratchpad` without registering V3 nodes).

## 1. Non-Negotiable Safety & Custody Boundaries

- **No secrets or credentials:** Never ingest, quote into summaries/metadata, log, or print raw values of tokens (`worker.token`, `antigravity.token`, `custody.token`, `scorer.token`, `reader.token`), `.env`, `.pem`, `.key`, `.dpapi`, `secrets/`, `owner-hello*`, or `ProgramData\KammiV3`.
- **No sealed or custody-protected assets:** Never copy, register into research indices, or expose sealed/confirmatory inputs, blind keys, protected labels, holdouts, Stage B / R3 / 128-JEV slices, private output receipts, custody state, or blocked/sealed paths (`sealed`, `confirmatory`, `holdout`, `stage-b`, `stage_b`, `stageb`, `r3-`, `r3_`, `synthetic-sealed-panel`, `custody-v01`, `custody-v02`, `phase1-5-custody`, `custody-cutover`, `128-jev`, `blind-key`, `blind_key`, `unblind`, `protected-label`, `protected_label`).
- **No authority self-promotion & never confuse a spec with a run result:** Write strictly under `namespace: "research"` (or `namespace: "agent"` via `graph_record_pain`) with `authority_status: "proposed"`. Never write to `namespace: "custody"` or `namespace: "phoenix"`, and never set `authority_status` to `"verified"` or `"governing"` without an authorized custody ceremony. For design commissions (`DESIGN_ONLY`), use `kind: "note"` (for the commission container) + `kind: "artifact"` (for each primary deliverable), include `"design-commission"` and `"design-only"` tags, and set structured `metadata` (`record_role: "design_commission"`, `execution_authorized: false`, `design_disposition`).
- **No fabricated claims & preserve failures:** Compute `evidence_sha256` and byte counts directly from files on disk, keep `authority_status: "proposed"`, and record honest `FAIL` results, regressions, or blockers rather than omitting them.

## 2. Register Records in Live Kammi V3 (`http://127.0.0.1:4193/mcp`)

Authenticate with `Authorization: Bearer <token>` read programmatically at runtime from `%LOCALAPPDATA%\KammiV3\worker.token`, header `Host: 127.0.0.1:4193`, and `Content-Type: application/json`:

1. **`graph_upsert_node`** (`namespace: "research"`, `authority_status: "proposed"`):
   - For **executed runs**: upsert the run container (`kind: "experiment"`) capturing scope, run ID, denominators/metrics, headline results, and non-promoted disposition.
   - For **commissioned design packs**: upsert the design container (`kind: "note"`, `metadata: { "record_role": "design_commission", "execution_authorized": false, "design_disposition": "<disposition>" }`).
   - Upsert key deliverable nodes (`kind: "artifact"` or `"receipt"`) for primary reports, charters, protocols, manifests, and receipts under indexed Library roots (`C:\code land\clean-rust\docs`, `C:\code land\clean-rust\experiments`, or `D:\kammi-preservation`).
   - Set exact on-disk 64-hex `evidence_sha256` and full local Windows `source_uri` on index-eligible files (`<= 2 MiB`; `.csv <= 256 KiB`; allowed `.md/.json/.txt/.yaml/.yml/.csv/.toml`; keep `.json` counts `<= 40` per leaf folder by summarizing dense shards into compact manifests/reports) so `linked_artifact_id` resolves cleanly.
2. **`graph_record_pain`**: Record any empirical defects, failed gates, contract/timing bugs, or environment blockers (`id`, `title`, `lesson`, `tags`, `targets`).
3. **`graph_link`**: Connect lineage using directed `source_key -> target_key` edges. Because `library_trace_lineage` (`graph_traverse`) follows outgoing edges, link the container (`source_key`) -> produced deliverables (`target_key`) with `kind: "produced"`, plus `derived_from`, `part_of`, `relates_to`, or `pain_for` as appropriate.
4. **Consistency & Checkpoint**: Call `graph_verify_consistency` (verify `consistent: true`) and `graph_checkpoint`.

## 2b. Register Working Summary in Kammi Scientist Notebook (`http://127.0.0.1:4196/mcp/notebook/v1`)

For commissioned design packs and cross-conversation engineering/research handoffs, also call `notebook_write` (`note_type: "charter" | "design_doc" | "protocol" | "seam_audit"`, `access_tier: "domain_shared"`, default status `"design_pending_review"`) and `notebook_link` (`relation: "derived_from" | "specifies" | "implements"`) referencing the `research:*` key so Phoenix `DESK RESUME` and ChatGPT/Gemini Scientist agents surface pending design commissions immediately across sessions.

## 3. Verify Auto-Indexing in the Live Kammi Library (`http://127.0.0.1:4196/health`)

The permanent Kammi Link gateway (`127.0.0.1:4196`, `kammi-live-library-v01`) automatically indexes files under allowlisted Library roots (`2 s` debounce, `30 s` max wait), polls Kammi V3 `graph_stats` every `15 s` to enqueue committed `research:*` `source_uri` paths, runs full reconciliation every `15 min`, and refreshes the FOB-01 hybrid runtime in `60 s` batches.

Check `GET http://127.0.0.1:4196/health` (`live_library.enabled: true`, `watch_targets_active`) and wait briefly for the queue to settle. Only run the manual fallback rebuild if the live gateway or `live_library` watcher is offline or paused:

```powershell
& "C:\code land\clean-rust\program-infrastructure\kammi-link-v01\target\release\kammi-link-gateway.exe" --data-dir "$env:LOCALAPPDATA\KammiLinkV01" --index-library-only
```

## 4. Verify Live Searchability Before Closeout

Query `http://127.0.0.1:4196/mcp/library/v1` with Bearer auth read programmatically from `%LOCALAPPDATA%\KammiLinkV01\secrets\antigravity.token` (or active Library MCP tools) and verify:

- `library_search` retrieves the new `research:*` node(s) and newly indexed deliverable file(s).
- `library_get_record` confirms `linked_artifact_id` is populated (non-null) for deliverable nodes pointing at indexed Library files.
- `library_read_artifact` and `library_trace_lineage` (plus `library_find_pain_signals` if pain was recorded) return the expected records and lineage.

If Kammi V3 (`127.0.0.1:4193`), Kammi-Link (`127.0.0.1:4196`), or any verification call is offline or fails, state the exact incomplete/unverified step in the run closeout — never report Library ingestion as verified unless readback passed.
