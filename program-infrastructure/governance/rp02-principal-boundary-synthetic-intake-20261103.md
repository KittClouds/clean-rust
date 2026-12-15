# RP02 v2 synthetic implementation and audit intake

**November 3, 2026 · `STOP_PENDING_EXACT_AUTHORIZATION_AND_PRINCIPAL_BINDING`**

The accepted baseline is [principal boundary contract v2](rp02-principal-boundary-contract-v2-20261103.md), SHA-256 `4859b45568dc9eb373d3297e33ff1553d2062b90411cfddd32d80b2b6e932b3e`. This intake defines the synthetic flight for Chief review. RP02 is paused. Historical collection, semantic comparison and E4-01 are closed.

## Candidate scope for authorization

| Binding | Proposed scope |
|---|---|
| Implementation | One isolated source copy at `C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs\engineering\rp02-principal-boundary-synth-20261103`. Include the broker, worker client and adversarial harness. Build the synthetic Library from a separately identified copy of the relevant Rust crates and bind its source tree and dirty state before build. Current repository HEAD was `5954cb8604af44b94ac88e2e59035679e22ee4b4`. It is a locator and source inventory is still required. |
| Library | One fresh synthetic store and one isolated Library instance. The broker alone holds its narrowly scoped credential. Use separate synthetic actors, grants and leases. Bind its listener to an exact loopback endpoint before the audit. |
| Host | `rp02-synth-worker` as a dedicated standard user, `rp02-synth-broker` as a distinct nonadministrator service account, `KammiRp02SynthBroker` as its only service. These names are proposed slots. A trusted host administrator binds real SIDs, service logon rights, effective privileges, service and filesystem ACLs, and a rollback procedure before execution. |
| Paths | Create-only fixture, private state and evidence slots under `C:\rp02-principal-boundary-synth-20261103-v1`, with separate ACLs for the worker client, broker, and auditor. Build under `D:\codex-runs\rp02-principal-boundary-synth-20261103-target`. Installer-controlled executable and TLS pin paths are bound in the deployment manifest. |
| IPC | `\\.\pipe\KammiRp02SynthBroker-20261103-v1`, local clients only. Exactly `project_batch` and `read_published`. Full pinned TLS 1.3 handshake and per-request SID and logon binding, including every fragment and reused connection. Bind separate nonproduction TLS and packet signing keys with their custody identities. |
| Limits | Proposed initial ceilings of 4 KiB per request, 64 fixture members, 1 MiB total packet bytes, one active batch, two pipe instances, and one outstanding request per connection. Use a 5-second read delivery deadline and a 60-second batch timeout. Run bounded synthetic failure cases in separate create-only attempts. Freeze limits, exact fixtures, process and CPU budgets, and the output inventory in the operation manifest. |
| Audit roles | Real worker exercises every bypass probe. An independent auditor uses a separate test SID for wrong-caller controls. A trusted host observer records events. The positive control uses the same probe logic and fixed inert destinations. |

## Library integration preflight

The [daemon app state](../kammi-ledger-rs/crates/kammi-ledgerd/src/lib.rs) shares an `RwLock<Ledger>`. The [journal emit path](../kammi-ledger-rs/crates/kammi-core/src/ledger.rs) can check a live guard before a new append, but returns an identical prior event before reaching that guard. An RP02 command must perform actor and live grant validation before any replay receipt is returned. Existing [grant issuance](../kammi-ledger-rs/crates/kammi-core/src/ops_custody.rs) binds actor, action, run, stage, policy and expiry. The inspected surface has no RP02 publication or read admission command, and the inspected grant and replay surfaces did not establish an explicit grant revocation event. These are implementation requirements.

Use the same writer for the exact scoped grant and its revocation, policy and fence mutations, the publication decision, and each read admission. Bind broker delegation and the worker's exact manifest or projection identity within that decision. Extend journal replay and the independent verifier to validate the new event and authority semantics. A commit admitted before expiry can become durable after it, as v2 specifies. Expose bytes only after durable commit and fresh read admission, from an immutable snapshot verified against the committed inventory and signature. Audit both orderings around each decision, including ambiguous append recovery, stale fences and idempotent retries. If the synthetic Library cannot demonstrate the common writer order, stop before the broker flight.

## Audit and closure

Freeze the complete input and output manifest, installed binary hashes, dependencies and runtime images, actual principals and ACLs, token and service configuration, resource limits, signing key identities, endpoint, authority and lease records before the relevant operation. Capture six separate verdicts against one deployment and preserve each refusal or unavailable observation.

- **Authority and IPC.** Probe the real worker's access to broker files, credentials, handles, process tokens, executable paths, service configuration and SCM. Exercise fake and preempted pipes, wrong SID, weak or failed impersonation, changed identity across fragments, reused connections, mismatched grants and changed replay. Verify TLS record boundaries do not drive request identity.
- **Filesystem and publication.** Probe exact private paths, reparse and alias substitution, root and directory replacement, races at final placement and commit, crash recovery, and expiry or revocation around read admission. Validate the actual first bytes delivered against the durable packet identity.
- **Process and runtime.** Exercise supported alternate child launch paths and explicit job breakaway. Verify actual process and module identities and record any specifically approved RPC exception behavior.
- **Network.** Bind expectations per identity before the audit. The worker is the IPC consumer and needs its own reachability observations. The broker's permitted network path is the exact synthetic Library endpoint. Any restricted collector or helper with a network denial claim needs its own production-equivalent token and denial evidence. Use only approved inert TCP4, TCP6, UDP4 and UDP6 endpoints with positive controls and an independent host observer. The earlier restricted `10107` is `PROBE_UNAVAILABLE`. A missing observer or unbound role policy leaves the gate unresolved.

## Preserved stop

Read-only intake found the named deployment slots unbound and the current shell without an enabled Administrators role. The proposed synthetic root was absent. No broker or worker SID, source or binary closure, operation grant, or audited WFP observer is bound for this flight. The new Library commands and their ordered revocation path remain unimplemented. The owner authorized preparation of this package. Chief can now consider an exact isolated implementation and build scope, followed by separately authorized synthetic provisioning and an audit grant bound to the resulting identities. The current disposition is an engineering stop before provisioning or execution.
