# Kammi V3 Zero-Elevation Custody Architecture (`kammi-v3-custody-v02`)

**Status:** Design Specification & Isolated Offline-Qualified Implementation  
**Baseline Frozen Daemon (UNMODIFIED):** `program-infrastructure/kammi-v3` (`17` files sealed by `phase1-frozen-daemon-manifest-v01.json`, `manifest_sha256 = e2f88c02164dc1a67f8421c489d00ff6d6be8ba852efa8414f04e6b1ad97b943`, binary `C:\Program Files\KammiV3\bin\kammid.exe`, `sha256 = 15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554`).

---

## 1. Operational Baseline & Problem Statement

As of the `2026-11-26` identity and custody cutover:
- Live daemon `kammid.exe` runs as `DESKTOP-N8K3I16\KammiV3Worker` (`S-1-5-21-1437352242-3184704396-2143392977-1013`), holding exclusive writer lock over `D:\kammi-v3-data`.
- `kammi-v3-core` and `kammid` already separate HTTP/MCP bearer roles (`Reader`, `Worker`, `Reviewer`, `Custody`), capping Worker writes to `AuthorityStatus::Proposed` inside `research` and `agent` namespaces and denying all `custody_*` tools (`-32003`).
- Routine Admin PowerShell elevation remained necessary only for two structural reasons:
  1. All three bearer tokens (`reader_token`, `worker_token`, `custody_token`) were stored together inside Admin/SYSTEM/`KammiV3Worker`-ACL `C:\ProgramData\KammiV3\server\tokens.json`, leaving normal user (`shuga`) sessions with only `reader_token`.
  2. Confirmatory scoring reads sealed directories owned by Admin, while post-qualification promotions required reading `custody_token` from Admin-protected storage.

---

## 2. Four-Phase Architecture (Preserving Trust Boundaries)

### Phase 1 — Split the Token File by Trust Boundary (`0` Rust changes)
Eliminates ~90% of Admin PowerShell scripts while preserving every process/custody boundary:
- Keep `custody_token` exclusively inside `C:\ProgramData\KammiV3\server\custody.token` with inheritance disabled (`SYSTEM:F`, `Administrators:F`, `KammiV3Worker:R`, explicit absence/denial of `shuga`).
- Separate `reader_token` into `C:\ProgramData\KammiV3\server\reader.token` so `KammiV3ReaderGateway` retains its isolated read-only capability without gaining Worker mutation rights.
- Export `worker_token` to user-scoped `%LOCALAPPDATA%\KammiV3\worker.token` (`shuga:F`, `SYSTEM:F`, `Administrators:F`, inheritance disabled) and keep a server copy in `C:\ProgramData\KammiV3\server\worker.token` (`KammiV3Worker:R`).
- Update `C:\ProgramData\KammiV3\Run-KammiV3.ps1` (with timestamped backup & `-Rollback` path) to load `custody.token`, `reader.token`, and `worker.token` independently, retiring the monolithic `tokens.json` secret file.
- Result: normal `shuga` AI sessions and scripts can call `graph_upsert_node`, `graph_link`, `graph_supersede`, `graph_record_pain`, and `graph_checkpoint` in `research`/`agent` namespaces (`Proposed` only) with zero UAC prompts, while `shuga` still gets `ACCESS_DENIED` on `custody.token`, `Run-KammiV3.ps1`, `kammid.exe` process memory, and `-32003` on any `custody_*` or `Verified`/`Governing` mutation.

Package location: `program-infrastructure/kammi-v3-qualification-v01/token-split-v01/`.

---

### Phase 2 — Server-Side Evidence Hashing & Pending Promotion Queue (`kammi-v3-custody-v02`)
Eliminates manual Admin hashing scripts and fragile `content_sha256` ambiguity:

1. **Fix 1 — Full Canonical `promotion_digest` (Closes Content-Omission Gap):**
   - Frozen `kammi-v3-graph` v1 computed `content_sha256` over `(key, title, summary, evidence_sha256, canonical_metadata)` — omitting `namespace`, `kind`, `tags`, and `source_uri`.
   - `kammi-v3-custody-v02` retains existing `content_sha256` field serialization for full backward compatibility with `D:\kammi-v3-data`, and adds canonical `promotion_digest` (SHA-256 over deterministic JSON / tagged record covering `key`, `namespace`, `kind`, `title`, `summary`, `tags`, `evidence_sha256`, `source_uri`, and recursively sorted-key canonical `metadata`).
   - Any signed promotion grant or promotion-request edge MUST pin `promotion_digest` (plus `evidence_sha256`), guaranteeing that changing `kind`, `tags`, `source_uri`, `title`, `summary`, or `metadata` after review invalidates promotion.

