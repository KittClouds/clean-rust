[CmdletBinding()]
param([switch]$Tier1Only)

$startupWatch = [Diagnostics.Stopwatch]::StartNew()
$ErrorActionPreference = 'Stop'
$root = 'C:\code land\clean-rust\experiments\abyss-chiasma-folded-eye-f01-r-v01'
$a3 = Join-Path $root 'phase-h-a003-a003'
$a2 = Join-Path $root 'phase-h-a003-a002'
$a4 = Join-Path $root 'phase-h-a003-a004'
$results = Join-Path $a4 'results'
$pairDir = Join-Path $results 'pairs'
$custodyPath = Join-Path $results 'A004-CUSTODY-RECEIPT-V02.json'
$ledgerPath = Join-Path $results 'A004-RESOURCE-LEDGER-V01.json'
$usagePath = Join-Path $results 'A004-USAGE-LEDGER-V01.jsonl'
$pairLogPath = Join-Path $results 'A004-PAIRED-RUNS-V01.jsonl'
$summaryPath = Join-Path $results 'A004-PAIRED-ECONOMICS-V01.json'
$utf8 = [Text.UTF8Encoding]::new($false)
$script:ledger = Get-Content -Raw -LiteralPath $ledgerPath | ConvertFrom-Json
$script:status = 'RUNNING'
$script:stopReason = $null
$script:tier1Complete = $false
$script:tier2Disposition = 'NOT_STARTED'
$script:allPairs = [Collections.Generic.List[object]]::new()
$script:quietRetryCounts = @{ Tier1 = 0; Tier2 = 0 }
$script:proc = [Diagnostics.Process]::GetCurrentProcess()
$script:initialCpu = $script:proc.TotalProcessorTime.TotalSeconds
$script:initialWall = [DateTime]::UtcNow
$script:buildTarget = 'D:\abyss-chiasma-folded-eye-f01-r-target'
$script:binA2 = Join-Path $script:buildTarget 'release\f01r-a003-observatory-a002.exe'
$script:binA3 = Join-Path $script:buildTarget 'release\f01r-a003-observatory-a003.exe'
$script:hostFloor = [uint64]$script:ledger.host_memory_floor_bytes
$script:rssCeiling = [uint64]$script:ledger.aggregate_rss_ceiling_bytes
$script:childCpuLimit = 20.0
$script:childWallLimit = 50.0
$script:lastAffinity = $null

New-Item -ItemType Directory -Path $pairDir -Force | Out-Null

