# FDR-11 R2 · Cutover Decision

**Campaign:** `orraenix-foundry-fdr11-v02`  
**Recommendation:** **`HOLD`** *(Engineering Repairs Verified — Awaiting 24h Wall-Clock Soak & Owner GUI Sign-Off Before Any Production Cutover)*  
**Review Kind:** `exploratory_ai_only` | **Authority:** `proposed`

---

## 1. Summary Judgment

Every code, security, durability, unattended semantic recovery, warm-reopen latency, and desktop/MCP integration defect identified in `# Foundry R11 candidate review · 2026-12-14` has been fixed in isolated R2 workspaces and verified end-to-end with raw failure checks, fault injection, and real multi-repo measurements:

| Gate Category | Outcome | Verified Evidence |
| --- | --- | --- |
| **Fix 1 · Host-bound identity & Admin isolation** | **PASS** | Unbound denied, spoofed `"authenticated_principal"` ignored (`conflicting_metadata_ignored: true`), `denied-agent` & `website-agent` restricted across all 14 tools, `__telemetry`/`__shutdown` restricted to `DesktopOwner`, `--stdio` bound by `--bind-principal` |
| **Fix 2 · Private edits & `Unknown` isolation** | **PASS** | Pre-startup, live save, warm reopen, cold rebuild, branch switch, and `Unknown` non-Git all enforce `WorkingStateClass` (`Committed` only for restricted; positive engineering reads always pass) |
| **Fix 3 · Persist before ack & fail-closed revocation** | **PASS** | Temp-write/sync/rename fault injection + fail-closed revocation + `child.kill()` crash parity (`exact_match: true`, zero duplicate deliveries) |
| **Fix 4 · Unattended semantic recovery (`>256`)** | **PASS** | `310` queued offline / `754` persisted across restart / `24` drain batches / `300` unique texts encoded once each with supersede & delete pruning + bit-exact native & MCP parity against cold rebuild |
| **Warm Reopen `< 2.0 s` Tier 2 Target** | **PASS** | **`1,327.23 ms` (`1.33 s`)** warm reopen to first answer across `267` files (`12,032` symbols), `6/6` held-out Hit@10, `5/5` comparator faults caught |
| **Desktop (`125/125`) + 66-Tool MCP + Live 768-dim GPU Jina** | **PASS** | `live_jina_768_gpu` (768 dim), single shared host PID `16328`, paging `>40`, reader `>400` lines / `>16 KiB` + Back/Forward, graph witness spans, `verify_pins()` `true` (`21/21` live pins intact) |
| **FDR-10 Rollback Rehearsal** | **PASS** | Prior binary `C:\foundry-fdr10-target\release\foundry-host.exe` launch, source query, and denied principal verified |

---

## 2. Explicit Hold Gates (Not Yet Completed — Honest Status)

1. **`PENDING` · Unattended 24-Hour Wall-Clock Soak on Frozen R2 Binary Hashes:** Short-window runs (`3` independent Tier 2 runs, `PrivateBytes` `501.6–503.6 MiB`) passed, but a real 24-hour wall-clock soak against the exact frozen R2 binaries in [RELEASE-FREEZE-V11-R2.json](../manifests/RELEASE-FREEZE-V11-R2.json) has not elapsed and is **not** simulated or claimed.
2. **`PENDING` · Owner Visual GUI Sign-Off:** `phoenix-library-shell.exe` (`61,162,496` bytes) compiled cleanly (`125/125` tests) and its live backend IPC + paging + reader + graph witness + single-host PID paths passed programmatically, but interactive GPUI rendering and human visual UX require owner sign-off via [Start-Foundry-FDR11-RC.ps1](../Start-Foundry-FDR11-RC.ps1).

**Recommendation remains `HOLD` until those two external human/time gates complete cleanly against the frozen R2 hashes.**
