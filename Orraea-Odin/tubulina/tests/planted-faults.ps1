# Plants one fault at a time in a copy of the package and checks that the gates, the tamper sweep or the Python check
# notices it. The unchanged package has to pass first; build-tubulina.ps1 makes sure of that.
# Four workers share the list, each with its own folder. Each copy gets its own program name, because Windows can keep
# the last one locked for a moment. The copies are built with -o:minimal to save time.
param([string]$Package, [string]$Work, [string]$Out, [int]$Worker = -1)
$workers = 4
$ErrorActionPreference = 'Stop'
$faults = @(
  @('src/lattice.odin', 'rotr64(w, seam) if p == 0 else w', 'rotr64(w, 0) if p == 0 else w', 'seam shift missing in one direction'),
  @('src/lattice.odin', '(dn | rt)', '(dn & rt)', 'another local rule'),
  @('src/lattice.odin', 'if (p + phase) & 1 == 0', 'if phase == 0', 'neighbours written in the same half-step'),
  @('src/lattice.odin', 'n += int(bits.count_ones(a[p] ~ b[p]))', 'n += int(bits.count_ones(a[p] | b[p]))', 'distance counts set dimers'),
  @('src/instability.odin', 'loss := u8(3) if c.credit < 0 else 1', 'loss := u8(2) if c.credit < 0 else 1', 'contested credit costs less'),
  @('src/instability.odin', 't.gtp_islands &~= 1 << new_len', '', 'islands never used up'),
  @('src/instability.odin', 'bits.count_leading_zeros(hit)', '(63 - bits.count_trailing_zeros(hit))', 'lowest island instead of the highest'),
  @('src/instability.odin', 't.mode, t.gtp_cap, t.rescued = .GROWING, 6, true', 't.mode, t.gtp_cap, t.rescued, t.tip_len = .GROWING, 6, true, t.tip_len - 2', 'credit in flight loses two dimers'),
  @('src/instability.odin', 'case .QUIESCE, .FENCE: return', 'case .FENCE: return {}; case .QUIESCE: return', 'FENCE sets out no Tau'),
  @('src/motors.odin', "t.occupied[m.p] &~= 1 << m.z`n`tm.state = how", 'm.state = how', 'a motor that left keeps its cell'),
  @('src/motors.odin', 'int(m.z) >= tip_len {', 'int(m.z) > tip_len {', 'a motor stands on a lost cell'),
  @('src/motors.odin', '} else if t.occupied[m.p] & (1 << (m.z - 1)) == 0 {', '} else {', 'Dynein ignores other motors'),
  @('src/motors.odin', '[3]u8{m.p, right, left}', '[3]u8{m.p, left, right}', 'sidestep to the left first'),
  @('src/motors.odin', 't.tau[m.p] & t.tau[right] & t.tau[left]', 't.tau[m.p]', 'a single Tau stops a Kinesin'),
  @('src/waveguide.odin', 'y = {-y[3], y[0], y[1], y[2]}', 'y = {y[3], y[0], y[1], y[2]}', 'zeta^4 = +1'),
  @('src/waveguide.odin', 'oct_mul_zeta(old[2 * p], -seam_r if p == 0 else 0)', 'oct_mul_zeta(old[2 * p], seam_r if p == 0 else 0)', 'no net phase around the ring'),
  @('src/waveguide.odin', 'r.sde >= 0 && r.sde < SAFE_MAX_SDE', 'r.sde >= 0 && r.sde <= SAFE_MAX_SDE', 'one more exponent allowed'),
  @('src/waveguide.odin', 'oct_mul_sqrt2(b), oct_mul_sqrt2(a)', 'oct_mul_sqrt2(a), oct_mul_sqrt2(b)', 'reflector lets everything through'),
  @('src/waveguide.odin', 'du * du > (dv * dv) << 1', 'du * du > dv * dv', 'comparison forgets the factor 2'),
  @('src/waveguide.odin', ' && sum_v == 0 else', '  else', 'norm check ignores the sqrt(2) part'),
  @('src/theories.odin', 'z += SEAM_SHIFT if helical else 0', 'z += 0', 'ring not bent along the helix'),
  @('src/theories.odin', 'if draw < 15', 'if draw < 20', 'too much decay'),
  @('src/theories.odin', '(a & b) | (a & c) | (b & c)', '(a & b) | c', 'vote favours one copy'),
  @('src/theories.odin', 'e[0] -= e[0] >> 3', 'e[0] -= e[0] >> 2', 'lowest mode decays like the others'),
  @('src/theories.odin', 'w | w << 1 | w >> 1', 'w | w << 1', 'antikinks stand still'),
  @('src/theories.odin', '(i >= hits && j >= hits)', '(i >= hits || j >= hits)', 'a hit site keeps its coherence'),
  @('src/theories.odin', 'a[j][k] = {i128(t[0]), -i128(t[1])}', 'a[j][k] = {i128(t[0]), i128(t[1])}', 'matrix not Hermitian'),
  @('src/theories.odin', 'out[j] += {t[0] * u[0] + t[1] * u[1], t[0] * u[1] - t[1] * u[0]}', 'out[j] += {t[0] * u[0] - t[1] * u[1], t[0] * u[1] + t[1] * u[0]}', 'seam phase the same in both directions'),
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
  $p = Start-Process odin -ArgumentList 'build', "`"$dir/cli`"", '-o:minimal', '-microarch:native', "-out:$Work/m$number.exe" -NoNewWindow -PassThru
  $null = $p.Handle; $p.WaitForExit(); $cpu += $p.TotalProcessorTime.TotalSeconds
  if ($p.ExitCode -ne 0) { throw "the planted fault does not compile: $($f[3])" }
  $said = & "$Work/m$number.exe" --out "$Work/out"
  $by = @()
  if ($LASTEXITCODE -ne 0) { $by += ($said | Where-Object { $_ -match ' FAIL ' } | ForEach-Object { $_.Substring(0, 5) }); if ($by.Count -eq 0) { $by += 'program stopped' } }
  if ($by.Count -eq 0) {
    $null = python -I -B "$Package/oracles/verify_tubulina.py" "$Work/out/tubulina_run_raw.json" "$Work/out/tubulina_snapshot.bin" "$Work/out/o.json" 2>$null
    if ($LASTEXITCODE -ne 0) { $by += 'Python check' }
  }
  if ($by.Count -eq 0) { # by far the slowest check, so it runs only when nothing else noticed the fault
    $null = & "$Work/m$number.exe" --tamper-sweep --out "$Work/out"
    if ($LASTEXITCODE -ne 0) { $by += 'tamper sweep' }
  }
  $rows += [ordered]@{ number = $number; fault = $f[3]; file = $f[0]; caught = $by.Count -gt 0; caught_by = @($by) }
  Write-Host ("{0,-9} {1}  [{2}]" -f $(if ($by.Count) { 'CAUGHT' } else { 'MISSED' }), $f[3], ($by -join ', '))
}
$caught = @($rows | Where-Object { $_.caught }).Count
[IO.File]::WriteAllText($Out, ([ordered]@{ planted = $rows.Count; caught = $caught; compiler_cpu_seconds = [math]::Round($cpu, 1); faults = $rows } | ConvertTo-Json -Depth 5) + "`n", $utf8)
