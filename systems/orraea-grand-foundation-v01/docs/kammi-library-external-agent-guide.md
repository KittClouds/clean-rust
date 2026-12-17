# Kammi Library

An orientation for researchers and agents working outside Codex.

## What the Library does

The Kammi Library is the lab's custody and authorization service. It keeps a record of the exact bytes a run used, who could access them, what the worker did, and what a reviewer can verify. It works independently of any particular chat, agent, or execution machine.

The program owner sets scientific scope. Chief Kammi or the designated custodian binds approved operations to exact artifacts, stages, actors, and resources. The originating lab owns the experiment and its interpretation. An independent reviewer checks the evidence and decides what the result supports within their delegated role.

## How it is built

| Component | What it does |
| --- | --- |
| Content-addressed storage (CAS) | Stores actual bytes under their SHA-256 identities. If bytes change, their identity changes. A local path is a locator and can drift. |
| Append-only journals | Record registrations, custody changes, authorizations, exposure, attempts, and other events. The daemon owns writes and can replay the history. Preserve failed attempts and add successors as new events. |
| Seals | Bind a set of artifacts and, where applicable, parent seals. Verifying the lineage checks the closure behind a root. A seal establishes artifact identity and membership. Scientific validity and permission to retrieve bytes require their own evidence. |
| Policies, grants, and resource leases | Policies constrain operations. Grants authorize an identified actor for a defined scope. A lease allocates a bound execution resource, and its fence helps reject a stale worker. A stage grant, permission to open protected inputs, and permission to execute can be separate. |
| Exposure and execution receipts | Record protected delivery, execution, and outputs under the applicable contract. Use actual records to establish contact or completion. An incomplete or absent record leaves the claim unresolved. |
| Ladybug projection and contextual memory | Provide search, graph views, and research continuity. Projections can be rebuilt from authoritative state. Memory can be stale or superseded and supplies context only. |

The live service is the Rust implementation. The Python implementation supplies the original contracts and a compatibility reference. Rust serves the HTTP contract and separates the authoritative daemon from the rebuildable projector. HTTP, SDK, CLI, and MCP interfaces let different agents work with the same evidence. Use only the interfaces and features enabled for your deployment.

## What to do when you receive a handoff

1. Read the project's current execution record or handoff. Identify the last verified result, the outstanding dependency, and the next action. Use the evidence IDs to resolve disagreements. A chat transcript can clarify intent.
2. Ask the custodian for your role, the exact run or seal, and the approved release or interface. A local filesystem path, digest, seal root, prior grant, or mention in a chat carries no new access permission.
3. Verify the delivered file sizes, hashes, and expected membership before using them. Record any discrepancy against the original identity. Preserve the original bytes.
4. For protected work, use the authorized input-delivery and output paths. Bind the exact command, runtime, inputs, role, outputs, and limits described by the operation. If the specification requires predictions before references, commit the original ordered predictions before any reference delivery.
5. Return the result and its receipts, record the next action in the existing handoff or execution record, and retain failures. Resume from that record on the next session. Routine work already covered by a standing authorization can continue within its scope.

A remote agent can receive an approved exported package even without live Library access. Treat a host-local path as a locator for the custodian. The documented remote-worker protocol supports signed bundles and receipts when deployed. It binds the worker, inputs, command, environment, and outputs. A worker signature identifies who attested to the run. Isolation and execution behavior require separate verification.

## Security and durability

The local deployment listens on loopback. A remote connection requires an approved authenticated transport and deployment. Use scoped actor credentials or an approved export. Keep admin credentials, worker signing keys, protected datasets, and private output receipts out of chat, shared archives, and public tooling.

The Library enforces policy along its mediated path. The operating system or worker environment must separately prevent direct access to private files and credentials. The documented local threat model assumes a trusted host and OS account. A seal or passing synthetic test does not establish hostile-admin resistance or qualify a protected cloud worker.

Archive intake can happen on the host while a research VM is off. Execution may still require a qualified runtime or isolated worker. A second disk copy helps with disk loss. Verified recovery on an independently backed-up system requires a separate restore check of the authoritative objects and journals.

## Example from Phoenix WILD

WILD-01 and WILD-02 were preserved as a 95-file archive. The Library assigned the archive and its manifest this seal root.

`sha256:0ff2705c1578cd0d92e4f93fa4fa20532e4e057e05e809c3154ff98f07a9b260`

Both archive copies passed per-file byte verification on separate disks in the same host. Off-host recovery remains unverified. The archive contains historical terminal material. For an orientation or design review, request a shareable evidence summary or scoped export through the custodian. The preservation operation left terminal-exposure chronology and decision-level reproduction open. It did not start WILD-03.

## Source documents

The paths are relative to the project repository and are useful if the custodian supplies it.

- [Rust service architecture and status](../program-infrastructure/kammi-ledger-rs/README.md)
- [Lab integration](../program-infrastructure/kammi-ledger/LAB-INTEGRATION-v1.md)
- [Security boundary](../program-infrastructure/kammi-ledger/SECURITY-BOUNDARY-v1.md)
- [Remote execution](../program-infrastructure/kammi-ledger/REMOTE-EXECUTION-v1.md)
- [Backup and restore](../program-infrastructure/kammi-ledger/BACKUP-RESTORE-v1.md)
- [WILD preservation report](../experiments/phoenix-wild-closeout/CLOSEOUT-REPORT.md)
