# Plants one fault at a time in a copy of the package and checks that the gates, the tamper sweep or the Python check
# notices it. The unchanged package has to pass first; build-epr.ps1 makes sure of that.
# Three workers share the list, each with its own folder. The copies are built with -o:minimal to save time.
param([string]$Package, [string]$Work, [string]$Out, [int]$Worker = -1)
$workers = 3
$ErrorActionPreference = 'Stop'
$faults = @(
  @('src/octava.odin', 'return {-x[3], x[0], x[1], x[2]}', 'return {x[3], x[0], x[1], x[2]}', 'zeta^4 = +1'),
  @('src/octava.odin', 'a * b - a * d + b * c + c * d', 'a * b + a * d + b * c + c * d', 'wrong sign in the squared norm'),
  @('src/octava.odin', ' || sum_v != 0 { return .REFUSED_NON_UNITARY', ' { return .REFUSED_NON_UNITARY', 'norm check ignores the sqrt(2) part'),
  @('src/octava.odin', 'mid := ll >> 64 + (cross & LOW) << 1', 'mid := (cross & LOW) << 1', 'lost carry in the 256-bit square'),
  @('src/octava.odin', "raw_H(vec, 1 << uint(q))`n`thalve(vec)", 'halve(vec)', 'refused gate leaves a damaged state'),
  @('src/bell.odin', 'return 2 if bit == 0 else 6', 'return 6 if bit == 0 else 2', 'Pauli Y with the opposite sign'),
  @('src/bell.odin', '+ (x[1] * y[1]) << 1', '+ x[1] * y[1]', 'sqrt(2) times sqrt(2) is 1'),
  @('src/bell.odin', 'CORR_MAX_SDE :: i32(24)', 'CORR_MAX_SDE :: i32(26)', 'exponent limit of correlations too high'),
  @('src/bell.odin', '{{}, {1, 0}, {1, 0}}, {{}, {1, 0}, {-1, 0}}', '{{}, {1, 0}, {1, 0}}, {{}, {1, 0}, {1, 0}}', 'one direction twice, one missing'),
  @('src/bell.odin', 'if real_less(m, y) { m, k = y, a }', 'if real_less(m, y) { m, k = y, i }', 'wrong setting reported'),
  @('src/bell.odin', '.OK_ABOVE_QUANTUM if real_less({0, den << 1}, s)', '.OK_ABOVE_QUANTUM if !real_less(s, {0, den << 1})', '2*sqrt(2) itself counted as beyond quantum'),
  @('src/werner.odin', 'for x in 0..<4 {', 'for x in 0..<3 {', 'noise without one of its four parts'),
  @('src/mermin.odin', 'm := p[0] - p[1] - p[2] - p[3]', 'm := p[0] - p[1] - p[2] + p[3]', 'wrong Mermin combination'),
  @('src/monogamy.odin', 'ab, ac := correlation(st, 0, 1), correlation(st, 0, 2)', 'ab, ac := correlation(st, 0, 1), correlation(st, 1, 2)', 'monogamy with the wrong pair'),
  @('src/monogamy.odin', 'x, y := t[a0][b] + t[a1][b], t[a0][b] - t[a1][b]', 'x, y := t[a0][b] + t[a1][b], t[a0][b] + t[a1][b]', 'monogamy with the wrong CHSH form'),
  @('src/polytopes.odin', ' || b0[0] != b0[2] || b0[1] != b0[3]', '', 'signaling checked on one side only'),
  @('src/polytopes.odin', 'max(rep.largest, sum - x << 1, x << 1 - sum)', 'max(rep.largest, sum - x << 1)', 'half of the CHSH expressions'),
  @('src/polytopes.odin', 'return class if negative_wide(u, v) else .REFUSED_SELECTION_BIAS', 'return class', 'losses ignored'),
  @('src/polytopes.odin', 'i128(singles) * i128(den) << 2 -', 'i128(singles) * i128(den) * 3 -', 'loss bound too low'),
  @('src/polytopes.odin', 'rep.single_b[k] += int(s[2 + k] & 1)', 'rep.single_b[k] += 1', 'lost clicks of B counted'),
  @('src/swapping.odin', 'return both(apply_CNOT(st, 1, 2), apply_H(st, 1))', 'return apply_CNOT(st, 1, 2)', 'Bell measurement without H'),
  @('src/swapping.odin', 'd << 3 | result << 1 | a', 'd << 3 | (result & 1) << 2 | (result >> 1) << 1 | a', 'result bits exchanged'),
  @('src/types.odin', 'if !fits_i64(val_u) || !fits_i64(val_v)', 'if !fits_i64(val_u)', 'value cut to 64 bits'),
  @('src/types.odin', "`th = mix(h, r.aux_u64)`n", '', 'chain leaves out one field'),
  @('cold/cold.odin', ' || h.reserved != {}', '', 'unused header bytes not checked')
)
$utf8 = New-Object Text.UTF8Encoding $false
if ($Worker -lt 0) {
  if (Test-Path $Work) { Remove-Item -Recurse -Force $Work }
  New-Item -ItemType Directory -Force $Work | Out-Null
  $jobs = 0..($workers - 1) | ForEach-Object {
    $p = Start-Process powershell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Package', "`"$Package`"", '-Work', "`"$Work/w$_`"", '-Out', "`"$Work/w$_.json`"", '-Worker', $_ -NoNewWindow -PassThru
    $null = $p.Handle; $p
  }
  $jobs | ForEach-Object { $_.WaitForExit() }
  $parts = 0..($workers - 1) | ForEach-Object { Get-Content -Raw "$Work/w$_.json" | ConvertFrom-Json }
  $rows = @($parts | ForEach-Object { $_.faults } | Sort-Object number)
  $caught = @($rows | Where-Object { $_.caught }).Count
  $cpu = ($parts | Measure-Object compiler_cpu_seconds -Sum).Sum
  [IO.File]::WriteAllText($Out, ([ordered]@{ planted = $faults.Count; caught = $caught; compiler_cpu_seconds = [math]::Round($cpu, 1); faults = $rows } | ConvertTo-Json -Depth 5) + "`n", $utf8)
  Write-Host "PLANTED $($faults.Count) CAUGHT $caught"
  exit $(if ($caught -eq $faults.Count -and $rows.Count -eq $faults.Count) { 0 } else { 1 })
}
$rows = @(); $cpu = 0.0
for ($number = $Worker; $number -lt $faults.Count; $number += $workers) {
  $f = $faults[$number]
  $dir = "$Work/pkg"
  if (Test-Path $dir) { Remove-Item -Recurse -Force $dir }
  New-Item -ItemType Directory -Force $dir | Out-Null
  foreach ($d in 'src', 'cold', 'cli') { Copy-Item -Recurse "$Package/$d" "$dir/$d" }
  $text = [IO.File]::ReadAllText("$dir/$($f[0])")
  if (([regex]::Matches($text, [regex]::Escape($f[1]))).Count -ne 1) { throw "not found exactly once: $($f[1])" }
  [IO.File]::WriteAllText("$dir/$($f[0])", $text.Replace($f[1], $f[2]), $utf8)
  $p = Start-Process odin -ArgumentList 'build', "`"$dir/cli`"", '-o:minimal', '-microarch:native', "-out:$Work/m.exe" -NoNewWindow -PassThru
  $null = $p.Handle; $p.WaitForExit(); $cpu += $p.TotalProcessorTime.TotalSeconds
  if ($p.ExitCode -ne 0) { throw "the planted fault does not compile: $($f[3])" }
  $said = & "$Work/m.exe" --out "$Work/out"
  $by = @()
  if ($LASTEXITCODE -ne 0) { $by += ($said | Where-Object { $_ -match ' FAIL ' } | ForEach-Object { $_.Substring(0, 5) }); if ($by.Count -eq 0) { $by += 'program stopped' } }
  $null = & "$Work/m.exe" --tamper-sweep --out "$Work/out"
  if ($LASTEXITCODE -ne 0 -and $by.Count -eq 0) { $by += 'tamper sweep' }
  if ($by.Count -eq 0) { # the slowest check runs only when nothing else noticed the fault
    $null = python -I -B "$Package/oracles/verify_epr.py" "$Work/out/epr_run_raw.json" "$Work/out/epr_snapshot.bin" "$Work/out/o.json" 2>$null
    if ($LASTEXITCODE -ne 0) { $by += 'Python check' }
  }
  $rows += [ordered]@{ number = $number; fault = $f[3]; file = $f[0]; caught = $by.Count -gt 0; caught_by = @($by) }
  Write-Host ("{0,-9} {1}  [{2}]" -f $(if ($by.Count) { 'CAUGHT' } else { 'MISSED' }), $f[3], ($by -join ', '))
}
$caught = @($rows | Where-Object { $_.caught }).Count
[IO.File]::WriteAllText($Out, ([ordered]@{ planted = $rows.Count; caught = $caught; compiler_cpu_seconds = [math]::Round($cpu, 1); faults = $rows } | ConvertTo-Json -Depth 5) + "`n", $utf8)
