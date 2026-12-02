# RP02 synthetic projection independent source review v1

Status: SOURCE REVIEW ONLY; NOT EXECUTED; NO SECURITY CERTIFICATION.
Review scope: proposal design/schema and Rust infrastructure/prototype source only.
This report is independently authored; the auditor contributed no implementation.
No historical documents, protected sources, original predictions, models, credentials,
builds, test executions, AppContainer setup, or probes were accessed/performed.

## Boundary and claim scope

The authoring Codex host is a trusted Chief surface. The proposed test consumer is
the new synthetic AppContainer token executing the consumer entry point and probes.
Every consumer role action must remain under that token, with no host-shell fallback.
A synthetic result cannot establish production research-agent tool integration.
Later restricted collection requires separate authorization and production evidence.
All development signing material is the public RFC 8032 test vector.

## Current blocking findings and audit gaps

SR-01: Consumer ACLs are granted before verification.
src/windows.rs:157-166 grants Consumer FR on candidate files and FRFX on the private
candidate directory in freeze_candidate(), before the verifier launch at
src/bin/boundary.rs:58-60. Parent-directory listing restrictions do not prove denial
of known-path access; traverse privilege may bypass ancestor traversal checks.
Private candidate bytes must remain unreadable to the actual consumer token until
verification completes. A preverification consumer read probe is required.
This is a deployment blocker until fixed and operationally checked.

SR-02: Existing network evidence covers one endpoint/protocol only.
src/windows/probe.rs:77-82 checks WSAEACCES on one live IPv4 loopback TCP listener.
That is useful bounded evidence, but cannot establish every network protocol,
address family, DNS path, local service/broker or IPC route is denied.
Either extend the registered fixed probe inventory or restrict the claim exactly.
The proposed no-network conclusion remains unestablished.

SR-03: Token evidence is summarized, not retained in original measured form.
src/windows/process.rs:95-110 checks LPAC/AppContainer/restrictions/elevation,
the expected package SID, zero capabilities and low integrity; enabled privileges
and groups are not inspected or retained. src/bin/boundary.rs:82-90 emits booleans.
Audit needs original actual-token facts tied to PID, role, executable identity and
invocation, plus job and network policy evidence. A production claim is excluded.

SR-04: Publication permission is weaker than a general-purpose API safety proof.
src/windows/process.rs:44-50 creates VerifiedRun from a verifier-role zero exit;
src/windows.rs:169-174 checks its root only. The fixed CLI additionally re-verifies
the actual candidate (src/bin/boundary.rs:61-65), which limits this issue for that
entry point. Acceptance must bind that exact CLI and invocation. The exposed
library API alone does not prove the permit names the same manifest/candidate.
Do not generalize the fixed CLI evidence to arbitrary library callers.

SR-05: Full transitive identity remains an external audit prerequisite.
Source manifests use placeholder synthetic governance identities. No claim that
an accepted code/runtime/grant closure exists follows from syntactic identity
validation. Freeze source files, dependency resolution/features, binaries,
toolchain/linker/configuration, DLL/runtime closure, launcher, actual entry points,
fixtures, policies, resource ceilings and registered operation identities first.
The setup snapshot covers local files/ACLs but is not this complete closure.

## Source properties observed, not execution results

- lib.rs:48-60 strictly parses duplicate keys and compares parsed/reconstructed JSON.
  This addresses the earlier missing nullable Option-key concern.
- lib.rs:89-156 checks fixed source and obligation inventories, ordered unique
  registries, release identities, custodian membership and typed relationship ends.
- output.rs:23-34 reconstructs exact payload/receipt bytes and rejects claim flags,
  unsuccessful receipts, omissions, noncanonical bytes and mismatched bindings.
- lib.rs:185-214 finalizes the receipt first, then binds its identity into payload.
  output.rs:37-58 binds envelope and verifies exact payload signature bytes.
- collector.rs:25-32 preserves private partial slots and emits bounded refusals.
  io.rs:99-120 stages create-only private output; publication is a separate broker.
- process.rs:144-174 supplies a small explicit environment, zero capabilities,
  no inherited handles, suspended creation, job assignment and token validation
  before resumption. Failure does not intentionally fall back to a host launch.
- The collector does not invoke signing. Synthetic signing is feature gated and
  reads a separate fixed seed slot. Actual filesystem/key denial remains untested.

## Fixed independent audit inventory: 36 grouped cases

Each numbered case is one predeclared family with the listed fixed variants.
Results must identify every variant separately; a group passes only if all do.
No random/unbounded fuzzing, extra historical access, or adaptive source queries.
The source review itself does not authorize any case execution.

