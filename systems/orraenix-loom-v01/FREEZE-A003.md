# ORRÆNIX · The Loom (`orraenix-loom-v01`) · Candidate Freeze `A003`

- **Status:** `FROZEN_A003_AWAITING_POST_SOAK_FINAL_CAMPAIGN`
- **Scientific Qualification:** `HOLD` (no production cutover until post-soak campaign passes)
- **Frozen Attempt:** `a003` (prior `a001` & `a002` artifacts preserved immutable)
- **Freeze Timestamp (UTC):** `2026-12-14T21:02:22.044662+00:00`
- **Sealed Manifest:** `FREEZE-A003.json` (38,486 bytes, SHA-256 `9527c049ca9c7f4281d7feb3fc2dfd7e46f97a583bd2ba501cb2a2510bb917fb`)
- **Registered Notebook Record:** `research-run-orraenix-loom-v01-a003` (`r-orraenix-b26c7db0c9390b46b18fb765face4987fa3fe09b01216a5adea924f8589ae8fa`)
- **Registered Library Commit:** `c-lib-af1b5c081d586a246b57e18bbd7b7f111b0b9d6bc44298c60d0404b16f865608` (`verified: true`)
- **Run Record Key:** `research:run:orraenix-loom-v01:a003:af1b5c081d586a246b57` (`r-lib-af1b5c081d586a246b57e18bbd7b7f111b0b9d6bc44298c60d0404b16f865608-0`)
- **Active Staging Junction:** `D:\loom-v01-staging-a003\active` -> `D:\loom-v01-staging-a003\candidate`
- **Live Soak Guarded Unmodified:** PIDs `9888` (`python`), `54824` (`foundry-host-v11`), `28040` (`phoenix-embedd`)

No new architecture, no new features, and no `a004` run/commission were initiated during this freeze.

---

## Bundled Remaining Items (Final Post-Soak Qualification & Activation Campaign)

When the 24h Foundry soak clears, resume from this frozen `a003` baseline in one final qualification and activation campaign covering exactly these three items:

1. **`FINAL-01` — Live Foundry R2 & Shared GPU Semantic Encoder Integration**
   - Point Task 2 and cross-provider handle resolution at the real live Foundry R2 host and 768-dim GPU Jina encoder instead of the soak-isolated disposable fixture, confirming live generation-pin skew rejection and ACL enforcement.
2. **`FINAL-02` — Unloaded Release Benchmarks (`4 × 3 × 100` + `1/4/8` Concurrency Sweep)**
   - Run `python "C:\code land\orraenix-loom-v01\python\run_unloaded_3x100_bench.py"` once CPU and GPU are completely unloaded across all 4 investigations (3 independent processes × 100 iterations + `1` / `4` / `8` concurrency sweeps), measuring `p50`/`p95`/`p99` latency, complete wire bytes, failure rate, and real working-set RSS.
3. **`FINAL-03` — OS Network AppContainer Closure, Tunnel/NER Check & Production Cutover/Rollback Rehearsal**
   - Close the bare-Node raw loopback TCP gap logged in `evidence/02/a003/os-canary-evidence.json` (`bare_os_net_blocked: false`) via Win32 AppContainer / OS firewall isolation before permitting remote untrusted code execution (keep remote untrusted submission disabled until verified), run external Cloudflare tunnel / live GPU NER compatibility checks if scoped, update production adapter/tunnel SHA-256 pins cleanly, and execute the final production activation and rollback rehearsal.

---

## Frozen `a003` Release Binaries (`D:\loom-v01-target-a003\release`)

Total: **9** executables (**16,354,304** bytes).

