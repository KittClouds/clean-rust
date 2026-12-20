param(
    [string]$Binary = 'D:\cargo-targets\lamplight-01\release\lamplight-01.exe',
    [string]$QuestionSet = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\private-eval-r1\question-set-r1.json'),
    [string]$ReceiptDir = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\runs-r1\clean-r1'),
    [string]$LlamaServer = 'D:\phoenix-models\lamplight-00\runtime\llama-server.exe',
    [string]$Model = 'D:\phoenix-models\lamplight-00\models\LFM3-1.7B-Q4_K_M.gguf',
    [ValidateRange(1, 16)][int]$MaxSteps = 8,
    [string[]]$Strategies = @('agent', 'direct', 'deterministic'),
    [string[]]$CaseIds = @(),
    [switch]$CompactSearchResults,
    [switch]$EvidenceGuard,
    [switch]$ContextBudget,
    [switch]$RetryReadTransport,
    [switch]$StrictEvidenceHandles,
    [switch]$TypedEvidenceHandles,
    [switch]$FinalizeOnStepLimit
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Binary -PathType Leaf)) { throw "LAMPlight-01 binary not found: $Binary" }
if (-not (Test-Path -LiteralPath $QuestionSet -PathType Leaf)) { throw "Question set not found: $QuestionSet" }
$cases = Get-Content -LiteralPath $QuestionSet -Raw | ConvertFrom-Json
$selectedCases = if ($CaseIds.Count -gt 0) {
    @($cases.questions | Where-Object { $_.id -in $CaseIds })
} else {
    @($cases.questions)
}
if ($selectedCases.Count -eq 0) { throw 'No question cases matched the requested case IDs.' }
$null = New-Item -ItemType Directory -Path $ReceiptDir -Force
$sequence = 0

foreach ($strategy in $Strategies) {
    if ($strategy -notin @('agent', 'direct', 'deterministic')) { throw "Unknown strategy: $strategy" }
    Write-Host "=== Strategy: $strategy ==="
    foreach ($case in $selectedCases) {
        $sequence++
        $port = 43100 + $sequence
        Write-Host "--- $($case.id) [$($case.family)] ---"
        $existing = @{}
        Get-ChildItem -LiteralPath $ReceiptDir -File -Filter '*.json' | ForEach-Object { $existing[$_.Name] = $true }
        $cliArgs = @(
            '--strategy', $strategy,
            '--llama-server', $LlamaServer,
            '--model', $Model,
            '--port', $port,
            '--max-steps', $MaxSteps,
            '--receipt-dir', $ReceiptDir
        )
        if ($CompactSearchResults -and $strategy -eq 'agent') {
            $cliArgs += '--compact-search-results'
        }
        if ($EvidenceGuard -and $strategy -eq 'agent') {
            $cliArgs += '--evidence-guard'
        }
        if ($ContextBudget -and $strategy -eq 'agent') {
            $cliArgs += '--context-budget'
        }
        if ($RetryReadTransport -and $strategy -eq 'agent') {
            $cliArgs += '--retry-read-transport'
        }
        if ($StrictEvidenceHandles -and $strategy -eq 'agent') {
            $cliArgs += '--strict-evidence-handles'
        }
        if ($TypedEvidenceHandles -and $strategy -eq 'agent') {
            $cliArgs += '--typed-evidence-handles'
        }
        if ($FinalizeOnStepLimit -and $strategy -eq 'agent') {
            $cliArgs += '--finalize-on-step-limit'
        }
        $cliArgs += $case.question
        & $Binary @cliArgs *> $null
        $exitCode = $LASTEXITCODE
        $receiptFile = Get-ChildItem -LiteralPath $ReceiptDir -File -Filter '*.json' |
            Where-Object { -not $existing.ContainsKey($_.Name) } |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
        if ($receiptFile) {
            $receipt = Get-Content -LiteralPath $receiptFile.FullName -Raw | ConvertFrom-Json
            Write-Host "run_id=$($receipt.run_id) status=$($receipt.status) failure=$($receipt.failure_code) model_failure=$($receipt.model_failure_code) compact=$($receipt.search_result_compaction) context_budget=$($receipt.context_budget_enabled) retry_read_transport=$($receipt.retry_read_transport_enabled) strict_handles=$($receipt.strict_evidence_handles_enabled) typed_handles=$($receipt.typed_evidence_handles_enabled) finalize_on_limit=$($receipt.finalize_on_step_limit_enabled) strict_handle_blocks=$($receipt.strict_handle_blocks) transport_retries=$($receipt.transport_retries_total) archived_tool_messages=$($receipt.archived_tool_messages) max_prompt_tokens=$($receipt.max_prompt_tokens_per_call) evidence_refs=$(@($receipt.evidence_handles).Count) model_calls=$($receipt.model_calls) tool_events=$(@($receipt.tool_events).Count) elapsed_ms=$($receipt.total_elapsed_ms) exit=$exitCode"
        } else {
            Write-Warning "Run $($case.id) / $strategy exited $exitCode without a metadata receipt. Continuing."
        }
        if ($exitCode -ne 0) {
            Write-Warning "Run $($case.id) / $strategy failed; raw output was suppressed and no answer text was saved."
        }
    }
}
