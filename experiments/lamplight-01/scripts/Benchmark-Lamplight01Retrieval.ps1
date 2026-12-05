param(
    [string]$Binary = 'D:\cargo-targets\lamplight-01\release\lamplight-01.exe',
    [string]$QuestionSet = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\private-eval-r1\question-set-r1.json'),
    [string]$TargetMap = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\private-eval-r1\TARGET-ARTIFACTS-R1.json'),
    [string]$ReceiptDir = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\retrieval-audits'),
    [int[]]$Limits = @(10, 50)
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Binary -PathType Leaf)) { throw 'LAMPlight binary is missing.' }
if (-not (Test-Path -LiteralPath $QuestionSet -PathType Leaf)) { throw 'Frozen question set is missing.' }
if (-not (Test-Path -LiteralPath $TargetMap -PathType Leaf)) { throw 'Frozen target map is missing.' }
if ($Limits.Count -eq 0 -or @($Limits | Where-Object { $_ -lt 1 -or $_ -gt 100 }).Count -gt 0) {
    throw 'Search limits must be between 1 and 100.'
}

$questions = Get-Content -LiteralPath $QuestionSet -Raw | ConvertFrom-Json
$targets = Get-Content -LiteralPath $TargetMap -Raw | ConvertFrom-Json
$targetsByCase = @{}
foreach ($target in $targets.targets) {
    if (-not $targetsByCase.ContainsKey($target.question_id)) { $targetsByCase[$target.question_id] = @() }
    $targetsByCase[$target.question_id] += ,([string]$target.artifact_id)
}

$sha = [Security.Cryptography.SHA256]::Create()
$rows = [System.Collections.Generic.List[object]]::new()
foreach ($case in $questions.questions) {
    $queryBytes = [Text.Encoding]::UTF8.GetBytes([string]$case.question)
    $queryHash = [BitConverter]::ToString($sha.ComputeHash($queryBytes)).Replace('-', '').ToLowerInvariant()
    $expected = @($targetsByCase[$case.id])
    foreach ($mode in @('lexical', 'hybrid')) {
        foreach ($limit in $Limits) {
            $searchArgs = @('--search-only', [string]$case.question, '--search-limit', [string]$limit)
            if ($mode -eq 'hybrid') { $searchArgs += '--search-hybrid-only' }
            $raw = & $Binary @searchArgs 2>$null
            $exitCode = $LASTEXITCODE
            $artifactIds = @()
            $artifactCount = 0
            $researchCount = 0
            $status = 'ok'
            if ($exitCode -eq 0) {
                try {
                    $metadata = ($raw -join [Environment]::NewLine) | ConvertFrom-Json
                    $artifactIds = @($metadata.artifact_hits | ForEach-Object { [string]$_.artifact_id })
                    $artifactCount = [int]$metadata.artifact_count
                    $researchCount = [int]$metadata.v3_research_count
                } catch {
                    $status = 'invalid_metadata'
                }
            } else {
                $status = 'probe_failed'
            }

            $matchedRanks = [System.Collections.Generic.List[int]]::new()
            foreach ($artifactId in $expected) {
                $rank = [Array]::IndexOf($artifactIds, $artifactId)
                if ($rank -ge 0) { $matchedRanks.Add($rank + 1) }
            }
            $bestRank = $null
            if ($matchedRanks.Count -gt 0) { $bestRank = ($matchedRanks | Measure-Object -Minimum).Minimum }
            $rows.Add([pscustomobject]@{
                question_id = $case.id
                family = $case.family
                question_sha256 = $queryHash
                mode = $mode
                limit = $limit
                status = $status
                result_artifact_count = $artifactCount
                result_research_count = $researchCount
                target_artifact_count = $expected.Count
                target_artifact_hits = $matchedRanks.Count
                best_target_rank = $bestRank
            })
            $raw = $null
            $metadata = $null
            $artifactIds = $null
        }
    }
}

$null = New-Item -ItemType Directory -Path $ReceiptDir -Force
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$receiptPath = Join-Path $ReceiptDir "retrieval-audit-$timestamp.json"
$receipt = [ordered]@{
    schema = 'lamplight-retrieval-audit-metadata-v1'
    created_utc = [DateTime]::UtcNow.ToString('o')
    binary_sha256 = (Get-FileHash -LiteralPath $Binary -Algorithm SHA256).Hash.ToLowerInvariant()
    question_set_sha256 = (Get-FileHash -LiteralPath $QuestionSet -Algorithm SHA256).Hash.ToLowerInvariant()
    target_map_sha256 = (Get-FileHash -LiteralPath $TargetMap -Algorithm SHA256).Hash.ToLowerInvariant()
    search_modes = @('lexical', 'hybrid')
    limits = @($Limits)
    raw_queries_retained = $false
    document_text_retained = $false
    rows = @($rows)
}
$json = $receipt | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($receiptPath, $json, [Text.UTF8Encoding]::new($false))
$receiptHash = (Get-FileHash -LiteralPath $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()

$rows | Group-Object mode, limit | ForEach-Object {
    $group = @($_.Group)
    $hits = ($group | Measure-Object target_artifact_hits -Sum).Sum
    $total = ($group | Measure-Object target_artifact_count -Sum).Sum
    $failed = @($group | Where-Object status -ne 'ok').Count
    $casesHit = @($group | Where-Object target_artifact_hits -gt 0).Count
    Write-Host "$($_.Name): cases_with_target=$casesHit/$($group.Count) target_hits=$hits/$total failed_probes=$failed"
}
Write-Host "receipt=$receiptPath sha256=$receiptHash queries=$($rows.Count)"
