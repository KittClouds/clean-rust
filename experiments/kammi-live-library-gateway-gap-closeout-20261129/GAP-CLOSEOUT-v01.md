# Kammi Live Library Gateway · Gap Closeout

**Disposition:** `LIVE_LIBRARY_GATEWAY_RESTORED_TASK_SUPERVISED_AND_EVIDENCE_REGISTERED`

## Live state and verification

- Gateway candidate: PID `50600`, listening only on `127.0.0.1:4196`, SHA-256 `e13579cd4d1f895a19d07cf95e2febff4e0d8d76cb8438666b153295fbfe1b41`.
- Cloudflare tunnel: PID `13564`, signed and hash-pinned binary. Neither connector was duplicated or restarted during final qualification.
- Both user-level scheduled tasks are `Running`. The gateway task now actively runs the latest supervisor, PID `23424`, runner SHA-256 `80fb093f2c39b5f86c39bbf6d856b8ceb71271bec716ec654cfd1f9867577583`; the Cloudflare task uses runner SHA-256 `230fd5185f5b499d30e36274e099eb1b06575305bf236a55865b6a3b7b2686b0`.
- Refreshing the gateway supervisor did not restart the gateway: PID remained `50600`, health remained `ok`, and the Library stayed enabled.
- Final public health check: HTTP `200`, `8,822` indexed files (`361,113,833` bytes), zero pending work, not paused. OAuth metadata advertises `https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1`; unauthenticated POSTs to `/mcp/v1` and `/mcp/library/v1` both return `401`.
- Actual ChatGPT connector calls authenticated as `scientist_1_chatgpt`; `board_ping` passed at sequence 5, and live V3 read of `research:phoenix-qps-revc-owner-closeout` returned the verified record and matching evidence hash. These checks performed zero writes.

## Persistence repair and remaining boundary

The previous `KammiLinkGatewayV01` task reported `0xFFFFFFFF`, while its stderr showed only normal startup/indexing. No matching Task Scheduler Operational event or Windows application crash event was found. The exact reason for the earlier four-hour exit remains **unresolved**.

The existing tasks now supervise the pinned binaries, keep bounded logs, and report unexpected process exits so Task Scheduler can restart them. Each task has three one-minute restart attempts, an unlimited task duration, and an interactive-logon trigger. They run after the signed-in account logs on; they are not Windows services. A pre-login Windows service was not installed because its deployment requires an elevated user action. If the task exhausts its three retries, manual recovery may still be needed.

The Cloudflare runner uses stable Windows PowerShell and a Cloudflare-signed pinned binary. The tunnel token is referenced by file path only and was never read or logged. OAuth origin, DNS, Gemini account connections, L0 board history, hybrid `CURRENT`, and frozen Custody V02 were not changed. Gemini was not independently reauthenticated in this closeout.

## Preserved attempts and Library registration

- `research:run:kammi-live-library:gateway-gap-failures:20261129T191902Z` preserves the original no-listener/HTTP 502 observation, previous stderr, failed qualification r1, scale r1, and registration r1.
- The first large registration attempt, `research:run:kammi-live-library:gateway-gap-recovery:20261129T192001Z`, wrote proposed metadata but failed client hash read-back because artifact IDs used basenames only (`lib.rs`, `Cargo.toml`). Its graph record is preserved and now marked superseded by the verified replacement; it was not deleted or rewritten.
- `research:run:kammi-live-library:gateway-gap-registration-collision:20261129T192715847Z-c4ed70e2` records the collision failure and the writer repair.
- Verified replacement: `research:run:kammi-live-library:gateway-gap-recovery:20261129T192827958Z-ae0ed5a1`, status `succeeded`, `66/66` artifact hash read-backs matched, graph revision `1183`. Supersession of the colliding attempt succeeded.
- The registration helper now hashes normalized relative paths into artifact identities, rejects duplicate keys before any remote write, uses a higher-uniqueness attempt ID, and writes a local receipt before remote mutations. The local Worker route registered metadata only (`research:` nodes, proposed authority); it did not upload source files, parsed documents, model outputs, or credentials. V02 still attributes writes to the shared Worker role rather than an individual agent.

The artifact manifest records the reports, scripts, baseline source hashes, receipts and logs, including failures and superseded attempts. It excludes itself and the V3 registration receipts to avoid self-reference. Final closeout seal: $sealKey. It packages this report and JSON closeout, the corrected manifest, latest public and ChatGPT smoke receipts, and the Worker registration receipts.