2. **Fix 2 — Strict `custody_*` Prefix Firewall Preserved:**
   - All `custody_*` tool names remain **Custody-only** (`PrincipalRole::can_invoke_tool` denies `Worker`, `Reader`, `Reviewer`, and `Scorer` on any `custody_*` prefix).
   - Worker-facing preparation tools use non-`custody_*` names:
     - `research_hash_artifact` (`Worker | Custody`): canonicalizes input path inside explicitly configured read-only `--artifact-allowlist-dir` roots (`KAMMI_V3_ARTIFACT_ALLOWLIST_DIRS`, default **empty = fail-closed**), walks path components rejecting any symlink / NTFS junction / reparse point (`symlink_metadata().file_type().is_symlink()` and Win32 `FILE_ATTRIBUTE_REPARSE_POINT`), reads bytes, and returns `{ sha256, bytes, canonical_path }`.
     - `research_request_promotion` (`Worker | Custody`): validates that the target `Proposed` node has a valid 64-hex `evidence_sha256`, computes its exact `promotion_digest`, and records an idempotent non-authoritative promotion request (`metadata["promotion_request"]` + `AuthorityStatus::Proposed` preserved). It can NEVER promote a node.
     - `graph_list_pending_promotions` (`Reader | Worker | Reviewer | Custody | Scorer`): returns active `Proposed` nodes carrying bound `evidence_sha256` (optionally filtered to explicit promotion requests) together with each node's `promotion_digest` and `content_sha256`.

---

### Phase 3 — Least-Privilege Scorer Principal & One-Shot Sealed Panels
Eliminates interactive Admin launches during confirmatory evaluation without exposing Owner/Custody authority:

3. **Fix 3 — Dedicated `PrincipalRole::Scorer` + Persistent One-Shot Panel Consumption:**
   - **Least-Privilege `Scorer` Role** (`KAMMI_V3_SCORER_TOKEN` / `--scorer-token`):
     - Allowed **only** read tools (`graph_get_node`, `graph_search`, `graph_traverse`, `graph_stats`, `graph_verify_consistency`, `graph_contradictions`, `graph_query_pain`, `graph_list_pending_promotions`, `phoenix_snapshot`) and two tightly scoped scorer write paths:
       - `scorer_record_receipt` (or `graph_upsert_node` restricted strictly to `namespace == Namespace::Custody`, `kind == NodeKind::Receipt`, `key` prefix `"custody:scoring_receipt:"`, `authority_status == AuthorityStatus::Verified`, and `metadata` carrying verified `panel_id` + `artifact_sha256`);
       - `scorer_verify_claim_edge` / `graph_link` restricted strictly to `EdgeKind::VerifiedBy` originating from a `custody:scoring_receipt:` node.
     - Explicitly **denied** from minting `NodeKind::Grant`, `AuthorityStatus::Governing`, writing `research`/`agent`/`phoenix` nodes, calling `custody_promote`, `custody_grant`, `custody_supersede`, or calling `research_request_promotion`.
   - **One-Shot Sealed Panel Retirement (`consumed_panels`):**
     - `KammiGraphStore` persists consumed `panel_id`s durably on disk (`consumed_panels.jsonl` fsynced before completing scoring, distinct from graph user records so `verify_consistency` stays invariant and surviving daemon restarts).
     - Attempting to score or execute a `score_sealed` grant for an already consumed `panel_id` fails closed (`PanelAlreadyConsumed`), preventing p-hacking or panel reuse even by a compromised scorer process.

---

### Phase 4 — Cryptographic Owner Capability Grants (`webauthn.dll` Windows Hello ES256/RS256 & Ed25519) Over Loopback HTTP
Eliminates Admin PowerShell for custody promotion once signed with human Owner consent:

