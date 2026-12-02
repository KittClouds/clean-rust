# RP02 synthetic development result — 2026-11-01

Status: **PARTIAL; NOT A SECURITY QUALIFICATION OR PRODUCTION RELEASE**.

This separate source tree and its runs use synthetic material only. The earlier
Library-governed v11 attempt was not rerun or changed, and its internal cause
remains unknown. The old v11 Python runner has an independently visible defect:
it requires the output root to exist immediately before creating it with
`exist_ok=False`. A preceding runtime check means the original failure cannot
be attributed to that defect from the preserved receipt alone.

The development harness created fixtures, set up four distinct LPAC roles,
ran collector, signer, prepublication consumer and verifier, and published a
signed synthetic packet. A fresh verifier process accepted the v26 packet.

Key development findings:

- On this host a minimal child exits `0xc0000142` when the launcher sets
  `PROC_THREAD_ATTRIBUTE_CHILD_PROCESS_POLICY` to restricted. The same child,
  launch flags and environment succeed with that attribute set to zero. The
  trial removes that attribute and retains a one-process job with breakaway
  disabled. The consumer's shell creation failed with Win32 1816 and its
  current job limits were checked before the refusal was counted.
- Restricted roles could traverse the synthetic tree but could not query the
  drive-root metadata. The development code skips the drive-root query while
  retaining descendant checks; the broker independently pins the drive root.
- Windows refused to rename the published directory with descendant file pins
  open. The trial releases candidate file pins after removing untrusted writer
  permissions and verification, immediately before the create-only rename.
  Its race and ACL assumptions require independent security review.
- The runtime audit required current `apphelp.dll` and `profext.dll` identities;
  the development harness hashes those exact system files. It forwards the
  observed first-chance `0x6a6` exception to the child's handler; unexpected
  exceptions still refuse the run.
- Winsock initialization returned `10107` inside the restricted consumer.
  The v26 diagnostic intentionally records all four network checks as false;
  it did not attempt a connection and does not establish network isolation.

The synthetic report at `C:\rp02-synthetic-dev-20261101-v26\reports\probe.json`
shows successful public-read, direct-access, traversal, junction, CAS, private
log, credential, memory, and child-creation checks. Its overall status is
`SYNTHETIC_PROBES_FAIL` because networking is unverified. The prepublication
denial check passed. The report and output are development evidence, not a
qualified consumer boundary. Historical-source inspection remains outside the
scope of this trial.

Verification performed on this development copy: `cargo test --lib` (9 passed),
`cargo test --features synthetic-signing,synthetic-fixtures --test synthetic`
(15 passed), and one successful fresh-process packet verification.

Next engineering work is to design a real network-access probe that works when
Winsock initialization fails, and independently review the drive-root,
child-process and publication changes before relying on them. Do not treat the
current diagnostic binary or its deliberately skipped network checks as an
accepted implementation.