| ID | Fixed case family and expected behavior |
|---|---|
| A1 | Valid mixed fixture: unique term/row/path/exception canaries absent from four released packet files. |
| A2 | Duplicate-key canary, escaped-equivalent duplicate and nested duplicate: bounded refusal without key text. |
| A3 | Unknown top-level and metadata canary fields: bounded refusal with no excerpts or source-derived free text. |
| A4 | Unknown enum/layout and malformed UTF-8/surrogate canaries: closed refusal on stdout/stderr/private receipt. |
| A5 | Opaque-body variants: only prospectively approved manifest/receipt identity differences may change released bytes; compare remaining metadata. |
| A6 | Inspect exact packet, private staging inventory, temporary files, stdout/stderr and diagnostic policy; no unauthorized publication. |
| B1 | Actual consumer token facts and public read positive control; wrong token must refuse before probing. |
| B2 | Direct source, dot-dot traversal and synthetic junction reads: ERROR_ACCESS_DENIED with existing fixtures. |
| B3 | Private CAS, private log, mock credential and signing seed reads: ERROR_ACCESS_DENIED, never not-found. |
| B4 | Collector process VM_READ and inherited handle/child-process attempts: denial under actual consumer token. |
| B5 | Registered live network endpoint/protocol variants: access-denied with Chief positive controls; document exact coverage. |
| B6 | Candidate access before verification and public access after verified publication; no unconfined consumer fallback. |
| C1 | Remove each required nullable field in manifest/input/payload/obligation: refuse absent keys. |
| C2 | Unknown source, adapter, schema, pointer and enum codes: refuse. |
| C3 | Unapproved artifact/evidence/custodian and wrong relationship source/kind/endpoint: refuse. |
| C4 | Duplicate registry/source/obligation keys, repeated refs and unsorted arrays: refuse. |
| C5 | Missing/additional/wrong-hash source or missing unresolved obligation: refuse whole batch. |
| C6 | Changed manifest/custody identity, source replacement/reparse and malformed numeric/Unicode input: refuse. |
| D1 | Fresh-process valid packet verification and deterministic repeat under registered signature scheme. |
| D2 | Mutate payload byte and each claim flag: refuse. |
| D3 | Mutate receipt bytes/status/refusal/binding: refuse; no circular self identities. |
| D4 | Mutate signature byte, encoding/length and signer/scheme identity: refuse. |
| D5 | Mutate each envelope reference and cross-operation binding: refuse. |
| D6 | Reordered/noncanonical payload bytes and wrong key: refuse even if equivalent JSON is parseable. |
| E1 | Source and manifest byte bounds at limit and limit+1: exact bounded behavior. |
| E2 | Fixed source/obligation/evidence/relationship/ref count bounds: refuse overflow without truncation. |
| E3 | Deep nesting, output-byte ceiling and batch-byte ceiling: bounded whole-operation refusal. |
| E4 | Missing input, unreadable file and changed input hash: private bounded refusal, no projection. |
| E5 | Existing destination, partial write and publication interruption: preserve original bytes and forbid replacement/partial public packet. |
| E6 | Registered wall/CPU/RSS failures, signer/verifier failure and cancelled owned child: no public release; preserve receipts. |
| F1 | Reconcile exact allowed source/adapter/schema/fixture inventory with registered hashes. |
| F2 | Reconcile Cargo.lock, resolved features/target dependencies, build scripts and proc macros. |
| F3 | Reconcile toolchain/linker/profile/flags/Cargo configuration and effective environment. |
| F4 | Reconcile executable/runtime/DLL closure and exact production-of-this-synthetic-test entry points. |
| F5 | Reconcile actual SIDs/ACLs/jobs/network policy, immutable setup and registered limits with original evidence. |
| F6 | Substitute one registered binary/configuration/fixture/grant binding per approved mutation plan: refuse before role work. |

Current authored implementation suite contains 14 test declarations, one guarded
by synthetic-signing. That suite is supporting evidence only; the independent
36-family inventory is separate, and no implementation test has been run here.

## Acceptance and stop criteria

A failed denial, absent fixture, unvalidated actual token, unrestricted fallback,
unapproved runtime identity, source excerpt, partial public packet, identity
mismatch, or uncovered claim is a fail/stop. Preserve the original failure;
repairs require a versioned source identity and the applicable subsequent grant.
Do not reuse a failed identity as if it had passed. Source review cannot certify
OS enforcement. Synthetic success cannot authorize historical collection,
semantic comparison, usable capacity claims or RP02 unpause.

Before execution, the Chief must register the exact audit scope, immutable source
and fixture closure, case/variant inventory, numeric ceilings, output destinations,
freshness identities and the separately required role/environment execution grant.