function Hash-File([string]$Path) {
    (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Append-JsonLine([string]$Path, $Object) {
    $line = ($Object | ConvertTo-Json -Compress -Depth 16) + [Environment]::NewLine
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        $bytes = $utf8.GetBytes($line)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    }
    finally { $stream.Dispose() }
}

function Save-Ledger {
    $script:ledger.a004_cpu_remaining_seconds = [math]::Round($script:ledger.cpu_cap_seconds - $script:ledger.a004_cpu_used_upper_seconds, 3)
    $script:ledger.a004_wall_remaining_seconds = [math]::Round($script:ledger.wall_cap_seconds - $script:ledger.a004_wall_used_upper_seconds, 3)
    $script:ledger.global_campaign_cpu_upper_seconds = [math]::Round($script:ledger.global_campaign_cpu_inherited + $script:ledger.a004_cpu_used_upper_seconds, 3)
    $script:ledger.global_campaign_wall_upper_seconds = [math]::Round($script:ledger.global_campaign_wall_inherited + $script:ledger.a004_wall_used_upper_seconds, 3)
    $script:ledger.global_campaign_cpu_remaining_seconds = [math]::Round(3600 - $script:ledger.global_campaign_cpu_upper_seconds, 3)
    $script:ledger.global_campaign_wall_remaining_seconds = [math]::Round(7200 - $script:ledger.global_campaign_wall_upper_seconds, 3)
    $script:ledger.status = $script:status
    [IO.File]::WriteAllText($ledgerPath, ($script:ledger | ConvertTo-Json -Depth 12), $utf8)
}

function Charge-Event([string]$Name, [double]$Cpu, [double]$Wall, [string]$Outcome, $Details = $null) {
    $cpuDebit = [math]::Ceiling(([math]::Max(0, $Cpu) + 0.05) * 1000) / 1000
    $wallDebit = [math]::Ceiling(([math]::Max(0, $Wall) + 0.05) * 1000) / 1000
    $script:ledger.a004_cpu_used_upper_seconds = [math]::Round($script:ledger.a004_cpu_used_upper_seconds + $cpuDebit, 3)
    $script:ledger.a004_wall_used_upper_seconds = [math]::Round($script:ledger.a004_wall_used_upper_seconds + $wallDebit, 3)
    $row = [ordered]@{
        schema = 'CHIASMA-F01R-A004-USAGE-EVENT-V01'; utc = [DateTime]::UtcNow.ToString('o')
        event = $Name; outcome = $Outcome; cpu_upper_debit_seconds = $cpuDebit
        wall_upper_debit_seconds = $wallDebit; details = $Details
    }
    Append-JsonLine $usagePath $row
    Save-Ledger
    if ($script:ledger.a004_cpu_used_upper_seconds -ge $script:ledger.cpu_cap_seconds -or
        $script:ledger.a004_wall_used_upper_seconds -ge $script:ledger.wall_cap_seconds) {
        $script:status = 'STOPPED_RESOURCE_CAP'
        $script:stopReason = 'A004 cap reached; no further pair launched.'
        Save-Ledger
        throw $script:stopReason
    }
}

function Get-PythonCpuSnapshot {
    $map = @{}
    foreach ($p in (Get-Process -Name python -ErrorAction SilentlyContinue)) {
        if ($null -ne $p.CPU) { $map[[string]$p.Id] = [double]$p.CPU }
    }
    return $map
}

function Get-QuietWindow([string]$Tier, [int]$CellIndex) {
    $cpuBefore = $script:proc.TotalProcessorTime.TotalSeconds
    $wallWatch = [Diagnostics.Stopwatch]::StartNew()
    $pythonBefore = Get-PythonCpuSnapshot
    $samples = @()
    $indexerCpu = @()
    $indexerIo = @()
    $counterError = $null
    try {
        $sets = @(Get-Counter -Counter @(
            '\Processor(_Total)\% Processor Time',
            '\Process(SearchIndexer)\% Processor Time',
            '\Process(SearchIndexer)\IO Read Bytes/sec'
        ) -SampleInterval 1 -MaxSamples 5 -ErrorAction Stop)
        foreach ($set in $sets) {
            foreach ($c in $set.CounterSamples) {
                $path = $c.Path.ToLowerInvariant()
                $v = [double]$c.CookedValue
                if ($path -match 'processor\(_total\).*processor time') { $samples += [math]::Round($v, 3) }
                elseif ($path -match 'process\(searchindexer(?:#\d+)?\).*processor time') { $indexerCpu += [math]::Round($v, 3) }
                elseif ($path -match 'process\(searchindexer(?:#\d+)?\).*io read bytes/sec') { $indexerIo += [math]::Round($v, 3) }
            }
        }
    }
    catch { $counterError = $_.Exception.Message }
    $pythonAfter = Get-PythonCpuSnapshot
    $builds = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(cargo|rustc|msbuild|devenv)$' } | Select-Object ProcessName, Id)
    $availableRam = [Bci02Guard]::AvailableMemory()
    $dFree = [uint64](Get-Volume -DriveLetter D).SizeRemaining
    $resourcePass = ($availableRam -ge $script:hostFloor -and $dFree -ge [uint64]4294967296)
    $wallWatch.Stop()
    $cpuAfter = $script:proc.TotalProcessorTime.TotalSeconds
    $pythonDelta = @()
    foreach ($id in $pythonAfter.Keys) {
        if ($pythonBefore.ContainsKey($id)) {
            $delta = [math]::Max(0, [double]$pythonAfter[$id] - [double]$pythonBefore[$id])
            $pythonDelta += [ordered]@{ pid = [int]$id; cpu_delta_seconds = [math]::Round($delta, 4) }
        }
    }
    $mean = $null
    if ($samples.Count -eq 5) { $mean = [math]::Round((($samples | Measure-Object -Average).Average), 3) }
    $indexerActive = (($indexerCpu | Measure-Object -Maximum).Maximum -gt 0.1) -or (($indexerIo | Measure-Object -Maximum).Maximum -gt 0.0)
    $pythonActive = @($pythonDelta | Where-Object { $_.cpu_delta_seconds -gt 0.25 }).Count -gt 0
    $passed = ($null -ne $mean -and $mean -le 15.0 -and $builds.Count -eq 0 -and -not $indexerActive -and -not $pythonActive -and $resourcePass -and $null -eq $counterError)
    $details = [ordered]@{
        tier = $Tier; cell_index = $CellIndex; host_cpu_samples_percent = $samples; host_cpu_mean_percent = $mean
        search_indexer_cpu_percent = $indexerCpu; search_indexer_io_read_bytes_per_sec = $indexerIo
        active_build_processes = $builds; python_cpu_deltas = $pythonDelta
        python_active_threshold_seconds = 0.25; counter_error = $counterError; available_memory_bytes=$availableRam
        d_free_bytes=$dFree;resource_floors_pass=$resourcePass;quiet_pass = $passed
    }
    $cpuDelta = [math]::Max(0, $cpuAfter - $cpuBefore)
    Charge-Event 'QUIET_PREFLIGHT_5S' $cpuDelta $wallWatch.Elapsed.TotalSeconds $(if ($passed) { 'PASS' } else { 'REFUSED' }) $details
    return [pscustomobject]@{ Passed = $passed; Details = $details }
}

function Await-QuietWindow([string]$Tier, [int]$CellIndex) {
    while ($true) {
        $gate = Get-QuietWindow $Tier $CellIndex
        if ($gate.Passed) { return $gate.Details }
        $script:quietRetryCounts[$Tier]++
        if ($script:quietRetryCounts[$Tier] -gt 5) {
            $script:status = 'STOPPED_QUIET_HOST'
            $script:stopReason = "$Tier exhausted five quiet-host retries; no timing pair launched for this cell."
            Save-Ledger
            throw $script:stopReason
        }
        $cpuBefore = $script:proc.TotalProcessorTime.TotalSeconds
        $watch = [Diagnostics.Stopwatch]::StartNew()
        Start-Sleep -Seconds 15
        $watch.Stop()
        $cpuAfter = $script:proc.TotalProcessorTime.TotalSeconds
        Charge-Event 'QUIET_HOST_BACKOFF_15S' ($cpuAfter - $cpuBefore) $watch.Elapsed.TotalSeconds 'RETRY' ([ordered]@{ tier = $Tier; retry = $script:quietRetryCounts[$Tier]; cell_index = $CellIndex })
    }
}

function Parse-ChildOutput([string]$Version, [string]$Stdout, [string]$Population, [string]$Stratum, [int]$Fanout, [int]$Replicate) {
    $prefixResult = $Version + '_RESULT '
    $prefixEconomic = $Version + '_ECONOMIC '
    $resultRows = [Collections.Generic.List[object]]::new()
    $economicRows = [Collections.Generic.List[object]]::new()
    foreach ($line in (Get-Content -LiteralPath $Stdout)) {
        if ($line.StartsWith($prefixResult)) { $resultRows.Add(($line.Substring($prefixResult.Length) | ConvertFrom-Json)) }
        elseif ($line.StartsWith($prefixEconomic)) { $economicRows.Add(($line.Substring($prefixEconomic.Length) | ConvertFrom-Json)) }
    }
    $expectedArms = @('E0_DIRECT_EXACT','E1_SCALAR_ALLOWANCE','E2_ASYNC_RELATIONAL','E3_SIGNED_SPARSE_640','E4_HYBRID_PORTFOLIO','E5_ADAPTIVE_REBASE')
    if ($resultRows.Count -ne 288 -or $economicRows.Count -ne 6) { throw "$Version child output row count mismatch" }
    $byArm = @{}
    foreach ($arm in $expectedArms) {
        $r = @($resultRows | Where-Object { $_.arm -eq $arm } | Sort-Object row)
        $e = @($economicRows | Where-Object { $_.arm -eq $arm })
        if ($r.Count -ne 48 -or $e.Count -ne 1) { throw "$Version row count or arm coverage mismatch for $arm" }
        if ($e[0].population -ne $Population -or $e[0].replicate -ne $Replicate -or $e[0].fanout -ne $Fanout -or $e[0].sample_count -ne 12) { throw "$Version economics binding mismatch for $arm" }
        if ($e[0].stratum -notmatch $Stratum) { throw "$Version stratum mismatch for $arm" }
        $parts = foreach ($x in $r) { @($x.population,$x.case,$x.row,$x.dimension,$x.arm,$x.before_fixed,$x.after_fixed,$x.before_bits,$x.after_bits,$x.winner_id,$x.tie_rule,$x.fanout_outputs,$x.receipt_sha256) -join '|' }
        $text = [string]::Join("`n", $parts)
        $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($utf8.GetBytes($text))).ToLowerInvariant()
        $byArm[$arm] = [ordered]@{ output_digest = $sha; economics = $e[0]; result_count = $r.Count }
    }
    return [pscustomobject]@{ ByArm = $byArm; ResultCount = $resultRows.Count; EconomicCount = $economicRows.Count }
}

