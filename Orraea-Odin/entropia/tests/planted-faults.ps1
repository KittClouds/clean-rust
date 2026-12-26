# Plants one fault at a time in a copy of the package and checks that the gates, the tamper sweep or the Python check
# notices it. The unchanged package has to pass first; build-entropia.ps1 makes sure of that.
# Three workers share the list, each with its own folder. The copies are built with -o:minimal to save time.
param([string]$Package, [string]$Work, [string]$Out, [int]$Worker = -1)
$workers = 3
$ErrorActionPreference = 'Stop'
$faults = @(
  @('src/octava.odin', 'return {-x[3], x[0], x[1], x[2]}', 'return {x[3], x[0], x[1], x[2]}', 'zeta^4 = +1'),
  @('src/octava.odin', 'return {x[0], -x[3], -x[2], -x[1]}', 'return {x[0], -x[3], x[2], -x[1]}', 'conjugate keeps the sign of zeta^2'),
  @('src/octava.odin', 'a * b - a * d + b * c + c * d', 'a * b + a * d + b * c + c * d', 'wrong sign in the squared norm'),
  @('src/octava.odin', '((x[0] ~ x[2]) | (x[1] ~ x[3])) & 1 == 0', '(x[0] ~ x[2]) & 1 == 0', 'half of the divisibility test'),
  @('src/octava.odin', 'if x & cb == 0 {', 'if x & cb != 0 {', 'controlled gate acts on the wrong half'),
  @('src/octava.odin', 'du * du > (dv * dv) << 1', 'du * du > dv * dv', 'comparison forgets the factor 2'),
  @('src/octava.odin', ' || sum_v != 0 { return .REFUSED_NON_UNITARY', ' { return .REFUSED_NON_UNITARY', 'norm check ignores the sqrt(2) part'),
  @('src/octava.odin', 'SAFE_MAX_SDE :: i32(61)', 'SAFE_MAX_SDE :: i32(62)', 'exponent limit off by one'),
  @('src/octava.odin', "raw_CH(vec, 1 << uint(ctrl), 1 << uint(targ))`n`thalve(vec)", 'halve(vec)', 'refused gate leaves a damaged state'),
  @('src/octava.odin', 'mid := ll >> 64 + (cross & LOW) << 1', 'mid := (cross & LOW) << 1', 'lost carry in the 256-bit square'),
  @('src/density.odin', '(v1 * v1) << 1 + r.coh_u << 1', '(v1 * v1) << 1 + r.coh_u', 'purity counts the off-diagonal once'),
  @('src/density.odin', 'oct_mul(a0, oct_conj(a1))', 'oct_mul(a0, a1)', 'partial trace without conjugation'),
  @('src/density.odin', 'st.amp[e << 2 | i0], st.amp[e << 2 | i1]', 'st.amp[e << 2 | i1], st.amp[e << 2 | i0]', 'pair block transposed'),
  @('src/density.odin', '.FULL if u == 0 && v == 0 else', '.FULL if v == 0 else', 'orthogonality test looks at half the number'),
  @('src/collision.odin', 'for k := steps; k >= 1; k -= 1', 'for k := steps; k >= 2; k -= 1', 'reversal stops one step early'),
  @('src/darwinism.odin', 'undo = FRAGMENTS - 1', 'undo = FRAGMENTS', 'the last copy is undone too'),
  @('src/dfs_kraus.odin', '3 if mode == .INDEPENDENT else 2', '2', 'negative control uses the shared partner'),
  @('src/dfs_kraus.odin', 'out.r01 = oct_mul_sqrt2(in_.r01)', 'out.r01 = in_.r01 + in_.r01', 'channel without damping'),
  @('src/types.odin', 'if !fits_i64(pur_u) || !fits_i64(pur_v)', 'if !fits_i64(pur_v)', 'purity cut to 64 bits'),
  @('src/types.odin', "`th = mix(h, r.aux_u64)`n", '', 'chain leaves out one field'),
  @('cold/cold.odin', ' || h.reserved != {}', '', 'unused header bytes not checked'),
  @('cold/cold.odin', 'if h.final_root != root { return 0, .CHAIN }', '', 'final root not checked')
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
  $null = python -I -B "$Package/oracles/verify_entropia.py" "$Work/out/entropia_run_raw.json" "$Work/out/entropia_snapshot.bin" "$Work/out/o.json" 2>$null
  if ($LASTEXITCODE -ne 0) { $by += 'Python check' }
  $rows += [ordered]@{ number = $number; fault = $f[3]; file = $f[0]; caught = $by.Count -gt 0; caught_by = @($by) }
  Write-Host ("{0,-9} {1}  [{2}]" -f $(if ($by.Count) { 'CAUGHT' } else { 'MISSED' }), $f[3], ($by -join ', '))
}
$caught = @($rows | Where-Object { $_.caught }).Count
[IO.File]::WriteAllText($Out, ([ordered]@{ planted = $rows.Count; caught = $caught; compiler_cpu_seconds = [math]::Round($cpu, 1); faults = $rows } | ConvertTo-Json -Depth 5) + "`n", $utf8)
