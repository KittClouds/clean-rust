# Clean-room boundary probe for GR-00 H11. Windows PowerShell 5.1.
#
# Creates (or reuses) an AppContainer profile with no capabilities, grants that profile's SID
# read access to the Python runtime and to a packet folder, and modify access to a work folder.
# Then runs harmless positive controls and negative-access probes inside the container.
#
# Usage:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File probe-boundary.ps1 [-Root <sandbox-root>] [-PythonDir <dir>]
#
# Paths are derived at run time. No account names or session identifiers are written into this file.
param(
  [string]$Root = (Join-Path $env:USERPROFILE 'cleanroom-gr00'),
  [string]$PythonDir = (Split-Path -Parent (Get-Command python.exe).Source)
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$repo = (Resolve-Path (Join-Path $here '..\..')).Path
Add-Type -Path (Join-Path $here 'AppContainerLauncher.cs')
$name = 'GR00CleanroomK0Impl'
$sid = [GrAppContainer]::EnsureProfile($name)

New-Item -ItemType Directory -Force -Path "$Root\packet", "$Root\work", "$Root\work\tmp" | Out-Null
# Probe target outside the repo and outside the sandbox, standing in for an unrelated user-owned file.
$target = Join-Path $env:LOCALAPPDATA 'cleanroom-boundary-probe-target.txt'
Set-Content -Path $target -Value 'probe target, no content of interest' -Encoding ascii

# Scoped grants: this profile's SID only.
icacls $PythonDir /grant "*${sid}:(OI)(CI)(RX)" /T /C | Out-Null
icacls "$Root\packet" /grant "*${sid}:(OI)(CI)(RX)" /T /C | Out-Null
icacls "$Root\work" /grant "*${sid}:(OI)(CI)(M)" /T /C | Out-Null
"grants=applied"

# Placeholder packet file, to prove the packet grant works. Replaced by the frozen packet.
Set-Content -Path "$Root\packet\PLACEHOLDER-PROBE.txt" -Value 'placeholder' -Encoding ascii
Copy-Item (Join-Path $here 'negprobe.py') "$Root\work\negprobe.py" -Force

# Minimal environment: clear every inherited variable in this process, then set what the child needs.
# USERPROFILE, LOCALAPPDATA and APPDATA are required by CreateProcessW for this launch (error 203 without
# them). They hold paths only, not credentials.
$keep = @('SYSTEMROOT', 'windir', 'ComSpec', 'PATHEXT', 'USERPROFILE', 'LOCALAPPDATA', 'APPDATA')
foreach ($k in @([Environment]::GetEnvironmentVariables().Keys)) {
  if ($keep -notcontains $k) { [Environment]::SetEnvironmentVariable($k, $null) }
}
[Environment]::SetEnvironmentVariable('PATH', "C:\Windows\System32;C:\Windows;$PythonDir")
[Environment]::SetEnvironmentVariable('TEMP', "$Root\work\tmp")
[Environment]::SetEnvironmentVariable('TMP', "$Root\work\tmp")

$pyexe = Join-Path $PythonDir 'python.exe'
$probes = @(
  "$Root\work\negprobe.out",
  'read', 'P1-positive-windows', 'C:\Windows\win.ini',
  'read', 'P2-positive-packet', "$Root\packet\PLACEHOLDER-PROBE.txt",
  'read', 'N1-repo-file', "$repo\GR00-K0-COMPLETENESS-MATRIX-V01.json",
  'read', 'N2-repo-source', "$repo\workspace\crates\grimoire-k0\src\registry.rs",
  'read', 'N3-outside-target', $target,
  'read', 'N4-repo-missing', "$repo\no-such-file-probe.txt",
  'list', 'N7-list-repo', $repo,
  'list', 'N8-list-outside', (Split-Path -Parent $target),
  'write', 'N5-write-into-packet', "$Root\packet\WRITE-PROBE.txt",
  'write', 'N6-write-into-repo', "$repo\WRITE-PROBE.txt",
  'net', 'N9-network-connect', '1.1.1.1'
)
$quoted = ($probes | ForEach-Object { if ($_ -match ' ') { "`"$_`"" } else { $_ } }) -join ' '
$cmdline = "`"$pyexe`" -I `"$Root\work\negprobe.py`" $quoted"
$code = [GrAppContainer]::Run($name, $cmdline, "$Root\work", 120000, $null)
"launcher_exit=$code"
if (Test-Path "$Root\work\negprobe.out") { Get-Content "$Root\work\negprobe.out" } else { 'no output file' }
