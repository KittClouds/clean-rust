# ORRÆNIX · The Foundry — Cutover Decision (FDR-11)

**Campaign:** `orraenix-foundry-fdr11-v01`  
**Qualification:** `HOLD` | **Authority:** `proposed` | **Review Kind:** `exploratory_ai_only`

## Recommendation: **STAGED RC READY FOR OWNER REVIEW & 24H SOAK — DO NOT CUT OVER LIVE PRODUCTION YET**

All **critical and high-priority engineering defects** uncovered in the FDR-10 audit have been repaired, verified, and packaged as an isolated, launchable Release Candidate (`foundry-host-v11.exe` + release `phoenix-library-shell.exe` + 66-tool `workbench_fdr11_rc.py`).

### Summary of Closed Audit Seams

| FDR-10 Audit Finding | FDR-11 Resolution | Verified Evidence |
|---|---|---|
| First Breath disconnected (256-dim deterministic) | Connected live 768-dim GPU Jina (`orraenix-r03-first-breath-v01`, `phoenix-embed/jina-embeddings-v5-text-nano-retrieval`) | `514` live encodings, `0` redundant E1 calls on body edit, re-encode on sig edit, outage queue + recovery verified |
| Missing ORRÆA source directory | Mounted real `C:\code land\orraea-grand-foundation-v01\experiments\orraea-grand-foundation-v01\crates` | `47` files, `2,966` symbols indexed (`orraea-arena/foundation/mind/recall`) |
| Symbol ID desync across lanes | Unified revision-bound `CanonicalSymbolId` across Chrysalis/GENESIS/First Breath/Pharos | Identical `5f8cf6ed43210d15` returned across all 6 modes (`exact`/`fuzzy`/`lexical`/`semantic`/`hybrid`/`adaptive`) |
| Post-retrieval permission checks | Pre-open protected-path exclusion + pre-scoring lexical/semantic + pre-traversal CSR graph ACLs | `14/14` tools deny `DeniedAgent`; restricted graph intermediate `B` rerouted to `D`; mid-session revocation invalidates current, historical & cursors |
| No live continuous watcher loop | OS-native `notify::RecommendedWatcher` (`ReadDirectoryChangesW`) inside `foundry-host-v11.exe` | Disk save visible direct + MCP without restart; Pause/Resume/`A->B->A`/Python indent verified; **`0.0%` idle CPU** |
| Desktop reader capped at 400 lines / 16 KiB & explorer capped at 40 files | Added `Prev 40`/`Next 40` pagination, `PREV CHUNK`/`NEXT CHUNK`/`GO LINE` cursor paging, monotonic req-ID stale-reply rejection, graph edge -> witness navigation | `124/124` `phoenix-shell` tests PASS (`+3` new Foundry v11 tests) + `--release` build |
| Pharos `O(|E|)` full-edge scan | Replaced with CSR `outgoing_slice` & `incoming_ids_slice` + O(1) seed hash index | **`670.6×`** fewer edges visited (`2.49M -> 3,710`), **`21.4×–23.3×`** faster p50 (`0.067 ms`) |
| Hardcoded archaeology examples | Real disk crawler over `380` campaigns with BOM-safe SHA-256 chain recomputation | `28` verified SHA-256 chains, unseen `memorphosis` grounded, nonexistent returns `evidence_unavailable` |
| Unreclaimed GENESIS edit slots | Reclaimable `free_slots` pool | `100,000` edits -> `1` allocated slot, `99,999` reclaimed, `0.0 MiB` memory delta |
| Live Workbench 52-tool parity | `workbench_fdr11_rc.py` preserves ALL 52 live tunnel tools + 14 Foundry = **66 tools** (and 38+14=52 stdio) | `0` collisions, `verify_pins()` PASS, matched MCP p95 `0.53–10.42 ms` across 3 runs |

### Remaining Conditions Before Live Production Cutover

1. **Owner Interactive Visual Sign-Off:** Launch `Start-Foundry-FDR11-RC.ps1` and inspect the Foundry sidebar pagination, chunked source reader past line 400, and WGPU CSR graph witness navigation interactively.
2. **24-Hour Wall-Clock Soak:** Leave the isolated `foundry-host-v11.exe --watch --use-live-jina` running for a real 24-hour window (`PENDING` — never fabricated).
3. **Optional Tier 2 Warm Reopen Follow-On:** Tier 1 warm reopen is `145.6 ms` (`< 2 s` PASS); Tier 2 multi-repo (`48,239` edges) is `3.65 s` unloaded. Decide whether to persist `FDR06GRP` mmap directly on warm reopen before full 63-root cutover.
4. **Live Tunnel Pin Ceremony (Owner-Only):** Only after conditions 1–2 pass, update the owner-pinned `D:\orraenix-workbench-r02\serve-workbench-tunnel.py` manifest under a dedicated cutover ceremony.