4. **Fix 4 — Windows Hello Human Signing Consent (`webauthn.dll`), Crash WAL, TOCTOU Locking & Grant-Bound Scorer Containment:**
   - **Signing Consent (Windows Hello Native FIDO2):**
     - `kammi-owner-sign register-hello` enrolls a non-resident platform Windows Hello credential via Windows `webauthn.dll` (`WEBAUTHN_MAKE_CREDENTIAL_OPTIONS_VERSION_3`, `b_require_resident_key = 0`, `WEBAUTHN_AUTHENTICATOR_ATTACHMENT_PLATFORM`, `WEBAUTHN_USER_VERIFICATION_REQUIREMENT_REQUIRED`), offering `ES256 (-7)` and `RS256 (-257)` so both hardware-TPM ECDSA P-256 and Software Windows Hello KSP RSA-2048+ SHA-256 enroll cleanly, and saves **only public credential metadata** (`owner-hello-public.json`; zero private seed on disk).
     - Each grant (`sign-hello-promote`, `sign-hello-score-sealed`) renders a human-readable authorization summary derived directly from the exact `OwnerGrantPayload` on an interactive console (`AUTHORIZE` confirmation required) before triggering Windows Hello verification (PIN/biometric) bound to `SHA256(canonical_signing_bytes)` inside `clientDataJSON.challenge`.
     - `kammid` (`--owner-pubkey-file <protected-path>` or `--owner-pubkey webauthn-p256:...` / `webauthn-rs256:...`) verifies ECDSA P-256 / RS256 signatures (`ring`), `UP=1`, AND **`UV=1`**, checks full `clientDataJSON` (`type`, `challenge`, `origin`, `crossOrigin`) and `rpIdHash` / `credential_id`, and rejects `SignerAssurance::TestKeypairOnly` unless explicit `--allow-test-signer` is enabled.
   - **Crash Consistency (`custody/tx_wal.jsonl` & Panel Lifecycle):**
     - `execute_signed_grant` and `scorer_record_sealed_receipt` append `CustodyTxRecord::Started` (`sync_all()`) before mutating `consumed_nonces.jsonl`, `consumed_panels.jsonl`, `authorized_panels.jsonl`, `finalized_panels.jsonl`, `mentedb-storage`, or `mentedb-graph`, then append `Committed`.
     - Explicit lifecycle stages (`PanelLifecycleStage`: `Sealed -> Authorized -> Consumed -> Finalized`, queryable via `graph_panel_status`): once `ScoreSealed` crosses execution authorization, aborted scoring stays `Consumed` across restarts and blocks duplicate `ScoreSealed` retries.
     - `KammiGraphStore::open` ignores trailing torn EOF lines and idempotently rolls forward any uncommitted `Started` intents.
   - **TOCTOU Race Resistance (`hash_allowlisted_artifact`):**
     - On Windows, opens files exclusively for read sharing (`FILE_SHARE_READ`) with `FILE_FLAG_OPEN_REPARSE_POINT`, inspects live open handle identity and canonical path (`GetFileInformationByHandle`, `GetFinalPathNameByHandleW`), checks intermediate directory components and rejects `..` traversal, and re-verifies `(volume_serial, file_index, file_size)` after hashing.
   - **Strict Grant-Bound Scorer Containment:**
     - `PrincipalRole::Scorer` is denied raw `graph_upsert_node` and `graph_link`.
     - `ScoreSealed` grants require non-empty `authorized_target_keys` (`research:*` only) plus full execution identity `(panel_id, dataset_sha256, scorer_binary_sha256, scorecard_sha256, config_sha256)` persisted into `custody/authorized_panels.jsonl`; `scorer_record_receipt` and `scorer_verify_claim` fail closed unless all 6 components match the active grant and unfinalized `panel_id`.
   - **Signed Grant Envelope (`kammi-v3-grant/v1`) & Secret Hardening:**
     - `OwnerGrantPayload` carries `grant_id`, `action` (`promote` | `score_sealed`), `nonce`, `issued_ms`, `exp_ms`, `signer_assurance`, `reason`, plus action-specific targets (`expected_promotion_digest`, `expected_evidence_sha256`, `panel_id`, `dataset_sha256`, `scorer_binary_sha256`, `scorecard_sha256`, `config_sha256`, `authorized_target_keys`).
     - Exposed on `custody_execute_signed_grant` (`Custody` only) and `research_submit_signed_grant` (`Worker` for `promote`; `Scorer` for `score_sealed`; `Custody` for both; `Reader`/`Reviewer` receive `-32003`). Both `kammid` and `kammi-mcp` reject raw CLI bearer-token flags (`--*-token-file` / env vars required).

---

## 3. Verification Matrix (`kammi-v3-custody-v02`)

Offline workspace (`cargo test --workspace --offline`) verifies:
- Full `promotion_digest` detects post-proposal tampering to `kind`, `tags`, `source_uri`, `title`, `summary`, `evidence_sha256`, or `metadata`.
- `custody_*` tools remain strictly unreachable by `Reader`, `Worker`, `Reviewer`, and `Scorer`.
- Windows Hello WebAuthn P-256 assertions require `UP=1` and `UV=1` (`UV=0` and `TestKeypairOnly` in production mode rejected).
- `PrincipalRole::Scorer` is denied raw `graph_upsert_node` / `graph_link`, cannot fabricate ungranted panels or redirect `VerifiedBy` links to unauthorized `research:*` claims, and fails closed on second `panel_id` use.
- `research_hash_artifact` handles concurrent modification/write races cleanly without torn hashes and rejects outside paths, `..` traversal, and NTFS junctions.
- Crash-injection tests across `AfterIntentWal`, `AfterNonceConsumed`, `AfterPanelStateUpdated`, `AfterAuditNodeWritten`, and `AfterGraphMutation` (plus torn trailing WAL lines) recover cleanly on `KammiGraphStore::open` with `verify_consistency().consistent == true`.
- All `D:\kammi-v3-data` legacy JSON node/edge formats deserialize cleanly via serde defaults.
