# **OWNER DECISION ADDENDUM**

## **MEMORY ASCENT · Numerical Gateway Successor**

**Directive:** `BC1-03-NUMERICAL-SUCCESSOR-V02-OWNER-DECISIONS`\
**Reference commit:** `04e983a7fe989b36f9fc3117d77bfcbd68e9ce24`\
**Reference tag:** `memory-ascent-bc1-03-numerical-successor-v02`\
**Scope:** Residual disposition and release custody.\
**Authority:** Owner approval upon dispatch.

## **1. Binding decisions**

| Residual                   | Disposition                                         |
| -------------------------- | --------------------------------------------------- |
| F-08 · Rust version        | Accepted declaration; compatibility not established |
| R-11 · Test provenance     | Reclassified as local tests                         |
| R-02 · Job enforcement     | Accepted within demonstrated Windows scope          |
| R-16 · Debug stack         | Diagnostic-only configuration authorized            |
| R-09 · Integrity economics | Strict contract retained; optimization deferred     |
| Library `a001`             | Administrative orphan retained                      |
| Unexplained SQLite fixture | Excluded from release consumption                   |

## **2. F-08 · Rust toolchain**

**Disposition:** `DECLARATION_ACCEPTED__MSRV_UNQUALIFIED`

Retain the following declarations:

- II-02D workspace: `rust-version = "1.89"`.
- Inherited BC1-03 core: `rust-version = "1.85"`.
- Qualified compiler and Cargo: `1.96.0`.

The declared minimum Rust versions do not constitute demonstrated compatibility.

Rust 1.96.0 is the supported release toolchain for this candidate.

Do not commission an additional MSRV compatibility campaign. Do not modify the protected inherited core merely to harmonize version declarations.

## **3. R-11 · Local test provenance**

**Disposition:** `LOCAL_TEST_EVIDENCE__AUTHORSHIP_UNRESOLVED`

The following files shall be classified as local First Breath tests:

- `inherited_allocations.rs`
- `inherited_contracts.rs`

Their earliest established repository appearance is commit `b421e1f4`. Their original authorship remains unresolved.

Retain their existing source and test results. Identify them explicitly in the verification documentation as local workspace tests rather than vendor-provided inherited tests.

No physical relocation or renaming is required.

Do not discard useful test evidence merely because its original authorship cannot be recovered. Equally, do not attribute it to an upstream author without evidence.

## **4. R-02 · Job-object enforcement**

**Disposition:** `ACCEPTED_SCOPED__WINDOWS_JOB_ENFORCEMENT`

Accept the demonstrated gateway mechanism within its existing qualification boundary.

| Established control            | Result            |
| ------------------------------ | ----------------- |
| Process assigned to Job object | PASS              |
| Job memory ceiling readback    | 268,435,456 bytes |
| 1 MiB commit control           | PASS              |
| 320 MiB commit refusal         | PASS              |

Preserve fail-closed startup behavior.

The scope does not establish that every admitted integrated workload completes within the ceiling, or that every Job-object setup failure has been exercised.

The remaining startup-failure control and populated-process resource exercise shall be incorporated into the ordinary common assembly qualification.

No separate resource qualification campaign is required.

## **5. R-16 · Diagnostic stack configuration**

**Disposition:** `DEBUG_LIMITATION_ACCEPTED__SCOPED_DIAGNOSTIC_CONFIGURATION`

Authorize a 16 MiB minimum spawned-thread stack for the affected debug allocation-test invocation only.

Use an invocation-local setting equivalent to:

```
$previousStack = [Environment]::GetEnvironmentVariable(
    "RUST_MIN_STACK", "Process"
)

try {
    $env:RUST_MIN_STACK = "16777216"

    cargo test --locked -p phoenix-turboquant-owned `
        --test inherited_allocations

    if ($LASTEXITCODE -ne 0) {
        throw "Diagnostic allocation test failed."
    }
}
finally {
    [Environment]::SetEnvironmentVariable(
        "RUST_MIN_STACK", $previousStack, "Process"
    )
}
```

Confirm the package and test target names against the actual workspace before executing.

Preserve the original characterization:

| Configuration             | Successful runs |
| ------------------------- | --------------- |
| Default debug stack       | 13/20           |
| Debug with 16 MiB setting | 20/20           |
| Release                   | 20/20           |

This is a qualified diagnostic accommodation, not proof of the underlying stack-overflow cause or a repair of the defect.

Do not apply the setting globally, to the operational gateway, or to unrelated experiments.

## **6. R-09 · Integrity economics**

**Disposition:** `STRICT_INTEGRITY_RETAINED__OPTIMIZATION_DEFERRED`

Retain the current per-acquisition integrity verification contract.

Preserve:

- Expected representation identity validation.
- Passport and population verification.
- Representation digest verification.
- Source read-set and currentness validation.
- Permission-aware result admission.
- Explicit historical-read behavior.

Do not introduce persistent verification caches, skip representation hashing or substitute activation-time integrity for per-acquisition integrity.

The completed phase investigation establishes that metadata integrity accounts for approximately 82–91% of acquisition cost in the two baseline runs.

The digest-map optimization is classified as a measured but immaterial improvement and remains withdrawn.

The individual costs within `metadata_integrity` have not been independently isolated. Consequently, do not conclude that all observed verification expense is theoretically unavoidable.

Preserve this research seam for future investigation when an actual integrated workload warrants it.

**No additional integrity optimization campaign is authorized by this addendum.**

## **7. Library `a001` · Interrupted registration**

**Disposition:** `ADMINISTRATIVE_ORPHAN_RETAINED`

Retain the following record in its existing planned state:

`research:run:memory-ascent-bc1-03-numerical-successor-v01-20261206:bc1n-v02-release-candidate:a001`

Document that:

- The registration was interrupted by an unsupported artifact classification.
- The record does not represent an independent scientific execution.
- The subsequent administrative status correction was refused by the authority boundary.
- The successful `a002` registration is the canonical release-candidate record.

Do not attempt to bypass writer ownership.

Do not create another execution or registration attempt solely to conceal or repair the orphan.

The stale registration-pending statements in the original README and terminal disposition remain historical text. Correct their interpretation through this append-only addendum.

The orphan does not block adoption of otherwise valid release evidence.

## **8. Unexplained SQLite fixture**

**Disposition:** `EXCLUDED__PROVENANCE_UNESTABLISHED`

The following file is excluded from the qualified release and all release-consumption procedures:

`workspace/crates/bc1-03-core/fixtures/representative.sqlite`

| Property               | Recorded identity                                                  |
| ---------------------- | ------------------------------------------------------------------ |
| Length                 | 18,280,448 bytes                                                   |
| SHA-256                | `b645a964cc457d534a6201803be0a7fbb6741e5a4d270eb08624559a5d936285` |
| Repository status      | Untracked                                                          |
| Established generator  | None                                                               |
| Established provenance | None                                                               |

Preserve the file separately without admitting it as scientific or operational evidence.

Do not:

- Add it to the release commit.
- Consume it as a qualification fixture.
- Assume it was generated by inherited tests.
- Use it to establish representative workload characteristics.
- Delete or overwrite it without separate owner authorization.

A clean release build and consumer exercise must not depend on this file.

# **9. Closeout requirements**

Produce one compact append-only decision receipt:

`BC1-03-NUMERICAL-SUCCESSOR-V02-OWNER-DECISIONS.md`

Optionally provide a machine-readable companion if required by the existing release tooling.

The receipt shall reference:

- The existing V02 release tag and commit.
- The seven owner dispositions.
- The applicable scientific evidence.
- The remaining scoped limitations.
- The authoritative successful Library registration.

Do not rewrite the original release manifest, gate matrix or historical receipts.

Do not move the existing V02 tag.

Register the decision addendum as a supplemental design or decision record using an accepted artifact classification.

No numerical rebuild, benchmark replay or complete qualification rerun is required for these documentation-only dispositions.

If the diagnostic invocation is implemented as a reusable script, verify that script independently without altering the qualified numerical implementation.

# **10. Remaining assembly obligations**

The following responsibilities remain explicitly open for the common assembly:

| Responsibility           | Future verification                                                   |
| ------------------------ | --------------------------------------------------------------------- |
| Shared persistence       | Both gateway tool families operate against one authoritative database |
| Cross-interface revision | Inherited publication changes numerical currentness correctly         |
| Common authority         | Mandatory host restrictions cannot be weakened by callers             |
| Resource envelope        | Populated gateway exercise under the enforced Job ceiling             |
| Fail-closed startup      | Representative injected setup failure                                 |
| Release reproducibility  | No dependency on unexplained untracked files                          |

These are assembly controls, not reasons to reopen First Breath or the TurboQuant Refinery.

# **OWNER AUTHORIZATION**

Resolve the seven outstanding owner decisions according to this addendum.

Preserve the scoped numerical successor release candidate.

Perform only the documentation, diagnostic configuration and release-custody work necessary to record these decisions.

No further numerical optimization, architectural expansion or independent qualification campaign is authorized.

**Close the decisions. Preserve the machinery. Continue toward assembly.**

I've also recorded these dispositions in our Native Vector Organ notebook, `note_f6ee38b15d4a42ff`, revision **6**.

This addendum is ready for dispatch. I have not modified your local repository, changed any release tags or executed the diagnostic command.

After this, I consider the independent numerical engineering expedition complete. Its remaining responsibilities belong to the assembled organism.

**The diamond is mounted. Put the polishing cloth away.** 🦊💎