function Run-Child([string]$Version, [string]$PairId, [string]$Population, [string]$Stratum, [int]$Fanout, [int]$Replicate) {
    $runDir = Join-Path (Join-Path $pairDir $PairId) $Version.ToLowerInvariant()
    New-Item -ItemType Directory -Path $runDir -Force | Out-Null
    $custody = Get-Content -Raw -LiteralPath $custodyPath | ConvertFrom-Json
    $fixture = Join-Path $a3 ('data\' + $Population + '.tsv')
    $slab = Join-Path (Join-Path $custody.stage_root $Version.ToLowerInvariant()) ($Population + '.slab')
    $mode = if ($Stratum -eq 'cold') { 'cold' } else { 'warm' }
    $arguments = @('--mode','run','--fixture',$fixture,'--slab',$slab,'--population',$Population,'--fanout',[string]$Fanout,'--replicate',[string]$Replicate,'--stratum',$mode)
    $exe = if ($Version -eq 'A002') { $script:binA2 } else { $script:binA3 }
    $pin = if ($Version -eq 'A002') { '2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060' } else { '424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d' }
    if ((Hash-File $exe) -ne $pin) { throw "$Version binary hash changed before launch" }
    if ($script:ledger.a004_cpu_remaining_seconds -lt 21 -or $script:ledger.a004_wall_remaining_seconds -lt 51) { throw 'Insufficient budget reserve for one child.' }
    $journalPath = Join-Path $runDir 'guard-journal.jsonl'
    $journal = [Bci02Journal]::new($journalPath)
    $oldEnv = $env:F01R_A002_TIMING_BLOCK
    $env:F01R_A002_TIMING_BLOCK = '1'
    $beforeCpu = $script:proc.TotalProcessorTime.TotalSeconds
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $result = $null
    $errorText = $null
    try {
        $result = [Bci02Guard]::Run($journal,$exe,$arguments,$a4,(Join-Path $runDir 'stdout.log'),(Join-Path $runDir 'stderr.log'),$script:childCpuLimit,$script:childWallLimit,$script:hostFloor,$script:rssCeiling,[uint32]1,[int]0,'',$false)
    }
    catch { $errorText = $_.Exception.ToString() }
    finally {
        $watch.Stop();$journal.Dispose()
        if ($null -eq $oldEnv) { Remove-Item Env:F01R_A002_TIMING_BLOCK -ErrorAction SilentlyContinue } else { $env:F01R_A002_TIMING_BLOCK = $oldEnv }
    }
    $stdout = Join-Path $runDir 'stdout.log'
    $journalLines = @(Get-Content -LiteralPath $journalPath -ErrorAction SilentlyContinue)
    $admitLine = $journalLines | Where-Object { $_ -match '"kind":"process_admitted"' } | Select-Object -First 1
    $affinity = $null
    if ($admitLine) { $affinity = (($admitLine | ConvertFrom-Json).payload_json | ConvertFrom-Json).affinity_mask }
    if ($null -eq $affinity) { throw "$Version affinity admission receipt missing" }
    $childCpu = if ($result) { [double]$result.CpuSeconds } else { [math]::Max(0,$script:proc.TotalProcessorTime.TotalSeconds - $beforeCpu) }
    $childWall = if ($result) { [double]$result.WallSeconds } else { $watch.Elapsed.TotalSeconds }
    Charge-Event ('CHILD_' + $Version) $childCpu $childWall $(if ($result -and $result.ExitCode -eq 0 -and -not $result.Guard) { 'EXIT_ZERO' } else { 'CHILD_FAILURE' }) ([ordered]@{ pair_id=$PairId; executable=$exe; binary_sha256=$pin; exit_code=$(if($result){$result.ExitCode}else{$null}); guard=$(if($result){$result.Guard}else{$errorText}); peak_rss_bytes=$(if($result){$result.PeakWorkingSet}else{0}); peak_threads=$(if($result){$result.PeakThreads}else{0}); job_process_count=$(if($result){$result.JobTotalProcesses}else{0}); max_background_cpu_percent=$(if($result){$result.MaxBackgroundCpuPercent}else{$null}); affinity_mask=$affinity })
    if (-not $result -or $result.ExitCode -ne 0 -or $result.Guard) { throw "$Version guarded child failed: $errorText" }
    $parsed = Parse-ChildOutput $Version $stdout $Population $Stratum $Fanout $Replicate
    return [pscustomobject]@{ version=$Version; exit_code=$result.ExitCode; binary_sha256=$pin; cpu_seconds=$result.CpuSeconds; wall_seconds=$result.WallSeconds; peak_rss_bytes=$result.PeakWorkingSet; peak_threads=$result.PeakThreads; job_process_count=$result.JobTotalProcesses; max_background_cpu_percent=$result.MaxBackgroundCpuPercent; affinity_mask=$affinity; run_dir=$runDir; output_digest_by_arm=$parsed.ByArm; result_rows=$parsed.ResultCount; economic_rows=$parsed.EconomicCount }
}

function Get-PostCellCpu {
    $cpuBefore = $script:proc.TotalProcessorTime.TotalSeconds
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $values = @(Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 1 -MaxSamples 1 -ErrorAction Stop | ForEach-Object { [math]::Round($_.CounterSamples[0].CookedValue,3) })
    $watch.Stop()
    Charge-Event 'POST_CELL_CPU_SAMPLE' ($script:proc.TotalProcessorTime.TotalSeconds - $cpuBefore) $watch.Elapsed.TotalSeconds $(if($values.Count -eq 1 -and $values[0] -le 20){'PASS'}else{'CONTAMINATED'}) ([ordered]@{host_cpu_percent=$(if($values.Count -eq 1){$values[0]}else{$null});limit_percent=20.0})
    if ($values.Count -ne 1) { return $null }
    return [double]$values[0]
}

function Get-Ratio([double]$Numerator, [double]$Denominator) {
    if ($Denominator -le 0) { return $null }
    return [math]::Round($Numerator / $Denominator, 6)
}

function Run-Pair($Cell, [string]$Tier, [int]$Retry = 0) {
    $cellKey = "$Tier-$($Cell.population)-$($Cell.stratum)-M$($Cell.fanout)-r$($Cell.replicate)"
    $pairId = $cellKey + $(if ($Retry -gt 0) { '-retry' + $Retry } else { '' })
    if ($script:ledger.a004_cpu_remaining_seconds -lt 42 -or $script:ledger.a004_wall_remaining_seconds -lt 102) { throw 'Insufficient budget reserve for a full a002/a003 pair.' }
    Write-Output "PAIR preflight $pairId"
    $pinWatch=[Diagnostics.Stopwatch]::StartNew();$pinCpuBefore=$script:proc.TotalProcessorTime.TotalSeconds
    $custodyNow=Get-Content -Raw -LiteralPath $custodyPath|ConvertFrom-Json
    if((Hash-File $script:binA2) -ne '2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060' -or (Hash-File $script:binA3) -ne '424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d'){throw 'Paired executable pin mismatch'}
    $fixture=Join-Path $a3 ('data\'+$Cell.population+'.tsv')
    $fixturePin=@((Get-Content -Raw -LiteralPath (Join-Path $a3 'results\A003-OPTIMIZATION-SOURCE-MANIFEST-V01.json')|ConvertFrom-Json).source_files|Where-Object {$_.path -eq ('data\'+$Cell.population+'.tsv')})
    if($fixturePin.Count -ne 1 -or (Hash-File $fixture) -ne $fixturePin[0].sha256){throw 'Frozen fixture pin mismatch'}
    foreach($ver in @('a002','a003')){$entry=@($custodyNow.staged_slabs|Where-Object {$_.population -eq $Cell.population -and $_.binary -eq $ver});if($entry.Count -ne 1 -or (Hash-File $entry[0].staged_path) -ne $entry[0].sha256){throw "Staged slab pin mismatch for $ver/$($Cell.population)"}}
    $pinWatch.Stop();Charge-Event 'PAIR_PIN_RECHECK' ($script:proc.TotalProcessorTime.TotalSeconds-$pinCpuBefore) $pinWatch.Elapsed.TotalSeconds 'PASS' ([ordered]@{pair_id=$pairId;binary_hashes_checked=2;fixture_sha256=$fixturePin[0].sha256;slabs_checked=2})
    $preflight = Await-QuietWindow $Tier $Cell.index
    $even = ($Cell.replicate % 2 -eq 0)
    $order = if ($even) { @('A002','A003') } else { @('A003','A002') }
    if ($Retry -gt 0) { [array]::Reverse($order) }
    $pairStart = [DateTime]::UtcNow
    $child = @{}
    foreach ($version in $order) { $child[$version] = Run-Child $version $pairId $Cell.population $Cell.stratum $Cell.fanout $Cell.replicate }
    if ($child.A002.affinity_mask -ne $child.A003.affinity_mask) { throw 'Paired processes did not share the same affinity mask.' }
    $mismatch = [Collections.Generic.List[string]]::new()
    $ratios = [Collections.Generic.List[object]]::new()
    foreach ($arm in @('E0_DIRECT_EXACT','E1_SCALAR_ALLOWANCE','E2_ASYNC_RELATIONAL','E3_SIGNED_SPARSE_640','E4_HYBRID_PORTFOLIO','E5_ADAPTIVE_REBASE')) {
        $d2 = $child.A002.output_digest_by_arm[$arm].output_digest
        $d3 = $child.A003.output_digest_by_arm[$arm].output_digest
        if ($d2 -ne $d3) { $mismatch.Add($arm) }
        $e2 = $child.A002.output_digest_by_arm[$arm].economics
        $e3 = $child.A003.output_digest_by_arm[$arm].economics
        $e0_2 = $child.A002.output_digest_by_arm['E0_DIRECT_EXACT'].economics
        $e0_3 = $child.A003.output_digest_by_arm['E0_DIRECT_EXACT'].economics
        $ratios.Add([ordered]@{
            arm=$arm; output_digest_a002=$d2; output_digest_a003=$d3; digest_match=($d2 -eq $d3)
            a003_over_a002_p50=Get-Ratio ([double]$e3.p50_ns) ([double]$e2.p50_ns)
            a003_over_a002_complete=Get-Ratio ([double]$e3.total_complete_ns_per_eye_case) ([double]$e2.total_complete_ns_per_eye_case)
            a002_arm_over_e0_p50=Get-Ratio ([double]$e2.p50_ns) ([double]$e0_2.p50_ns)
            a003_arm_over_e0_p50=Get-Ratio ([double]$e3.p50_ns) ([double]$e0_3.p50_ns)
            a002_arm_over_e0_complete=Get-Ratio ([double]$e2.total_complete_ns_per_eye_case) ([double]$e0_2.total_complete_ns_per_eye_case)
            a003_arm_over_e0_complete=Get-Ratio ([double]$e3.total_complete_ns_per_eye_case) ([double]$e0_3.total_complete_ns_per_eye_case)
        })
    }
    $postCpu = Get-PostCellCpu
    $contaminated = ($null -eq $postCpu -or $postCpu -gt 20.0)
    $pair = [ordered]@{
        schema='CHIASMA-F01R-A004-PAIRED-CELL-V01';tier=$Tier;pair_id=$pairId;population=$Cell.population;stratum=$Cell.stratum;fanout=$Cell.fanout;replicate=$Cell.replicate;retry=$Retry
        started_utc=$pairStart.ToString('o');finished_utc=[DateTime]::UtcNow.ToString('o');launch_order=$order;preflight=$preflight;post_cell_host_cpu_percent=$postCpu;contaminated=$contaminated
        a002=$child.A002;a003=$child.A003;arm_comparisons=@($ratios);output_digest_mismatches=@($mismatch)
        arm_scope=[ordered]@{E2='EXACT_FALLBACK_NO_ADMITTED_MULTIANCHOR_LINEAGE';E4='EXACT_FALLBACK_NO_ADMITTED_MULTIANCHOR_LINEAGE';E5='PRIOR_OPCOUNT_SELECTOR'}
    }
    Append-JsonLine $pairLogPath $pair
    $script:allPairs.Add($pair)
    Write-Output ("PAIR complete {0}; host-post={1}; contaminated={2}" -f $pairId,$postCpu,$contaminated)
    if ($mismatch.Count -gt 0) { throw ('Inline result digest mismatch: ' + ($mismatch -join ',')) }
    return $pair
}

function Median([double[]]$Values) {
    if ($Values.Count -eq 0) { return $null }
    $sorted = @($Values | Sort-Object)
    $m = [int][math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2) { return [double]$sorted[$m] }
    return ([double]$sorted[$m-1] + [double]$sorted[$m]) / 2.0
}

function Write-Summary([string]$Tier2State) {
    $cellSummaries = @()
    $validPairs = @($script:allPairs | Where-Object { -not $_.contaminated })
    $groups = $validPairs | Group-Object { "$($_.population)|$($_.stratum)|$($_.fanout)" }
    foreach ($group in $groups) {
        $items = @($group.Group)
        foreach ($arm in @('E0_DIRECT_EXACT','E1_SCALAR_ALLOWANCE','E2_ASYNC_RELATIONAL','E3_SIGNED_SPARSE_640','E4_HYBRID_PORTFOLIO','E5_ADAPTIVE_REBASE')) {
            $a2 = @($items | ForEach-Object { $_.a002.output_digest_by_arm[$arm].economics })
            $a3r = @($items | ForEach-Object { $_.a003.output_digest_by_arm[$arm].economics })
            $ratios = @($items | ForEach-Object { $_.arm_comparisons | Where-Object arm -eq $arm })
            $cellSummaries += [ordered]@{
                population=$items[0].population;stratum=$items[0].stratum;fanout=$items[0].fanout;arm=$arm;valid_replicates=$items.Count
                a002_p50_of_round_p50_ns=Median @($a2 | ForEach-Object {[double]$_.p50_ns})
                a003_p50_of_round_p50_ns=Median @($a3r | ForEach-Object {[double]$_.p50_ns})
                a002_total_complete_ns_per_eye_case=Median @($a2 | ForEach-Object {[double]$_.total_complete_ns_per_eye_case})
                a003_total_complete_ns_per_eye_case=Median @($a3r | ForEach-Object {[double]$_.total_complete_ns_per_eye_case})
                paired_median_a003_over_a002_p50=Median @($ratios | ForEach-Object {[double]$_.a003_over_a002_p50})
                paired_median_a003_over_a002_complete=Median @($ratios | ForEach-Object {[double]$_.a003_over_a002_complete})
                a002_total_complete_cross_replicate_spread_ns=$(if($a2.Count -gt 1){[math]::Round((($a2|Measure-Object total_complete_ns_per_eye_case -Maximum).Maximum)-(($a2|Measure-Object total_complete_ns_per_eye_case -Minimum).Minimum),3)}else{$null})
                a003_total_complete_cross_replicate_spread_ns=$(if($a3r.Count -gt 1){[math]::Round((($a3r|Measure-Object total_complete_ns_per_eye_case -Maximum).Maximum)-(($a3r|Measure-Object total_complete_ns_per_eye_case -Minimum).Minimum),3)}else{$null})
                a002_p95_ns=@($a2|ForEach-Object{[double]$_.p95_ns})
                a003_p95_ns=@($a3r|ForEach-Object{[double]$_.p95_ns})
                a002_p99_ns=@($a2|ForEach-Object{[double]$_.p99_ns})
                a003_p99_ns=@($a3r|ForEach-Object{[double]$_.p99_ns})
                a002_iqr_ns=@($a2|ForEach-Object{[double]$_.iqr_ns})
                a003_iqr_ns=@($a3r|ForEach-Object{[double]$_.iqr_ns})
            }
        }
    }
    $out=[ordered]@{
        schema='CHIASMA-F01R-A004-PAIRED-ECONOMICS-V01';campaign='abyss-chiasma-folded-eye-f01-r-v01';attempt='phase-h-a003-a004';qualification='HOLD'
        disposition=$script:status;stop_reason=$script:stopReason;tier1_complete=$script:tier1Complete;tier2_disposition=$Tier2State
        pins=[ordered]@{a002='2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060';a003='424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d'}
        accounting=[ordered]@{planned_tier1_cells=12;planned_tier1_replicates=3;planned_tier1_pairs=36;spec_parenthetical_child_run_count='24 (conflicts with 12 x 3 paired replicates)';executed_pairs=$script:allPairs.Count;child_processes=$script:allPairs.Count*2;contaminated_pairs=@($script:allPairs|Where-Object contaminated).Count;all_inline_digests_match=(@($script:allPairs|Where-Object {$_.output_digest_mismatches.Count -gt 0}).Count -eq 0)}
        summary=$cellSummaries;raw_pairs=@($script:allPairs);usage_journal='A004-USAGE-LEDGER-V01.jsonl';paired_run_journal='A004-PAIRED-RUNS-V01.jsonl';rust_recompile=false;parity_rerun=false
    }
    [IO.File]::WriteAllText($summaryPath,($out|ConvertTo-Json -Depth 20),$utf8)
}

try {
    $startupWatch.Stop()
    Charge-Event 'RUNNER_INITIALIZATION' $script:proc.TotalProcessorTime.TotalSeconds-$script:initialCpu $startupWatch.Elapsed.TotalSeconds 'READY' ([ordered]@{powershell_runner=$PSCommandPath;rust_recompile=$false;helper_source='pinned A003 resource guard; in-memory Add-Type'})
    $helperWatch = [Diagnostics.Stopwatch]::StartNew()
    Add-Type -Path (Join-Path $a3 'scripts\F01R-ResourceGuard-A003-V02.cs')
    $helperWatch.Stop()
    Charge-Event 'RESOURCE_GUARD_LOAD' 0.1 $helperWatch.Elapsed.TotalSeconds 'READY' ([ordered]@{source='A003 pinned C# guard';build_target='none';rust_recompile=$false})
    $custody = Get-Content -Raw -LiteralPath $custodyPath | ConvertFrom-Json
    if ($custody.result -ne 'PINNED_INPUTS_AND_D_SLABS_VERIFIED__A002_PIN_TRANSITIVELY_RECONCILED') { throw 'Custody receipt not admitted' }
    if ((Hash-File $script:binA2) -ne '2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060' -or
        (Hash-File $script:binA3) -ne '424a44003c0fac6de620b2ba10451a8bb6a281bd8d20c3193e80c629cf60142d') { throw 'Pre-run binary pin mismatch' }
    $baselineManifest=Join-Path $a2 'results\ARTIFACT-SHA256-MANIFEST-V03.json'
    $sourceBaseline=Join-Path $a3 'results\A003-SOURCE-BASELINE-V01.json'
    if((Hash-File $baselineManifest) -ne '2619c14aa394c18ca27fa4e83c97601ed7e3c01893ee4bbbb1257c389cb81219' -or
       (Hash-File (Join-Path $a3 'results\A003-OPTIMIZATION-SOURCE-MANIFEST-V01.json')) -ne 'bbd5cb0f16285849c4f2a13f0a7c2b12ece69594cc67a3dc857818c0bc3361ce' -or
       (Hash-File (Join-Path $a3 'results\A003-ARTIFACT-SHA256-MANIFEST-V01.json')) -ne '22c4d8cf969407025cc8e4be264fe5879305e9c91c9231fe7cd833dfec956451') { throw 'Pinned manifest hash changed before execution' }
    $m2=Get-Content -Raw -LiteralPath $baselineManifest|ConvertFrom-Json
    $e2=@($m2.external_artifacts|Where-Object {$_.path -eq $script:binA2})
    $b3=Get-Content -Raw -LiteralPath $sourceBaseline|ConvertFrom-Json
    if($e2.Count -ne 1 -or $e2[0].sha256 -ne '2fba1dbefaf967615b1bf70713f44c09401b88b49af4b500dd383cee720c5060' -or $b3.parent_binary_sha256 -ne $e2[0].sha256){throw 'A002 transitive pin reconciliation failed'}
    $cells = [Collections.Generic.List[object]]::new()
    $idx = 0
    foreach ($fanout in @(1,64)) { foreach ($population in @('DEV','SELECT','STRESS')) { foreach ($stratum in @('warm','cold')) { $idx++; foreach ($rep in 1..3) { $cells.Add([pscustomobject]@{index=$idx;population=$population;stratum=$stratum;fanout=$fanout;replicate=$rep}) } } } }
    $rng = [Random]::new(20261217)
    for ($i=$cells.Count-1; $i -gt 0; $i--) { $j=$rng.Next(0,$i+1);$tmp=$cells[$i];$cells[$i]=$cells[$j];$cells[$j]=$tmp }
    $tier1Clean = $true
    foreach ($cell in $cells) {
        $attemptNo = 0
        while ($true) {
            $attemptNo++
            $pair = Run-Pair $cell 'Tier1' $(if($attemptNo -gt 1){1}else{0})
            if (-not $pair.contaminated) { break }
            if ($attemptNo -ge 2) { $tier1Clean=$false;throw 'Tier1 paired replicate remained contaminated after one retry.' }
            Write-Output "Contaminated pair $($pair.pair_id); retrying once with reversed order."
        }
    }
    $script:tier1Complete = $tier1Clean -and $script:allPairs.Count -ge 36
    if (-not $script:tier1Complete) { throw 'Tier1 did not complete cleanly.' }
    $script:status = 'TIER1_COMPLETE'
    Save-Ledger
    if (-not $Tier1Only -and $script:ledger.a004_wall_remaining_seconds -ge 350 -and $script:ledger.a004_cpu_remaining_seconds -ge 120) {
        $script:tier2Disposition = 'ELIGIBLE'
        $cells2 = [Collections.Generic.List[object]]::new();$idx=0
        foreach ($fanout in @(4,16)) { foreach ($population in @('DEV','SELECT','STRESS')) { foreach ($stratum in @('warm','cold')) { $idx++;foreach($rep in 1..3){$cells2.Add([pscustomobject]@{index=$idx;population=$population;stratum=$stratum;fanout=$fanout;replicate=$rep})} } } }
        for ($i=$cells2.Count-1; $i -gt 0; $i--) { $j=$rng.Next(0,$i+1);$tmp=$cells2[$i];$cells2[$i]=$cells2[$j];$cells2[$j]=$tmp }
        foreach ($cell in $cells2) {
            $pair=Run-Pair $cell 'Tier2' 0
            if ($pair.contaminated) { $pair2=Run-Pair $cell 'Tier2' 1;if($pair2.contaminated){throw 'Tier2 pair contaminated after one retry.'} }
        }
        $script:tier2Disposition='COMPLETE'
        $script:status='FRONTIER_CLOSED'
    }
    elseif ($script:tier1Complete) {
        $script:tier2Disposition='SKIPPED_BUDGET_GATE_OR_TIER1_ONLY'
        $script:status='FRONTIER_CLOSED'
    }
}
catch {
    if (-not $script:stopReason) { $script:stopReason = $_.Exception.Message }
    if ($script:status -eq 'RUNNING' -or $script:status -eq 'TIER1_COMPLETE') {
        if ($script:stopReason -match 'quiet-host retries') { $script:status='F01_R_PHASE_H_PARTIAL__QUIET_HOST_BLOCKED' }
        elseif ($script:stopReason -match 'budget|cap|reserve') { $script:status='F01_R_PHASE_H_PARTIAL__RESOURCE_BLOCKED' }
        else { $script:status='F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER' }
    }
}
finally {
    Save-Ledger
    Write-Summary $script:tier2Disposition
    Write-Output ("A004 status={0}; pairs={1}; A004 remaining={2} CPU s / {3} wall s; tier2={4}" -f $script:status,$script:allPairs.Count,$script:ledger.a004_cpu_remaining_seconds,$script:ledger.a004_wall_remaining_seconds,$script:tier2Disposition)
}
