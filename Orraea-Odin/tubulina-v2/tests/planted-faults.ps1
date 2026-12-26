# Plants one fault at a time in a copy of the package and checks that the gates, the tamper sweep or the Python check
# notices it. The unchanged package has to pass first; build-tubulina-v2.ps1 makes sure of that.
# Four workers share the list, each with its own folder. Each copy gets its own program name, because Windows can keep
# the last one locked for a moment. The copies are built with -o:minimal to save time.
param([string]$Package, [string]$Work, [string]$Out, [int]$Worker = -1)
$workers = 4
$ErrorActionPreference = 'Stop'
$faults = @(
  @('src/rules.odin', '(lt & rt)) & mask', '(lt | rt)) & mask', 'another rule in the fast version'),
  @('src/rules.odin', 'RULE_A001 :: u16(0x0AC6)', 'RULE_A001 :: u16(0x0AC7)', 'wrong table for the old rule'),
  @('src/rules.odin', 'for _ in 0..<-ticks {', 'for _ in 1..<-ticks {', 'way back one tick short'),
  @('src/repair.odin', 'place ~= p << 6 & -odd', 'place ~= p << 5 & -odd', 'note mixes up protofilaments'),
  @('src/repair.odin', 'r.count == len(r.flip)', 'r.count == 8', 'only 8 flips instead of 16'),
  @('src/repair.odin', 'if tb.fingerprint(x[:]) != g.start { return r }', '', 'repair without the final word'),
  @('src/repair.odin', "`tbest_rule_run(&x, g.ticks)`n`tl^ = x", "`tl^ = x", 'repaired lattice left at the start'),
  @('src/traffic.odin', 'shift_r := tb.SEAM_SHIFT if', 'shift_r := 0 if', 'no seam shift to the right'),
  @('src/traffic.odin', 'if n > run {', 'if n >= run {', 'motors change lanes without need'),
  @('src/traffic.odin', 'return z < 0 || z >= tip_len || w >>', 'return z >= 0 && z < tip_len && w >>', 'no dimer does not count as closed'),
  @('src/traffic.odin', '| (t.tau[lane[0]] if up else 0)', '| t.tau[lane[0]]', 'Dynein stops at Tau'),
  @('src/longwalk.odin', 'tb.oct_mul_zeta(a + b, -seam_r if p == 0 else 0)', 'tb.oct_mul_zeta(a + b, 0)', 'seam phase in one direction only'),
  @('src/longwalk.odin', 'LONG_MAX_SDE :: i32(124)', 'LONG_MAX_SDE :: i32(121)', 'range shorter than stated'),
  @('src/longwalk.odin', '(mid >> 64), (mid << 64)', '0, (mid << 64)', 'carry lost in the wide product'),
  @('src/longwalk.odin', '== i128(1) << uint(r.sde) && v == 0', '== i128(1) << uint(r.sde)', 'norm check ignores the sqrt(2) part'),
  @('src/longwalk.odin', 'vh << 1 | vl >> 127, vl << 1', 'vh, vl', 'comparison forgets the factor 2'),
  @('src/readout.odin', 'case plain == EVEN && turned == {0, 4}: return .SYNAPSE_R1_Z24', 'case plain == EVEN: return .SYNAPSE_R1_Z24', 'lost phase taken for a quarter turn'),
  @('src/readout.odin', 'seam_r + turn', 'seam_r', 'second readout equals the first'),
  @('src/models.odin', "`t`tvalue |= c", "`t`tvalue = c", 'last copy instead of any'),
  @('src/models.odin', '3 * p * q * q if any', '2 * p * q * q if any', 'wrong chance for any copy'),
  @('src/models.odin', '>> (10 + FINE)', '>> (11 + FINE)', 'half the coupling'),
  @('src/models.odin', 'y := -s if m & 1 == 1 else s', 'y := s', 'odd sites without their signs'),
  @('src/models.odin', 'if k <= m else', 'if k < m else', 'odd sites use the wrong bond'),
  @('src/ops.odin', 'aux_u64 = u64(waiting)', 'aux_u64 = 0', 'waiting not reported')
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
  New-Item -ItemType Directory -Force "$dir/tubulina-v2", "$dir/tubulina" | Out-Null
  foreach ($d in 'src', 'cli') { Copy-Item -Recurse "$Package/$d" "$dir/tubulina-v2/$d" }
  foreach ($d in 'src', 'cold') { Copy-Item -Recurse "$Package/../tubulina/$d" "$dir/tubulina/$d" }
  $text = [IO.File]::ReadAllText("$dir/tubulina-v2/$($f[0])")
  if (([regex]::Matches($text, [regex]::Escape($f[1]))).Count -ne 1) { throw "not found exactly once: $($f[1])" }
  [IO.File]::WriteAllText("$dir/tubulina-v2/$($f[0])", $text.Replace($f[1], $f[2]), $utf8)
  $p = Start-Process odin -ArgumentList 'build', "`"$dir/tubulina-v2/cli`"", '-o:minimal', '-microarch:native', "-out:$Work/m$number.exe" -NoNewWindow -PassThru
  $null = $p.Handle; $p.WaitForExit(); $cpu += $p.TotalProcessorTime.TotalSeconds
  if ($p.ExitCode -ne 0) { throw "the planted fault does not compile: $($f[3])" }
  $said = & "$Work/m$number.exe" --out "$Work/out"
  $by = @()
  if ($LASTEXITCODE -ne 0) { $by += ($said | Where-Object { $_ -match ' FAIL ' } | ForEach-Object { $_.Substring(0, 5) }); if ($by.Count -eq 0) { $by += 'program stopped' } }
  if ($by.Count -eq 0) {
    $null = python -I -B "$Package/oracles/verify_tubulina_v2.py" "$Work/out/tubulina_v2_run_raw.json" "$Work/out/tubulina_v2_snapshot.bin" "$Work/out/o.json" 2>$null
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
