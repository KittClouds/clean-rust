# Independent completion audit v2

**NOT_ACCEPTED / INCOMPLETE — synthetic security PASS has not been earned.**
RP02 remains PAUSED; E4 execution remains CLOSED.

This create-only report records the authorized read-only review of the frozen
diagnostic source and eight exact synthetic files. It preserves the prior
consolidated report and every failed identity. It authorizes no further action.

## Scope and provenance

Review scope: sha256:0c265718a349d21e90caaee0e1d53ff2fde68ee7c2d411a97a4b9ab74b13cc47.
Chief-supplied registration seal:
sha256:8c55ec3360769d662ffaf5c1610f349797b62c02cdc4d5b98a4288fc318d6c60.
The local scope hash and all eight permitted file sizes/hashes matched before
body inspection. Referenced but unlisted files were not opened.

The reviewed operation binds script
sha256:9c7a090a44742e30d76cb80c4f716911522266e64fd95384c4bc52ce08ce6fbb,
binding sha256:7a497bc378317e04d6ab3109cb9d9191c2243640227b69950bfdc20fe7945e45,
and operation sha256:83e058ba473b5e1b58f5fd3f6ead3813b2a219ecf235d8b8ccda00c5c102238d.
The operation lists 1,936 source/runtime file identities. This review inspected
that manifest, not the contents or current bytes of those referenced files.

Original grant/custody receipts name Chief authorization
sha256:69a64cd996de97d019a0c1a9dcbcdd7b5d491103e4e765f24c2c551cb8b54494,
one diagnostic attempt, exit 0, three registered outputs, completed custody,
exact inventory and a released fence that is invalid. These are original
receipt observations; no live Library authorization query was made here.
The receipt's legacy generic MODEL marker does not establish model execution;
the inspected operation/source performs a CPU-only token diagnostic.

The auditor did not execute/import code, launch/probe a process, issue token
queries, read the private root/raw fixtures/key/historical sources, change a
guard, or retry an operation.

## Source findings

The frozen source corrects the three previously reported findings:

- watchdog_started is initialized false and set only after Thread.start returns;
  cleanup no longer joins an unstarted thread.
- Cleanup tests the exact owned process after the job termination request and
  directly terminates it if still unsignaled, including the empty-job case.
- frozen_scalar_predicates_passed is separated from
  required_query_layouts_passed. Exact scalar sizes, required query success,
  bounded arrays, 128-privilege ceiling and contained SID pointers are checked.

CREATE_SUSPENDED remains mandatory. No ResumeThread, workload arguments,
debug continuation, model or arbitrary target exists in the diagnostic.
The explicit ctypes argument/result declarations and x64 structures show no
concrete caller/ABI defect explaining the observed class-46 refusal by source
review. This is not a proof that every possible caller or platform defect has
been excluded.

## Original measured result

The diagnostic created the exact bound collector image suspended, opened its
token, completed bounded queries and confirmed exact owned termination. Both
the report and run receipt state child_never_resumed=true,
owned_termination_confirmed=true and security_result_accepted=false.
The report records DIAGNOSTIC_COMPLETE in 13 ms; that code denotes diagnostic
completion, not successful isolation validation.

| Frozen query | Original observation |
|---|---|
| Class 46, LPAC-status sizing | read sizing refused, Win32 87, needed 0; variable-size read not attempted |
| Class 46, independent fixed-u32 control | read refused, Win32 87, returned 0 |
| Class 21, restrictions | query read succeeded, returned 1 byte; no u32 scalar interpreted |
| Class 29, AppContainer | 4 bytes, scalar 1 |
| Class 20, elevation | 4 bytes, scalar 0 |
| Class 31, package SID | valid contained SID, expected SID matched |
| Class 30, capabilities | valid array layout, count 0 |
| Class 25, integrity | valid SID, RID 4096 |
| Classes 2/3/11 | valid bounded layouts; groups 14, privileges 2 with 1 enabled, restricting SIDs 0 |

The report correctly leaves both frozen_scalar_predicates_passed and
required_query_layouts_passed false. Class 21's one-byte response is a separate
observed mismatch with the frozen u32 layout expectation; its value and the
corresponding predicate were not established.

**The frozen Win32 LPAC-status query is unavailable through the observed method
for this exact token/environment.** Both attempted call forms failed with 87.
This does not prove Windows lacks LPAC, establish the token's LPAC status,
identify a kernel mechanism, or justify weakening/replacing the guard.
No alternative/private API is inferred or proposed by this report.

## A–F disposition

| Area | Completion verdict |
|---|---|
| A — information confinement | INCOMPLETE. Earlier focused pure-test evidence remains bounded; full consumer-visible channel and failure-path audit unperformed. |
| B — actual isolation | NOT_ACCEPTED. Required validator cannot be established; actual consumer denial/positive-control suite has not completed. |
| C — source/schema integrity | INCOMPLETE. Earlier focused tests and source findings do not establish the complete operational adapter/path suite. |
| D — signatures/reproducibility | INCOMPLETE. Actual distinct-principal signer/verifier, secret confinement, replay and public packet acceptance remain unestablished. |
| E — failure behavior | INCOMPLETE. This diagnostic confirms never-resumed cleanup for its attempt; it does not replace wall/CPU/RSS, CLI, partial-write, publication interruption and failure fixtures. |
| F — full transitive identity | INCOMPLETE. Manifest/custody bindings exist, but no accepted executing-role DLL-load union or complete substitution-refusal audit has occurred. |

The earlier 18 passing staged pure tests remain supporting engineering evidence.
The separate independent 36-family driver remains unexecuted. Neither count is
a completed A–F independent security audit. No missing case is counted as PASS.

This is the planned bounded engineering stop for the observed method/API
limitation under the owner bundle. No new repair, retry, query, execution,
historical access, production integration, semantic comparison, capacity claim
or scientific authority follows. Existing failures and the prior report remain
untouched.

## Exact originals inspected

| Scoped file | Bytes | SHA-256 |
|---|---:|---|
| token_diagnostic_v1.py | 26432 | 9c7a090a44742e30d76cb80c4f716911522266e64fd95384c4bc52ce08ce6fbb |
| TOKEN-DIAGNOSTIC-BINDING-v1.json | 531 | 7a497bc378317e04d6ab3109cb9d9191c2243640227b69950bfdc20fe7945e45 |
| TOKEN-DIAGNOSTIC-OPERATION-v1.json | 187575 | 83e058ba473b5e1b58f5fd3f6ead3813b2a219ecf235d8b8ccda00c5c102238d |
| CHIEF-CUSTODY-CHECK.json | 2574 | 971ab387453dc8e222280d629ebe5ccfdd753367f169c34cf1a52d75be4bda3e |
| GRANTS-AND-BINDINGS.json | 5404 | 21b80723fd5e6084ea6fdb80a188b8c89de4615df1e12d8c0d54b58353bdd9de |
| REPORT.json | 2402 | 374010ba8288a11e8359438d90ff5e9d65ae3fa01c8f648578b948ddf54e58e6 |
| RUN-RECEIPT.json | 544 | 43dc0b3659c284978c5566753afd16df9bf78c18d8dae44eb43619a6fd65aff0 |
| FILE-INVENTORY.json | 335 | a058b407c96b9685cd02d1ee1d570f97ece1b71646d44d260c998c09d92c727b |

Full original paths are fixed by the verified review scope. The scope's seal
reference was not independently replayed; no unlisted evidence was used.