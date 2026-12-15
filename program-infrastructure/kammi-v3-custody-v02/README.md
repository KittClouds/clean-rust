# Kammi V3 Custody Hardened Successor (`kammi-v3-custody-v02`)

Isolated zero-elevation custody successor to frozen `kammi-v3` (`program-infrastructure/kammi-v3` remains untouched). Implements Phases 2–4 and all four security qualification controls:

1. **Windows Hello Signing Consent (`webauthn.dll` ECDSA P-256 `-7` or RSASSA-PKCS1-v1_5 SHA-256 `-257` + `UV=1`):**
   - `kammi-owner-sign register-hello` enrolls a non-resident platform Windows Hello credential (`[-7, -257]`, supporting both TPM hardware P-256 and Software Windows Hello KSP RSA-2048+ SHA-256) and writes only public metadata (`owner-hello-public.json`; zero private key on disk).
   - `kammi-owner-sign sign-hello-promote` / `sign-hello-score-sealed` render a human-readable summary derived directly from the exact payload on an interactive console (`AUTHORIZE` confirmation required before prompting Windows Hello) and bind `clientDataJSON.challenge` to `SHA256(canonical_signing_bytes)`.
   - `kammid --owner-pubkey-file <protected-path>` (or `--owner-pubkey webauthn-p256:...` / `webauthn-rs256:...`) verifies ECDSA P-256 / RS256 (`ring`) + `UP=1` + `UV=1`, and rejects `SignerAssurance::TestKeypairOnly` unless `--allow-test-signer` is explicitly set.
2. **Crash Consistency (`custody/tx_wal.jsonl` & Panel Lifecycle `Sealed -> Authorized -> Consumed -> Finalized`):**
   - Idempotent write-ahead intent/commit log (`Started` -> `Committed`) replayed cleanly on `KammiGraphStore::open`, tolerant of trailing torn EOF writes; aborted scoring preserves `Consumed` status across restarts (`graph_panel_status`).
3. **Artifact Race Resistance:**
   - `research_hash_artifact` opens files on Windows with `FILE_FLAG_OPEN_REPARSE_POINT` + `FILE_SHARE_READ`, verifies live kernel handle identity and final path (`GetFinalPathNameByHandleW` + pre/post `GetFileInformationByHandle`), and rejects `..` traversal and NTFS junctions.
4. **Strict Scorer Containment & G9 Secret Hardening:**
   - `PrincipalRole::Scorer` cannot invoke raw `graph_upsert_node` or `graph_link`; `scorer_record_receipt` and `scorer_verify_claim` require an active Owner-signed `ScoreSealed` authorization (`custody/authorized_panels.jsonl`) matching exact `(panel_id, dataset_sha256, scorer_binary_sha256, scorecard_sha256, config_sha256)` and `authorized_target_keys`.
   - `kammid` and `kammi-mcp` load bearer secrets from protected files (`--*-token-file` / `KAMMI_V3_*_TOKEN_FILE`) or environment variables and reject raw CLI bearer-token flags.

## Offline Build & Verification

```powershell
cargo clippy --manifest-path "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02\Cargo.toml" --workspace --all-targets --offline -- -D warnings
cargo test --manifest-path "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02\Cargo.toml" --workspace --offline
cargo build --manifest-path "c:\code land\clean-rust\program-infrastructure\kammi-v3-custody-v02\Cargo.toml" --release --offline
```
