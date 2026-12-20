# Kammi Live Library: evidence report

**Campaign:** OWNER:GO · Kammi Live Library (2026-11-29).

**Review status:** AI-only. One agent ran the automated harnesses. Nothing here has been
human-adjudicated or independently verified. These are proposed engineering results; they confer
no research authority.

**Deployment status:** the candidate is built and qualified, but **not deployed**. The permanent
gateway (PID 42220, `127.0.0.1:4196`), the live V02 Library (`:4193`) and the operational hybrid
store were not modified.

## Candidate

| Item | Value |
|---|---|
| Gateway binary | `D:\cargo-targets\kammi-live-library-v01\release\kammi-link-gateway.exe` |
| SHA-256 | `e13579cd4d1f895a19d07cf95e2febff4e0d8d76cb8438666b153295fbfe1b41` |
| Scratch V03 used for registration tests | `kammid` `78cd86be…1537` (synthetic tokens, scratch data) |
| Tests | kammi-link-v01 workspace 45/45 · kammi-hybrid-runtime `--lib` 11/11 · live-library lifecycle suite 4 consecutive clean runs |
| Lint | `clippy -D warnings` clean on every changed kammi-link crate. kammi-pager (unchanged) and two older hybrid `service.rs` sites carry earlier warnings. |

## Attempts (all kept)

| Attempt | Binary | Result | Notes |
|---|---|---|---|
| Qualification r1 | `8523cf4d…` | **FAIL** 28/29 | The only failing check was a harness defect: its expected library tool list omitted `connector_whoami` and `board_ping`. Both were already on the library surface before this work (confirmed from the reconstructed pre-change source). Kept as a failed attempt; the verdict was not rescued. |
| Qualification r2 | `8523cf4d…` | PASS 29/29 | Corrected expectation only. Superseded because the binary changed after scale r1. |
| Scale r1 | `8523cf4d…` | Finding | **Self-sustaining vault rescan loop.** Reading the WAL-mode Phoenix policy database rewrites its `-shm`, which re-triggered a rescan every ~2 s: 180 events and 62 batches per 120 s idle, 0.44% CPU. Also exposed that pure trailing debounce can starve a file rewritten more often than every 2 s. |
| Qualification r3 | **`e13579cd…`** | **PASS 29/29** | Includes three fixes: vault `-shm` filter, a 30 s max-wait bound on debounce, and synchronous watcher suspension. Each has a regression test. |
| Scale r2 | **`e13579cd…`** | see below | Real roots, read-only, throwaway catalog. |

Receipts are in `receipts/`:
- `KAMMI-LIVE-LIBRARY-QUALIFICATION-r1.json` (`e35a7365…04c2`)
- `KAMMI-LIVE-LIBRARY-QUALIFICATION-r2.json` (`6b58dafa…0bce`)
- `KAMMI-LIVE-LIBRARY-QUALIFICATION-r3.json` (`79ff95c6…8990`)
- `KAMMI-LIVE-LIBRARY-SCALE-r1.json`
- `KAMMI-LIVE-LIBRARY-SCALE-r2.json`

## Qualification r3: owner-selected configuration (2 s / 60 s / 15 min)

The run used a synthetic corpus of 120 seeded notes plus generated writes, the real
EmbeddingGemma-300M Q4 model, a scratch hybrid store, and a separate gateway on `:4198`.

