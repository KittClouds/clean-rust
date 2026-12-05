param(
    [Parameter(Mandatory=$true)][string]$FinalizerPath,
    [Parameter(Mandatory=$true)][string]$ReconciliationReportPath,
    [Parameter(Mandatory=$true)][string]$ScientificCloseoutPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Write-NewText([string]$Path,[string]$Text) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite report: $Path" }
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes($Text)
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}

$finalizer=Get-Content -LiteralPath $FinalizerPath -Raw|ConvertFrom-Json -AsHashtable
$p=$finalizer.performance_summary
$completed=[string]$finalizer.status -ceq 'ENGINEERING_RUN_COMPLETE'
$summary=@"
# TurboQuant Refinery R01 EQ1 V04 Reconciliation Report

**Run:** `tq-r01-eq1-v04-clean-reconciliation`  
**Outcome:** `$($finalizer.status)`  
**Evidence class:** developmental, proposed; scientific promotion=false; production/integration authority=none.

## Custody and execution

- Freeze A: `evidence/freeze-a-v04.json` (`$($finalizer.frozen_parents.freeze_a_manifest_sha256)`).
- Freeze B: `evidence/freeze-b-v04.json` (`$($finalizer.frozen_parents.freeze_b_manifest_sha256)`).
- Frozen-source/output inventory: `$($finalizer.source_reconciliation.status)` across $($finalizer.source_reconciliation.bound_file_count) bound inputs.
- Correctness: `$($finalizer.correctness.status)`; expected $($finalizer.correctness.expected.fixture_comparisons)/$($finalizer.correctness.expected.numeric_boundary_checks)/$($finalizer.correctness.expected.invalid_input_cases), observed $($finalizer.correctness.observed.fixture_comparisons)/$($finalizer.correctness.observed.numeric_boundary_checks)/$($finalizer.correctness.observed.invalid_input_cases), counts match: $($finalizer.correctness.counts_match), failures: $($finalizer.correctness.failures).
- Complete domains: timing $($finalizer.coverage.timing.observed)/$($finalizer.coverage.timing.expected); allocation $($finalizer.coverage.allocation.observed)/$($finalizer.coverage.allocation.expected); lifecycle $($finalizer.coverage.lifecycle.observed)/$($finalizer.coverage.lifecycle.expected); phase records $($finalizer.coverage.phase_diagnostic_records)/20; process-memory observations $($finalizer.coverage.process_memory_observations)/8.
- Release command receipts: $($finalizer.execution_commands.passed) passed, $($finalizer.execution_commands.failed) failed.

## Economic measurements

- Timing cells: $($p.timing_cells); median of cell-median direct/baseline ratios: $($p.median_of_cell_median_direct_to_baseline_ratio) (`$($p.median_cell_latency_change_percent)%` median cell latency change); $($p.cells_slower) cells slower and $($p.cells_faster) faster.
- Aggregate measured time: baseline $($p.aggregate_baseline_seconds)s; direct $($p.aggregate_direct_seconds)s; aggregate change $($p.aggregate_latency_change_percent)%.
- Allocation cells: $($p.allocation_cells); median requested-allocation reduction $($p.median_requested_allocation_reduction_percent)%; median peak-live-increment reduction $($p.median_peak_increment_reduction_percent)%; requested allocation fell in $($p.cells_with_requested_allocation_reduction) cells.
- Retained output allocation changed: $($p.retained_output_allocation_changed).
- Process memory: $($p.process_memory_conclusion)

## Integrity limits

The V04 results are independently measured and reconciled under their own frozen inputs. They are not pooled with V03. V03 remains complete historical evidence with a non-promotable disposition. The V04 release tests do not retest the inherited intermittent debug allocation-test stack-overflow behavior: $($finalizer.debug_test_scope)

See `evidence/execution-finalizer-v04.json` for per-domain identities, pair parity, cell-level measurements, binary bindings, and file hashes. This report does not authorize EQ1B, product integration, deployment, or production use.
"@
$closeout=@"
# TurboQuant Refinery R01 EQ1 V04 Scientific Closeout

**Disposition:** $(if($completed){'complete developmental qualification evidence; proposed and unpromoted'}else{'incomplete or failed attempt; preserve as such'})

1. **Dependency reconciliation:** See `evidence/dependency-reconciliation-v04.json` and Freeze A. Each declared Cargo invocation family was resolved separately before freezing; V03 measurements were not reused.
2. **Source-write protection:** Read-only Windows handles were qualified on disposable files and used by the frozen command wrapper. The current A10 wrapper, checker, probe, pinned-PowerShell check, and release behavior are bound by `evidence/guard-synthetic/source-guard-wrapper-smoke-v04-attempt10-r1.json`; A08 qualification attempts r1-r5 are preserved under evidence/prior-attempt-v04/attempt08/; they are historical and do not qualify A10. The protection is file-level; recursive inventory reconciliation detects additions, removals, and changed hashes. See also `evidence/guard-synthetic/source-guard-verification-v04.json`.
3. **Source and executable identity:** Source reconciliation status is `$($finalizer.source_reconciliation.status)`. Freeze B binds archived runner and allocation executables to Freeze A, their build receipts, and copy verification.
4. **Numerical and compatibility equivalence:** `$($finalizer.correctness.status)` with $($finalizer.correctness.failures) recorded failures; treatment-pair output hashes are checked across timing, allocation, and lifecycle domains.
5. **Construction-memory economics:** Median requested-allocation reduction: $($p.median_requested_allocation_reduction_percent)%; median peak-live-increment reduction: $($p.median_peak_increment_reduction_percent)%. Retained output allocation changed: $($p.retained_output_allocation_changed). These are allocator measurements, not physical-memory traffic.
6. **Construction latency:** Median cell change: $($p.median_cell_latency_change_percent)%; aggregate measured change: $($p.aggregate_latency_change_percent)%. See the finalizer for cell-level breakdowns.
7. **Workload variation:** Timing and allocation summaries are stratified by the frozen geometry/population/width/worker identities in raw receipts; use the finalizer's per-cell details for interpretation.
8. **Specialization:** The data describe a construction-memory versus construction-latency tradeoff. This closeout does not choose a universal default.
9. **Debug stack overflow:** V04 ran its frozen release tests only. The intermittent debug allocation-test behavior recorded for V03 remains unresolved and was not reproduced or cleared here.
10. **EQ1B:** No automatic commissioning. Any block-local staging investigation requires a new owner decision and fresh identity.

V03's previously reported observations remain historical context only; no V03 count or metric is combined with V04. No integration, deployment, production qualification, or EQ1B authority is granted by this result.
"@
Write-NewText ([IO.Path]::GetFullPath($ReconciliationReportPath)) $summary
Write-NewText ([IO.Path]::GetFullPath($ScientificCloseoutPath)) $closeout
Write-Output (ConvertTo-Json -InputObject ([ordered]@{status='REPORTS_WRITTEN';reconciliation_report=$ReconciliationReportPath;scientific_closeout=$ScientificCloseoutPath;source_finalizer_status=$finalizer.status}) -Compress)