| Binary | Bytes | SHA-256 |
|---|---:|---|
| `loom00_audit.exe` | 551,936 | `a1e8e161d4e255ee6fb6a0f38799a862e687b400df54382e0206e4f3da21b131` |
| `loom01_baseline.exe` | 489,984 | `b41358c9b8d8abd5d4dd81291822ad54c9147126b8f92d077bd9c2c311e280ac` |
| `loom02_canaries.exe` | 383,488 | `6f90cf3cf4d5bf778ae6eeb023a343ed455e0c96f6932d0f3a6ce6803acacbcd` |
| `loom02_eval.exe` | 630,272 | `e289adfb3bfa4f4db157ee9efe43b20193fa0b89f78dc5c165e0e9cb1c59e2cf` |
| `loom03_verify.exe` | 2,910,208 | `904577c80a038d91708ec48c9359858ce760c1fd2f51bd3410052d5a9eb5e10a` |
| `loom05_verify.exe` | 2,967,040 | `9ebb49b97d8c3c06dc822e5cf52af7f318ef4241f7e138a2213c8b76a18a17d4` |
| `loom06_verify.exe` | 3,048,448 | `123bdb0a65b882366cfdd33fcd2738473d90078939b68727370e44048b24dd5d` |
| `loom07_verify.exe` | 2,158,080 | `925514ef2dd21ae22458c27b13f4aed88db2fe3b6e96a1a8590dfde038189c09` |
| `loom_mcp_server.exe` | 3,214,848 | `89c6a4434f62b233a7855bbefa7cf154469dd476acd35496d936ad67d7b153c3` |

---

## Key Frozen Workspace & Evidence Anchors (`C:\code land\orraenix-loom-v01`)

Total frozen workspace files (excluding `__pycache__`, `.pyc`, `FREEZE-A003.*`): **111** files (**999,034** bytes).
Total frozen static staging files (`D:\loom-v01-staging-a003`): **11** files (**3,461,552** bytes).

| Path | Bytes | SHA-256 |
|---|---:|---|
| `Cargo.toml` | 668 | `bc4ad96799a57f9ad44bb1dbabe05260ba3067d13b903ef61652ac1e81a4ae38` |
| `Cargo.lock` | 13,466 | `a2c369b6a17e94dde5e278cbf978b6befcab56ae514d3210a84691d7da361302` |
| `.cargo/config.toml` | 79 | `92c50574df263e4342ddce2ad4817cc99245c97cdaac005b777fbbda0f834d01` |
| `DECISION.md` | 6,560 | `daa71867ab1bd51f9a6c101ef68d5a6c85ad9ebd4e075404972faf984f10c10b` |
| `evidence/LEDGER.json` | 2,282 | `ea3f3012cbda70c717e6805761577a61a7d90390f9dd04b9889e14db75f60889` |
| `evidence/07/a003/library-registration-receipt.json` | 4,229 | `bb469428f577a79956cc499e01627251cce1b557b99c3356ecc7187f72d03399` |
| `evidence/02/a003/os-canary-evidence.json` | 2,172 | `cb069dc71468bbfe2eaa93eb840cfeb3c1dfa5b4dc0919648b93df384bc21e28` |
| `evidence/03/a003/broker-and-cancel-a003.json` | 857 | `fcd5893ded2bc1169891406b7884a0a7d7c772919aa42270ec28bf845033492e` |
| `evidence/04/a003/authentic-adapters-a003.json` | 1,111 | `052a4afa47a094206698ad91a617e45d41fddb1dfcb5c3fc039cce25b080c3eb` |
| `evidence/05/a003/bench-selftest-a003.json` | 1,481 | `2c4714df9eb9417e90918cdbfc44466f3e4bf55dac84fc916d69971b952e3fd7` |
| `evidence/07/a003/outbox-a003.json` | 1,420 | `b81685c1d5fe30736139afede3db43219d98a545ffe6ec3459177bc643b65248` |
| `evidence/07/a003/catalog-diff.json` | 998 | `0a94709918ba0ca0d98ba9444440582be93c9c3637067df310a8ac76946a0850` |
| `evidence/07/a003/rollback-composed-a003.json` | 1,035 | `52c961a28e13fef1de37ec8bd1a3644522582be36d6cb9b9fdafec118a3fd70f` |

---

## Re-Verification Commands for This Frozen `a003` Tree

```powershell
cargo test --workspace --release --offline
cargo run -p loom-harness --bin loom02_canaries --release --offline
python "C:\code land\orraenix-loom-v01\python\verify_a003_cancel_and_delivery.py"
python "C:\code land\orraenix-loom-v01\python\verify_a003_adapters.py"
python "C:\code land\orraenix-loom-v01\python\run_unloaded_3x100_bench.py" --self-test
python "C:\code land\orraenix-loom-v01\python\verify_a003_outbox.py"
python "C:\code land\orraenix-loom-v01\python\verify_a003_staging_composed.py"
```

*(Note: legacy top-level `run_all.ps1` still references earlier pre-`a003` helper scripts and was preserved untouched as part of the workspace freeze.)*
