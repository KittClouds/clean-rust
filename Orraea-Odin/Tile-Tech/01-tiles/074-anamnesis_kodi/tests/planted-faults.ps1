# Plants one fault at a time in a copy of the package and checks that the gates, the tamper sweep or the Python check
# notices it. The unchanged package has to pass first; build-ak.ps1 makes sure of that.
# Three workers share the list, each with its own folder. Each copy gets its own program name, because Windows can keep
# the last one locked for a moment. The copies are built with -o:minimal to save time.
param([string]$Package, [string]$Work, [string]$Out, [int]$Worker = -1)
$workers = 3
$ErrorActionPreference = 'Stop'
$faults = @(
  @('src/octava.odin', 'return {-x[3], x[0], x[1], x[2]}', 'return {x[3], x[0], x[1], x[2]}', 'zeta^4 = +1'),
  @('src/octava.odin', ' || sum_v != 0 { return .REFUSED_NON_UNITARY', ' { return .REFUSED_NON_UNITARY', 'norm check ignores the sqrt(2) part'),
  @('src/octava.odin', 'du * du > (dv * dv) << 1', 'du * du > dv * dv', 'comparison forgets the factor 2'),
  @('src/octava.odin', "raw_H(vec, 1 << uint(q))`n`thalve(vec)", 'halve(vec)', 'refused gate leaves a damaged state'),
  @('src/octava.odin', 'for _ in 0..<ys { v = oct_mul_z(oct_mul_z(v)) }', '', 'Pauli Y without its factor i'),
  @('src/octava_ecc.odin', 'CODE5_NEG0  :: u32(0x69829048)', 'CODE5_NEG0  :: u32(0x69829049)', 'one wrong sign in the code word'),
  @('src/octava_ecc.odin', '{1, 0}, {0, 8}, {0, 2}, {2, 2}', '{1, 0}, {0, 2}, {0, 8}, {2, 2}', 'two syndromes exchanged'),
  @('src/octava_ecc.odin', '"XIXZZ", "ZXIXZ"', '"XIXZZ", "ZXIXY"', 'wrong letter in a stabilizer string'),
  @('src/octava_ecc.odin', 'if s == 0 { return 0, .REFUSED_CORRUPTED }', '', 'states outside the code accepted'),
  @('src/octava_ecc.odin', 'if !refused(rep.status) && !state_equal(got, want) { rep.status = .REFUSED_CORRUPTED }', '', 'wrong repair not reported'),
  @('src/recoherence.odin', 'st.sde + CODE5_SDE << 1 - 1', 'st.sde + CODE5_SDE << 1', 'projection not scaled back'),
  @('src/recoherence.odin', 'for q in 1..<6 {', 'for q in 1..<5 {', 'uncoupling misses one qubit'),
  @('src/recoherence.odin', 'if mode == .RAW {', 'if mode != .PROJECTED {', 'no repair at all'),
  @('src/dyn_codebook.odin', 'b1 := b ~ (c | a1)', 'b1 := b ~ (c & a1)', 'different local rule, forward only'),
  @('src/dyn_codebook.odin', 'return r << 8 | r >> 56', 'return r << 8', 'lattice not closed at the edge'),
  @('src/dyn_codebook.odin', 'c.d_min - 1) >> 1', 'c.d_min) >> 1', 'radius one too large for even distances'),
  @('src/dyn_codebook.odin', 'case r.ties > 1:           r.status = .REFUSED_AMBIGUOUS_TIE', 'case r.ties > 2:           r.status = .REFUSED_AMBIGUOUS_TIE', 'a tie of two is decided'),
  @('src/dyn_codebook.odin', 'fill = (fill - erased) & erased', 'fill = (fill - erased) & erased & (erased - 1)', 'some fillings never tried'),
  @('src/retrodict.odin', 'worse := max(exact_step(c, memo, yes), exact_step(c, memo, left &~ yes))', 'worse := min(exact_step(c, memo, yes), exact_step(c, memo, left &~ yes))', 'best case instead of worst case'),
  @('src/retrodict.odin', 'if larger < size {', 'if larger <= size {', 'greedy takes the last question on a tie'),
  @('src/retrodict.odin', 'apply_phase(&x, fragment, -2)', 'apply_phase(&x, fragment, 0)', 'Y basis is really X'),
  @('src/retrodict.odin', 'diff += t if s & 1 == 0 else -t', 'diff += t', 'joint matrices added, not compared'),
  @('src/types.odin', 'depth < 0 || depth > 0xFFFF', 'depth < 0', 'depth cut to 16 bits'),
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
  $null = & "$Work/m$number.exe" --tamper-sweep --out "$Work/out"
  if ($LASTEXITCODE -ne 0 -and $by.Count -eq 0) { $by += 'tamper sweep' }
  if ($by.Count -eq 0) { # the slowest check runs only when nothing else noticed the fault
    $null = python -I -B "$Package/oracles/verify_ak.py" "$Work/out/ak_run_raw.json" "$Work/out/ak_snapshot.bin" "$Work/out/o.json" 2>$null
    if ($LASTEXITCODE -ne 0) { $by += 'Python check' }
  }
  $rows += [ordered]@{ number = $number; fault = $f[3]; file = $f[0]; caught = $by.Count -gt 0; caught_by = @($by) }
  Write-Host ("{0,-9} {1}  [{2}]" -f $(if ($by.Count) { 'CAUGHT' } else { 'MISSED' }), $f[3], ($by -join ', '))
}
$caught = @($rows | Where-Object { $_.caught }).Count
[IO.File]::WriteAllText($Out, ([ordered]@{ planted = $rows.Count; caught = $caught; compiler_cpu_seconds = [math]::Round($cpu, 1); faults = $rows } | ConvertTo-Json -Depth 5) + "`n", $utf8)
