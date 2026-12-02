<#
.SYNOPSIS
  Registers the GEN Engineering Flight 01 (GEN-ACQ v01) evidence in the Kammi Library.

.DESCRIPTION
  Metadata-only registration of proposed research evidence. Run by an operator whose
  credentials are already in the environment (KAMMI_URL, KAMMI_TOKEN, KAMMI_ACTOR). The
  script never reads, prints or stores a token value. Every listed file is a report, lock,
  receipt, result summary or source file produced by this flight. None contains protected
  material; the NEON S01 corpus and qrels are referenced by hash inside the result JSON and
  are not registered here.

  Each file's SHA-256 is printed first, so the registered bytes can be matched to
  results/GEN_ACQ_V01_ARTIFACT_INDEX_V01.json.

  Two attempts are kept distinct and never overwrite each other:
    - the locked v01 composite (FAILED Gate 3 and the precision criterion), and
    - the post-hoc exploratory v01.1 diagnostic.

  Authority: proposed. Registration does not verify, qualify or promote anything.
  Review: AI-only, single operator; not human-adjudicated.

  Dry run by default; pass -Register to perform the writes.
#>
param([switch]$Register)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$kammi = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational\bin\kammi.exe'

$evidence = @(
    @{ Path = 'ARMORFORGE_GEN_ACQ_V01_REPORT.md';                        Kind = 'gen-acq-v01-report' },
    @{ Path = 'results\GEN_ACQ_V01_ARM_LOCK_V01.json';                   Kind = 'gen-acq-v01-prerun-lock' },
    @{ Path = 'results\GEN_ACQ_V01_GATE_RESULTS_V01.json';               Kind = 'gen-acq-v01-gate-results-failed-attempt' },
    @{ Path = 'results\GEN_ACQ_V01_POSTHOC_DIAGNOSTIC_V01.json';         Kind = 'gen-acq-v01-posthoc-diagnostic' },
    @{ Path = 'results\GEN_ACQ_V01_ARTIFACT_INDEX_V01.json';             Kind = 'gen-acq-v01-artifact-index' },
    @{ Path = 'src\acq_v01.rs';                                          Kind = 'gen-acq-v01-source' },
    @{ Path = 'src\direct_runtime.rs';                                   Kind = 'gen-acq-v01-source' },
    @{ Path = 'src\pipeline.rs';                                         Kind = 'gen-acq-v01-source' },
    @{ Path = 'src\telemetry.rs';                                        Kind = 'gen-acq-v01-source' },
    @{ Path = 'src\bin\gen_acq_v01_bench.rs';                            Kind = 'gen-acq-v01-harness' },
    @{ Path = 'tests\acq_v01_gates.rs';                                  Kind = 'gen-acq-v01-tests' },
    @{ Path = 'examples\ge_regression_probe.rs';                         Kind = 'gen-acq-v01-diagnostic-probe' },
    # GEN-ACQ v02 (OWNER:GO bounded corrective flight): a separate attempt, FAILED on precision.
    @{ Path = 'ARMORFORGE_GEN_ACQ_V02_REPORT.md';                        Kind = 'gen-acq-v02-report' },
    @{ Path = 'results\GEN_ACQ_V02_ARM_LOCK_V01.json';                   Kind = 'gen-acq-v02-prerun-lock' },
    @{ Path = 'results\GEN_ACQ_V02_GATE_RESULTS_V01.json';               Kind = 'gen-acq-v02-gate-results-failed-attempt' },
    @{ Path = 'results\GEN_ACQ_V02_ARTIFACT_INDEX_V01.json';             Kind = 'gen-acq-v02-artifact-index' },
    # Gate 4 preparation (prepared before v02 measurement; not executed).
    @{ Path = 'gate4\GATE4_FRESH_EVALUATION_PROTOCOL_V01.md';            Kind = 'gate4-protocol' },
    @{ Path = 'gate4\GATE4_CORPUS_MANIFEST_V01.json';                    Kind = 'gate4-corpus-manifest' },
    @{ Path = 'gate4\GATE4_PREPARATION_RECEIPT_V01.json';                Kind = 'gate4-preparation-receipt' },
    @{ Path = 'gate4\build_gate4_corpus.py';                             Kind = 'gate4-builder' },
    @{ Path = 'gate4\freeze_gate4.py';                                   Kind = 'gate4-freeze-validator' }
)

foreach ($item in $evidence) {
    $file = Join-Path $root $item.Path
    if (-not (Test-Path -LiteralPath $file)) { Write-Warning "missing (skipped): $($item.Path)"; continue }
    $sha = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    "{0}  {1}  [{2}]" -f $sha, $item.Path, $item.Kind
    if ($Register) {
        if (-not $env:KAMMI_TOKEN -or -not $env:KAMMI_ACTOR) { throw 'Set KAMMI_URL, KAMMI_TOKEN and KAMMI_ACTOR first (not echoed).' }
        & $kammi artifact $file --kind $item.Kind --actor $env:KAMMI_ACTOR --json
        if ($LASTEXITCODE -ne 0) { throw "registration failed: $($item.Path)" }
    }
}
if (-not $Register) { 'Dry run only. Re-run with -Register to write these artifacts to the Library.' }
