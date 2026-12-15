# Independent synthetic audit driver v1

AUTHORING ONLY. No compilation, syntax check, dependency resolution or execution
has been performed by the auditor. A separate registered Library grant/lease must
authorize each later action. The JSON transport required by this executable is a
binding supplied by the Chief; it does not create or validate Library authority.

This separate crate imports public core APIs with default features disabled. It
does not modify the projection or import its tests. It creates its own synthetic
fixtures and an ephemeral audit-only signing key using OS entropy. It never calls
the implementation signer, accesses a boundary key file, or outputs a secret.
The audit process belongs to the trusted authoring/audit host. It performs no
consumer-role tool or process actions. Actual consumer probes remain under their
registered AppContainer token and separate boundary execution grant.

The driver has exactly 36 A-F family IDs matching audit-source-v1.md. Twenty-one
have finite in-memory core mutation probes. Fifteen have no in-memory probe; they
must receive original evidence from the registered boundary/CLI/closure work.
Some core families additionally require original execution evidence. A grouped
core PASS is never substituted for unperformed OS, CLI or fresh-process work.

## Exact invocation contract, after registration only

`rp02-independent-audit-v1.exe ABS_TRANSPORT_JSON SHA256_TRANSPORT`

The closed transport object requires these fields:

- `schema`: `RP02_INDEPENDENT_AUDIT_TRANSPORT_V1`
- `synthetic_only`: true
- `authority_grant_id`, `audit_source_closure_id`,
  `implementation_source_closure_id`, `runtime_closure_id`: registered identities
- `pure_core_execution_authorized`: true only after the exact grant
- `evidence_inspection_authorized`: false until original synthetic evidence read
  access is granted; when false, `evidence_files` must be empty
- `evidence_root`: exact Chief-prepared original-evidence packet directory beneath
  governance/inbox/20261020/rp02-projection-engineering-v1/independent-audit-v1
- `new_output`: fresh child beneath the same independent-audit-v1 inbox parent,
  outside the frozen source roots
- `source_files`: 1-128 `{absolute_path,identity,max_bytes}` rows for the frozen
  prototype/audit/JCS source closure; only source extensions are accepted
- `evidence_files`: 0-128 `{case_id,slot,identity,max_bytes}` rows. Slots are
  relative ordinary-file paths, maximum four components and 64 MiB per file.

The authority IDs are transport bindings only. The Chief must reconcile the real
registered Library operation, actor, lease, source/runtime closure, scope and
ceilings before launching. The audit cannot issue itself an execution grant.
Source hashes are rechecked before any mutation probe. Output is create-only.
Every original-evidence artifact is byte-hashed and accounted for. Presence and
a valid hash do not prove the reported security assertion; original evidence is
marked REVIEW_REQUIRED for the independent auditor to inspect under its grant.

Exit 2 indicates a failed probe, invalid evidence or scope/runtime refusal. Exit 3
indicates incomplete audit coverage. The driver deliberately cannot issue a
security certificate: its receipt always says security_certification_issued=false.
Independent inspection and accepted final audit disposition remain separate.

## Additional integration required before freezing an execution scope

1. A2-A4/A6: original CLI stdout/stderr, panic/refusal behavior, exact temporary
   and output inventories and diagnostic/crash-log policy. No source canaries in
   any consumer-visible channel, including failed signatures/receipts.
2. B1-B6: actual consumer token facts, existing fixture positive controls,
   denial errors for direct/traversal/junction/CAS/log/credential/key/memory paths,
   child and handle checks, registered live TCP/UDP/IPv6/DNS/IPC variants, and a
   preverification candidate read denial followed by verified public read.
   Probe variants must be fixed and individually reported before execution.
3. C6: actual reparse/replacement/write-sharing behavior; pure core hashing alone
   does not establish Windows path or handle isolation.
4. D1/D4: fresh-process production-of-this-test verifier replay, actual signature
   slot length/encoding errors and signer mapping. In-memory array conversion is
   supplementary and cannot establish the CLI parser's behavior.
5. E1-E6: accepted limit and limit+1 fixtures with independent reason assertions,
   complete source/resource ceiling coverage, unreadable slot, create-only failure,
   controlled partial write/publication interruption, wall/CPU/RSS termination,
   failed verifier/signer and owned-child cancellation. Core overflow cases that
   also violate uniqueness are negative validation evidence, not isolated proof
   that a numeric resource ceiling was enforced.
6. F1-F6: full source/dependency/features/toolchain/linker/MSVC/SDK/OS/runtime
   identity, per-role source and binary closure, exact entry point and invocation,
   actual DLL load union monitored against a prospectively accepted allowlist,
   exact SID/ACL/job/network evidence, and bounded one-at-a-time registered
   source/binary/configuration/fixture/grant substitution refusals.

The executing DLL-monitor debugger must deny unknown modules before continuing
image-load events and retain the actual event union. A never-resumed collector
guard used solely as a memory-denial target may be excluded from executing
runtime evidence if that exception and nonexecution proof are explicit.

Do not claim these integrations were performed because this source exists or a
driver receipt contains their family IDs. Missing, hash-mismatched, unreviewed or
unexecuted evidence leaves the audit incomplete. Preserve every failed attempt
and version repairs; no historical-source or production-agent claim is granted.
