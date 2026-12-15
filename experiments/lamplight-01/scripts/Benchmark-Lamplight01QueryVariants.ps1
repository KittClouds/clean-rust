param(
    [string]$Binary = 'D:\cargo-targets\lamplight-01\release\lamplight-01.exe',
    [string]$QuestionSet = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\private-eval-r1\question-set-r1.json'),
    [string]$TargetMap = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\private-eval-r1\TARGET-ARTIFACTS-R1.json'),
    [string]$ReceiptDir = (Join-Path $env:LOCALAPPDATA 'LAMPlight-01\retrieval-audits'),
    [ValidateRange(1, 100)][int]$Limit = 50
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Binary -PathType Leaf)) { throw 'LAMPlight binary is missing.' }
if (-not (Test-Path -LiteralPath $QuestionSet -PathType Leaf)) { throw 'Frozen question set is missing.' }
if (-not (Test-Path -LiteralPath $TargetMap -PathType Leaf)) { throw 'Frozen target map is missing.' }

$questions = Get-Content -LiteralPath $QuestionSet -Raw | ConvertFrom-Json
$targets = Get-Content -LiteralPath $TargetMap -Raw | ConvertFrom-Json
$targetsByCase = @{}
foreach ($target in $targets.targets) {
    if (-not $targetsByCase.ContainsKey($target.question_id)) { $targetsByCase[$target.question_id] = @() }
    $targetsByCase[$target.question_id] += ,([string]$target.artifact_id)
}

$stopWords = @{}
@('a','an','and','are','as','at','be','by','did','do','for','from','how','in','into','is','it','of','on','or','that','the','their','this','to','was','were','what','when','where','which','who','with','without','based','compare','find','give','identify','report','show','tell') |
    ForEach-Object { $stopWords[$_] = $true }

function Get-QueryVariants([string]$Question) {
    $tokens = [regex]::Matches($Question, '[A-Za-z0-9]+') | ForEach-Object { $_.Value }
    $content = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    for ($i = 0; $i -lt $tokens.Count; $i++) {
        $token = [string]$tokens[$i]
        $key = $token.ToLowerInvariant()
        if ($token.Length -ge 3 -and -not $stopWords.ContainsKey($key) -and -not $seen.ContainsKey($key)) {
            $seen[$key] = $true
            $content.Add([pscustomobject]@{ text = $token; position = $i })
        }
    }
    $variants = [ordered]@{}
    if ($content.Count -gt 0) {
        $variants['content_all'] = (@($content | Select-Object -First 12 | ForEach-Object { $_.text }) -join ' ')
        $longest = @($content | Where-Object { $_.text.Length -ge 4 } | Sort-Object -Property @{Expression={ $_.text.Length };Descending=$true} | Select-Object -First 5 | Sort-Object position)
        if ($longest.Count -gt 0) { $variants['content_longest5'] = (@($longest | ForEach-Object { $_.text }) -join ' ') }
        $pairs = [System.Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt ($content.Count - 1) -and $pairs.Count -lt 6; $i++) {
            $pairs.Add(([string]$content[$i].text) + ' ' + ([string]$content[$i + 1].text))
        }
        if ($pairs.Count -gt 0) { $variants['content_bigrams'] = ($pairs -join ' ') }
    }
    $acronyms = @($tokens | Where-Object { $_.Length -ge 2 -and $_ -cmatch '^[A-Z0-9]+$' } | Select-Object -Unique | Select-Object -First 4)
    if ($acronyms.Count -gt 0) { $variants['uppercase_acronyms'] = ($acronyms -join ' ') }
    return $variants
}

$sha = [Security.Cryptography.SHA256]::Create()
$rows = [System.Collections.Generic.List[object]]::new()
foreach ($case in $questions.questions) {
    $expected = @($targetsByCase[$case.id])
    foreach ($variant in (Get-QueryVariants ([string]$case.question)).GetEnumerator()) {
        $query = [string]$variant.Value
        $queryHash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($query))).Replace('-', '').ToLowerInvariant()
        $searchArgs = @('--search-only', $query, '--search-limit', [string]$Limit)
        $raw = & $Binary @searchArgs 2>$null
        $exitCode = $LASTEXITCODE
        $artifactIds = @()
        $artifactCount = 0
        $status = 'ok'
        if ($exitCode -eq 0) {
            try {
                $metadata = ($raw -join [Environment]::NewLine) | ConvertFrom-Json
                $artifactIds = @($metadata.artifact_hits | ForEach-Object { [string]$_.artifact_id })
                $artifactCount = [int]$metadata.artifact_count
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
            query_variant = [string]$variant.Name
            query_sha256 = $queryHash
            limit = $Limit
            status = $status
            result_artifact_count = $artifactCount
            target_artifact_count = $expected.Count
            target_artifact_hits = $matchedRanks.Count
            best_target_rank = $bestRank
        })
        $raw = $null
        $metadata = $null
        $artifactIds = $null
    }
}

$null = New-Item -ItemType Directory -Path $ReceiptDir -Force
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$receiptPath = Join-Path $ReceiptDir "query-variant-audit-$timestamp.json"
$receipt = [ordered]@{
    schema = 'lamplight-query-variant-audit-metadata-v1'
    created_utc = [DateTime]::UtcNow.ToString('o')
    binary_sha256 = (Get-FileHash -LiteralPath $Binary -Algorithm SHA256).Hash.ToLowerInvariant()
    question_set_sha256 = (Get-FileHash -LiteralPath $QuestionSet -Algorithm SHA256).Hash.ToLowerInvariant()
    target_map_sha256 = (Get-FileHash -LiteralPath $TargetMap -Algorithm SHA256).Hash.ToLowerInvariant()
    search_mode = 'lexical'
    limit = $Limit
    raw_queries_retained = $false
    document_text_retained = $false
    rows = @($rows)
}
$json = $receipt | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($receiptPath, $json, [Text.UTF8Encoding]::new($false))
$receiptHash = (Get-FileHash -LiteralPath $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()

$rows | Group-Object query_variant | ForEach-Object {
    $group = @($_.Group)
    $hits = ($group | Measure-Object target_artifact_hits -Sum).Sum
    $total = ($group | Measure-Object target_artifact_count -Sum).Sum
    $failed = @($group | Where-Object status -ne 'ok').Count
    $casesHit = @($group | Where-Object target_artifact_hits -gt 0).Count
    Write-Host "$($_.Name): cases_with_target=$casesHit/$($group.Count) target_hits=$hits/$total failed_probes=$failed"
}
Write-Host "receipt=$receiptPath sha256=$receiptHash queries=$($rows.Count)"
