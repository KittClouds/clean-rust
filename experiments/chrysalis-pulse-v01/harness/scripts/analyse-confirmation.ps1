# Analyses the confirmation runs (seeds 101-103) against the frozen selection rules.
# Reads: PULSE-SCREENING-CELLS-V01.csv (exact screening bound), receipts/raw/pu06-confirm-*.
# Writes: PULSE-CONFIRMATION-SUMMARY-V01.json (campaign root). No source text, no identifiers.
#
# Rules applied exactly as registered:
#   Selection set: P0-P3 only (amendment A-03). Sensitivity arms are reported, not selected.
#   Regret: policy work / best of P0-P3 in the same (workload, base, seed) cell; work = merged + span proxy.
#   Confirmation bound: P0's maximum screening regret, unrounded, computed from integer work sums.
#   Responsiveness: median over seeds of each cell's maximum single-operation latency, against 1.5 x P0 median.
#   P5 clauses: (a) no fixed policy keeps max regret <= 1.10 across all cells; (b) some workload has regret > 2.0 under every fixed policy.

$ErrorActionPreference = 'Stop'
$campaign = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$raw = Join-Path $campaign 'receipts\raw'
$policies = @('P0', 'P1', 'P2', 'P3')

function Read-Lines($path) {
  if (-not (Test-Path $path)) { return @() }
  return @(Get-Content $path | Where-Object { $_.Trim() -ne '' } | ForEach-Object { $_ | ConvertFrom-Json })
}
function Median($values) {
  $s = @($values | Sort-Object)
  $n = $s.Count
  if ($n -eq 0) { return $null }
  if ($n % 2 -eq 1) { return [double]$s[($n - 1) / 2] }
  return ([double]$s[$n / 2 - 1] + [double]$s[$n / 2]) / 2.0
}

# ---- 1. Screening bound, exact and unrounded (A-03: P0's maximum screening regret under the A-02 sum)
$csv = Import-Csv (Join-Path $campaign 'PULSE-SCREENING-CELLS-V01.csv')
$screen = @{}
foreach ($r in $csv) {
  $key = "$($r.workload)|$($r.base)|$($r.seed)"
  if (-not $screen.ContainsKey($key)) { $screen[$key] = @{} }
  $screen[$key][$r.policy] = [double]$r.work_sum
}
$screenRows = foreach ($key in $screen.Keys) {
  $work = $screen[$key]
  $best = ($policies | ForEach-Object { $work[$_] } | Measure-Object -Minimum).Minimum
  $bestPolicies = @($policies | Where-Object { $work[$_] -eq $best })
  [pscustomobject]@{ cell = $key; p0Regret = $work['P0'] / $best; bestPolicies = ($bestPolicies -join '+') }
}
$screenBound = ($screenRows | Measure-Object -Property p0Regret -Maximum).Maximum
$screenBoundCell = ($screenRows | Sort-Object p0Regret -Descending | Select-Object -First 1).cell
$screenBestCounts = @{}
foreach ($row in $screenRows) { $screenBestCounts[$row.bestPolicies] = 1 + [int]$screenBestCounts[$row.bestPolicies] }