| Requirement | Result |
|---|---|
| File creation → lexically searchable (20 files) | p50 **1.85 s**, p95 1.88 s, max 2.03 s |
| Modification (old text gone, new searchable; 10 files) | p50 2.03 s, max 2.05 s |
| Deletion (5) / rename (5) / atomic replace (5) | all ≈ 2.0 s |
| Directory rename and delete | 2.0–2.1 s |
| Simultaneous agent writes | 8 writers × 20 files × 3 revisions, plus a contended shared file. 488 writes in 0.26 s; converged 1.9 s later; **0 lost, 0 stale** |
| Missed events | 5 changes made while the watcher was suspended stayed invisible. The reconcile request fixed all 5 (`missed_event_corrections = 5`) in 110 ms. |
| V3 registration-triggered indexing | With the watcher suspended, registering an artifact in scratch V03 made the file searchable in **10.1 s** (15 s poll). Freshness records `source=v3_registration` and the actor `… by qual-live-agent`. |
| Hard kill inside the debounce window | 31 queued events replayed on restart without a reconcile; all 30 files searchable 1.6 s after restart |
| Hard kill mid hybrid build | CURRENT unchanged; one `.staging` left. After restart: dirty flag resumed, staging cleaned, new generation published in 20.7 s and served |
| Semantic freshness | Event → hybrid-searchable: p50 **49.9 s**, max 54.0 s (5 tracked documents). Across all 271 tracked changes: p50 37.7 s, p95 87.7 s; events landing during a build wait for the next batch. |
| Retrieval during build and swap | 30 hybrid probes across a build: **0 failures**, two generations served, swap without error. Latency p50 37 ms; p95 1.56 s and max 1.62 s while embedding (see limits). |
| FOB-01 embedding reuse | Refresh after changes: 384 of 578 spans reused, 194 newly embedded. Build 11.1 s wall, 88.8 s CPU. |
| Protected data | Credential-shaped, sealed-path and unsupported-extension files never appeared in lexical or hybrid results |
| Admin interface | No token 401 · `board:read` token 403 · proxied 403 · `library:admin` 200. OAuth refuses any `library:*` scope (unit test). |
| MCP compatibility | Library tool surface identical to the pre-change source; custody namespace still denied; `/health` block path-free |
| Final consistency | Final reconcile found 0 divergences |
| Resources | Idle 60 s: **0.05% of one core**, 0 watcher events, 319 MB working set with the embedder resident. Peak 384 MB sampled, 454 MB self-reported. First cold hybrid build: 360 spans in 25.8 s, 207 s CPU (all cores). |

## Scale r2: real Library roots

Run on `:4197` against the default roots (docs, experiments, preservation and the Phoenix sandbox
vault), with no hybrid runtime and no V3 bridge, and a throwaway catalog deleted afterwards.

| Measure | Scale r1 (`8523cf4d`) | Scale r2 (`e13579cd`) |
|---|---|---|
| Cold full index into an empty catalog | 8,801 files / 361 MB in 469 s | 8,801 files / 361 MB in **356 s** (CPU mostly kernel I/O; peak WS 28 MB) |
| Steady-state reconcile (everything unchanged) | 5.1 s, 0 corrections | **5.2 s, 0 corrections**. At the 15 min interval that is ≈ 0.6% duty |
| Idle 120 s: watcher events / batches | 180 / 62 (**vault self-trigger loop**) | **0 / 0** |
| Idle CPU / working set | 0.44% of one core / 31 MB | **0.026% of one core / 25 MB** |

The permanent gateway keeps its existing catalog, so cutover pays the steady-state reconcile
(≈ 5 s), not the cold index.

## Known limits (unchanged by this work)

- **ORT uses all cores.** ONNX Runtime's intra-op pool is sized to every core inside the canonical
  `phoenix-embed` crate, and new-span embedding shares the serving session. Retrieval stays
  available during a build, but a hybrid query can wait up to about one 32-span batch (≈1.5 s
  here).
- **Lazy first query.** A cold hybrid runtime lazy-loads on its first query, as the existing
  contract requires. Only warm runtimes are hot-swapped ahead of queries.
- **Dotted directory names.** A renamed directory whose name contains a dot is dropped by the
  I/O-free filter, because it looks like a file with an unindexed extension. The next reconcile
  (≤ 15 min) corrects it.
- **V3 trigger latency** is bounded by the 15 s poll interval. The V02/V03 daemons have no push
  channel.

## Operational finding (pre-existing)

The permanent gateway currently runs as a child of a Codex PowerShell session started on 11/28,
not under its scheduled task (`KammiLinkGatewayV01`, last result `0xFFFFFFFF`). It would not
survive a reboot or that shell closing. The SCM service cutover script addresses this.

## Not done (owner decisions)

1. **Cutover.** Run `scripts/Install-KammiLiveLibraryGatewayService-v01.ps1` elevated:
   - pass `-ExpectedCandidateSha256 e13579cd…1b41`;
   - enter the service account password in the Windows dialog.

   The script stops only the verified predecessor PID, installs service `KammiLinkGatewayV01`
   (delayed auto start, restart on failure), verifies, and rolls back automatically. It creates the
   first `live-*` operational generation; FOB-01 `gen-0005`/`gen-0006` are retained and never
   pruned.
2. **Library registration.** This evidence was registered through the existing V02 Worker route;
   see `receipts/KAMMI-LIVE-LIBRARY-LIBRARY-REGISTRATION-*.json`.
