# ORRÆNIX Consolidation — Isolated Rollback & Future Cutover Runbook (V01)

- **Commission:** `OWNER-GO-ORRAENIX-CONSOLIDATION-ABC-V01`
- **Live Cutover Authorization:** **NOT AUTHORIZED IN THIS CAMPAIGN** (live port `4196`, scheduled task `KammiLinkGatewayV01`, tunnel `KammiCloudflareTunnelV01`, and `%LOCALAPPDATA%\KammiLinkV01` remain untouched).
- **Rehearsed Isolated Rollback Receipt:** `receipts/PHASE-C-ROLLBACK-REHEARSAL-V01.json` (`PASS`, **`2.551 s`** total rollback time, `11/11` exact parity + `401` denial verified).

---

## 1. Frozen Release Candidate vs Frozen Incumbent Identities

| Role | Binary Path (Isolated Lab) | Size (B) | SHA-256 |
|---|---|---:|---|
| **Incumbent Gateway (Live Rollback Anchor)** | `D:\orraenix-consolidation-phase-a-20261212-v01\copy\bin\gateway.exe` *(mirrors `%LOCALAPPDATA%\KammiLinkV01\bin\kammi-link-gateway-live-bd9ee4b6242a.exe`)* | `17,800,192` | `bd9ee4b6242a317eda86555153f1561dab59046e7de5a64d4166b4b8389452a1` |
| **Combined B1–B5 Candidate Gateway** | `D:\orraenix-consolidation-phase-a-20261212-v01\target\release\kammi-link-gateway.exe` | *(see scorecard)* | `f4c3a2cc9a19994636c387dc502acd84160864075a4e4375602d7d301fa3e5bd` |
| **Combined B1–B5 Hybrid Runtime CLI** | `D:\orraenix-consolidation-phase-a-20261212-v01\target\release\kammi-hybrid-runtime.exe` | *(see scorecard)* | *(see scorecard)* |
| **Isolated Candidate Source Tree** | `D:\orraenix-consolidation-phase-a-20261212-v01\candidate-src\` | — | Self-contained copy; `C:\code land\clean-rust` untouched |

---

## 2. Rehearsed Rollback Procedure (Verified in `2.551 s` on Isolated Copy)

If the candidate is ever promoted in a future owner-authorized cutover and rollback to incumbent `bd9ee4b6242a` is required:

1. **Stop the candidate gateway task / process:**
   ```powershell
   Stop-ScheduledTask -TaskName "KammiLinkGatewayV01"
   ```
2. **Restore `CURRENT.json` to the last full base generation (before any B5 delta generation):**
   - Note: Incumbent `bd9ee4b6242a` reads full base generations (`live-20261212T200455489Z` or any compacted full base) and does NOT understand B5 `delta_overlay.phxd1` manifests.
   - Verify the target base generation's `manifest.json` SHA-256 matches `PREVIOUS.json` (or the pre-cutover backup of `CURRENT.json`), then atomically restore `CURRENT.json` (or run `kammi-hybrid-runtime.exe rollback-ops` when `PREVIOUS.json` points to the full base) and move/remove any delta-overlay directories under `generations/` created during the trial.
   - The base generation itself is **strictly immutable** (never modified by B5 delta publications).
3. **Restore the scheduled task launcher (`KammiLinkGatewayV01`) to incumbent `bd9ee4b6242a`:**
   - Ensure `-CandidateExe` points to `%LOCALAPPDATA%\KammiLinkV01\bin\kammi-link-gateway-live-bd9ee4b6242a.exe` and `-ExpectedSha256` equals `bd9ee4b6242a317eda86555153f1561dab59046e7de5a64d4166b4b8389452a1`.
4. **Start the incumbent gateway and verify health, auth boundary, and readback:**
   ```powershell
   Start-ScheduledTask -TaskName "KammiLinkGatewayV01"
   Invoke-RestMethod "http://127.0.0.1:4196/health"
   # Confirm unauthenticated /mcp/library/v1 returns HTTP 401 and golden query matches bit-for-bit.
   ```
5. **Reconcile any edits made during the candidate trial:**
   - The incumbent's startup reconciliation (`reconcile_on_start: true`) will re-scan allowlisted roots into `library_index.sqlite` and trigger a standard full hybrid refresh on the next `60 s` batch cycle if any files changed during the trial.

---

## 3. Prerequisites for a Future Owner-Authorized Live Cutover

1. Owner explicitly reviews `reports/CONSOLIDATION-ABC-FINAL-REPORT-V01.md` and `receipts/CONSOLIDATION-ABC-SCORECARD-V01.json` and issues a separate live-cutover authorization.
2. Merge the isolated `candidate-src` changes cleanly back into `C:\code land\clean-rust\program-infrastructure\{kammi-hybrid-runtime,kammi-link-v01}` (preserving uncommitted local `orraenix_gemini_bridge` work) and produce a signed/hashed release binary in `%LOCALAPPDATA%\KammiLinkV01\bin\`.
3. Retain `kammi-link-gateway-live-bd9ee4b6242a.exe` and a backup of `CURRENT.json` side-by-side for `< 3 s` instant rollback.
4. Note regarding Kammi V3 poller (`v3_loop`): `KammiV3LocalGraphDaemon` is already Disabled (Kammi V3 retired 2026-12-12); passing `--no-v3-bridge` on cutover eliminates redundant 15 s localhost poll errors without affecting any active Library, hybrid, OAuth, Pager, or Notebook route.