# ---- 2. Confirmation cells (P0-P3 selection set)
$confVerify = @(Read-Lines (Join-Path $raw 'pu06-confirm-p0-p3-records.jsonl')) | Where-Object { $_.pass -eq 'verify' }
$confTiming = @(Read-Lines (Join-Path $raw 'pu06-confirm-p0-p3-records.jsonl')) | Where-Object { $_.pass -eq 'timing' }
$cells = @{}
foreach ($v in $confVerify) {
  $key = "$($v.workload)|$($v.base)|$($v.seed)"
  if (-not $cells.ContainsKey($key)) { $cells[$key] = @{} }
  $cells[$key][$v.policy.id] = [pscustomobject]@{
    work = [double]$v.proxies.rebuild_keys_merged + [double]$v.proxies.span_moves
    merged = [double]$v.proxies.rebuild_keys_merged
    span = [double]$v.proxies.span_moves
    status = $v.status
    fault = $v.fault
    failedRebuilds = [int]$v.metrics.failed_rebuilds
    trace = $v.trace_sha256
  }
}
$complete = @($cells.Keys | Where-Object { $cellKey = $_; @($policies | Where-Object { $cells[$cellKey].ContainsKey($_) }).Count -eq 4 })
$regret = @{}
foreach ($p in $policies) { $regret[$p] = @() }
$regretByWorkload = @{}
foreach ($key in $complete) {
  $wl = $key.Split('|')[0]
  $best = ($policies | ForEach-Object { $cells[$key][$_].work } | Measure-Object -Minimum).Minimum
  foreach ($p in $policies) {
    $r = $cells[$key][$p].work / $best
    $regret[$p] += [pscustomobject]@{ cell = $key; regret = $r }
    if (-not $regretByWorkload.ContainsKey("$p|$wl")) { $regretByWorkload["$p|$wl"] = @() }
    $regretByWorkload["$p|$wl"] += $r
  }
}
$maxRegret = @{}; foreach ($p in $policies) { $maxRegret[$p] = ($regret[$p] | Measure-Object -Property regret -Maximum).Maximum }
$p0ConfBoundPass = ($maxRegret['P0'] -le $screenBound)

# ---- 3. Responsiveness: median over seeds of each cell's maximum single-operation latency, against 1.5 x P0
$latency = @{}
foreach ($t in $confTiming) {
  $key = "$($t.workload)|$($t.base)|$($t.seed)|$($t.policy.id)"
  $latency[$key] = [double]$t.latency_ns.max / 1e6
}
$respRows = @()
foreach ($wl in @('W0','W1','W2','W3','W4','W5')) {
  foreach ($base in @(50000, 200000)) {
    $medP0 = Median (@(101,102,103) | ForEach-Object { $latency["$wl|$base|$_|P0"] })
    foreach ($p in $policies) {
      $med = Median (@(101,102,103) | ForEach-Object { $latency["$wl|$base|$_|$p"] })
      $ratio = if ($medP0 -gt 0) { $med / $medP0 } else { $null }
      $respRows += [pscustomobject]@{ workload = $wl; base = $base; policy = $p; medianMaxMs = [math]::Round($med, 3); p0MedianMaxMs = [math]::Round($medP0, 3); ratioToP0 = [math]::Round($ratio, 3); passes = ($med -le 1.5 * $medP0) }
    }
  }
}

# ---- 4. Resource envelope (sampled maxima, 2 GiB research guard)
$peakMax = 0.0; $peakViolations = 0; $nonzeroExit = 0
foreach ($f in @('pu06-confirm-p0-p3-peak.jsonl','pu06-confirm-p1-dels015-peak.jsonl')) {
  foreach ($p in (Read-Lines (Join-Path $raw $f))) {
    $peakMax = [math]::Max($peakMax, [double]$p.peak_working_set_bytes)
    if ([double]$p.peak_working_set_bytes -ge 2GB) { $peakViolations++ }
    if ([int]$p.exit_code -ne 0) { $nonzeroExit++ }
  }
}

# ---- 5. P5 clauses, exactly as registered, on confirmation seeds
$maxRegretAllFixed = @($policies | ForEach-Object { $maxRegret[$_] })
$clauseA = (@($policies | Where-Object { $maxRegret[$_] -le 1.10 }).Count -eq 0)
$workloads = @('W0','W1','W2','W3','W4','W5')
$clauseB = $false; $clauseBWorkload = ''
foreach ($wl in $workloads) {
  $allAbove = $true
  foreach ($p in $policies) {
    $m = ($regretByWorkload["$p|$wl"] | Measure-Object -Maximum).Maximum
    if (-not ($m -gt 2.0)) { $allAbove = $false }
  }
  if ($allAbove) { $clauseB = $true; $clauseBWorkload = $wl }
}

