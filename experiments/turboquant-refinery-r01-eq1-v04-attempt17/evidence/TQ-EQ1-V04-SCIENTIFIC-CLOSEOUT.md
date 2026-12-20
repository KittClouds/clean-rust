# TurboQuant Refinery R01 EQ1 V04 Scientific Closeout

**Disposition:** complete developmental qualification evidence; proposed and unpromoted

1. **Dependency reconciliation:** See vidence/dependency-reconciliation-v04.json and Freeze A. Each declared Cargo invocation family was resolved separately before freezing; V03 measurements were not reused.
2. **Source-write protection:** Read-only Windows handles were qualified on disposable files and used by the frozen command wrapper. The current A17 wrapper, checker, probe, pinned-PowerShell check, and release behavior are bound by vidence/guard-synthetic/source-guard-wrapper-smoke-v04-attempt17-r1.json; A08 qualification attempts r1-r5 are preserved under evidence/prior-attempt-v04/attempt08/; they are historical and do not qualify A17. The protection is file-level; recursive inventory reconciliation detects additions, removals, and changed hashes. See also vidence/guard-synthetic/source-guard-verification-v04.json.
3. **Source and executable identity:** Source reconciliation status is $(System.Management.Automation.OrderedHashtable.source_reconciliation.status). Freeze B binds archived runner and allocation executables to Freeze A, their build receipts, and copy verification.
4. **Numerical and compatibility equivalence:** $(System.Management.Automation.OrderedHashtable.correctness.status) with 0 recorded failures; treatment-pair output hashes are checked across timing, allocation, and lifecycle domains.
5. **Construction-memory economics:** Median requested-allocation reduction: 48.8626%; median peak-live-increment reduction: 48.6688%. Retained output allocation changed: False. These are allocator measurements, not physical-memory traffic.
6. **Construction latency:** Median cell change: -7.0777%; aggregate measured change: -6.025%. See the finalizer for cell-level breakdowns.
7. **Workload variation:** Timing and allocation summaries are stratified by the frozen geometry/population/width/worker identities in raw receipts; use the finalizer's per-cell details for interpretation.
8. **Specialization:** The data describe a construction-memory versus construction-latency tradeoff. This closeout does not choose a universal default.
9. **Debug stack overflow:** V04 ran its frozen release tests only. The intermittent debug allocation-test behavior recorded for V03 remains unresolved and was not reproduced or cleared here.
10. **EQ1B:** No automatic commissioning. Any block-local staging investigation requires a new owner decision and fresh identity.

V03's previously reported observations remain historical context only; no V03 count or metric is combined with V04. No integration, deployment, production qualification, or EQ1B authority is granted by this result.