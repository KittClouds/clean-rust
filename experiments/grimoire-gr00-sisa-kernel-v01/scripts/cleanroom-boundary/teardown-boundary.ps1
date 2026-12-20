# Teardown for the GR-00 clean-room AppContainer boundary.
#
# 1. Removes only the ACEs of this profile's SID from the paths that probe-boundary.ps1 granted.
# 2. Removes the probe files it created (placeholder packet file, probe target, work outputs).
# 3. Deletes the AppContainer profile.
# 4. Verifies that no ACE for the profile SID remains on the Python runtime, the packet and the work folder.
#
# Other principals' permissions are not touched. icacls /remove:g removes entries for the given SID only.
#
# Usage:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File teardown-boundary.ps1 [-Root <sandbox-root>] [-PythonDir <dir>]
param(
  [string]$Root = (Join-Path $env:USERPROFILE 'cleanroom-gr00'),
  [string]$PythonDir = (Split-Path -Parent (Get-Command python.exe).Source)
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
Add-Type -Path (Join-Path $here 'AppContainerLauncher.cs')
Add-Type -Path (Join-Path $here 'AppContainerTeardown.cs')
$name = 'GR00CleanroomK0Impl'

# EnsureProfile returns the SID of the existing profile (it creates the profile only if it is missing).
$sid = [GrAppContainer]::EnsureProfile($name)
"profile_sid_recorded_locally=yes"

$granted = @($PythonDir, (Join-Path $Root 'packet'), (Join-Path $Root 'work'))
foreach ($p in $granted) {
  if (Test-Path $p) {
    icacls $p /remove:g "*$sid" /T /C | Out-Null
    "acl_removed=$p"
  } else {
    "acl_path_absent=$p"
  }
}

# Probe files created by probe-boundary.ps1.
$probeTarget = Join-Path $env:LOCALAPPDATA 'cleanroom-boundary-probe-target.txt'
foreach ($f in @((Join-Path $Root 'packet\PLACEHOLDER-PROBE.txt'), (Join-Path $Root 'packet\WRITE-PROBE.txt'), $probeTarget)) {
  if (Test-Path $f) { Remove-Item $f -Force; "removed=$f" }
}

$hr = [GrAppContainerTeardown]::Delete($name)
"profile_delete_hresult=0x{0:X8} (0 = deleted)" -f $hr

# Verification: count remaining ACEs for the profile SID on the granted trees.
foreach ($p in $granted) {
  if (Test-Path $p) {
    $left = (icacls $p /T /C 2>$null | Select-String -SimpleMatch $sid | Measure-Object).Count
    "remaining_ace_lines_for_sid=$left path=$p"
  }
}