# ---- 6. Sensitivity arm (P1 deletes 0.15), reported only
$sensVerify = @(Read-Lines (Join-Path $raw 'pu06-confirm-p1-dels015-records.jsonl')) | Where-Object { $_.pass -eq 'verify' }
$sensRegret = @()
foreach ($v in $sensVerify) {
  $key = "$($v.workload)|$($v.base)|$($v.seed)"
  if ($complete -notcontains $key) { continue }
  $best = ($policies | ForEach-Object { $cells[$key][$_].work } | Measure-Object -Minimum).Minimum
  $sensRegret += [pscustomobject]@{ cell = $key; regret = ([double]$v.proxies.rebuild_keys_merged + [double]$v.proxies.span_moves) / $best }
}

$summary = [ordered]@{
  schema = 'pulse-confirmation-summary/v01'
  campaign = 'LEXICON-CHRYSALIS-PULSE-V01'
  status = 'ai-only, exploratory. Generated by harness/scripts/analyse-confirmation.ps1 from receipts/raw. Not human-adjudicated. Not a production approval.'
  selection_set = $policies
  screening_bound = [ordered]@{
    definition = "P0 maximum screening regret over 36 cells under the A-02 sum, computed from integer work sums (unrounded)."
    value_repr = $screenBound.ToString('R', [Globalization.CultureInfo]::InvariantCulture)
    value_rounded_4dp = [math]::Round($screenBound, 4)
    attained_in_cell = $screenBoundCell
    screening_best_policy_counts = $screenBestCounts
  }
  confirmation_cells_complete = $complete.Count
  confirmation_verify_ok = @($confVerify | Where-Object { $_.status -eq 'ok' }).Count
  confirmation_verify_total = $confVerify.Count
  confirmation_fault_not_none = @($confVerify | Where-Object { $_.fault -ne 'none' }).Count
  confirmation_failed_rebuilds = (@($confVerify | ForEach-Object { $_.metrics.failed_rebuilds }) | Measure-Object -Sum).Sum
  max_regret_confirmation = [ordered]@{}
  p0_confirmation_within_screening_bound = $p0ConfBoundPass
  p5_clause_a_fixed_policy_le_1_10 = $clauseA
  p5_clause_b_workload_all_fixed_above_2 = $clauseB
  p5_clause_b_workload = $clauseBWorkload
  p5_gate_opens = ($clauseA -or $clauseB)
  responsiveness_confirmation = $respRows
  resource = [ordered]@{ max_sampled_peak_working_set_bytes = $peakMax; cells_at_or_over_2_GiB = $peakViolations; nonzero_exit_codes = $nonzeroExit }
  sensitivity_p1_dels015 = [ordered]@{ cells = $sensRegret.Count; max_regret_vs_P0_to_P3_best = ($sensRegret | Measure-Object -Property regret -Maximum).Maximum; selectable = $false }
}
foreach ($p in $policies) { $summary.max_regret_confirmation[$p] = [math]::Round($maxRegret[$p], 6) }
$out = Join-Path $campaign 'PULSE-CONFIRMATION-SUMMARY-V01.json'
[System.IO.File]::WriteAllText($out, ($summary | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
"confirmation cells complete: $($complete.Count)"
"screening bound (unrounded): $($summary.screening_bound.value_repr)  attained in $screenBoundCell"
"confirmation max regret: " + (($policies | ForEach-Object { "$_ " + ('{0:N6}' -f $maxRegret[$_]) }) -join ' | ')
"P0 within screening bound: $p0ConfBoundPass"
"P5 clause a (fixed <=1.10 exists is false if none): $clauseA ; clause b: $clauseB $clauseBWorkload ; gate opens: $($clauseA -or $clauseB)"
"resource: max sampled peak {0:N0} bytes; cells at or over 2 GiB: {1}; nonzero exits: {2}" -f $peakMax, $peakViolations, $nonzeroExit
"wrote $out"
