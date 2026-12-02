#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Owner-authorized, hash-verified single-file export of ONLY the already closed-out
    64-history DEV panel targets (`dev-panel-targets-v01.jsonl` + `dev-targets-seal-v01.json`)
    into a dedicated DEV-only Phase D2 workspace.

    NEVER recursively modifies ACLs on `custody\panel\` and NEVER touches any of the 128
    confirmatory histories or R3 evaluation artifacts.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or -not [Environment]::Is64BitProcess) {
    throw 'Run Export-ClosedOutDevTargets-v01.ps1 from 64-bit Administrator Windows PowerShell 5.1.'
}

$ExpectedTargetSha256 = '8b39b86c8ba53206176f58b7cff225b4725865e1cc9bbe9de0151da5af0776bc'
$CloseoutAuditPath = 'D:\kammi-preservation\jev-l1-stage-b-v03\flight-v05-final-closeout-v02\phase4-final-closeout-audit-v01.json'
$ManifestPath = 'D:\kammi-stageb-flight-v05-attempt03\public\dev\dev-inference-manifest-v01.json'
$SrcTargetsPath = 'D:\kammi-stageb-flight-v05-attempt03\custody\panel\dev-panel-targets-v01.jsonl'
$SrcSealPath = 'D:\kammi-stageb-flight-v05-attempt03\custody\panel\dev-targets-seal-v01.json'
$DstDir = 'D:\kammi-preservation\jev-l1-stage-b-v03\lane-2b-1-phase-d2-v01\dev-targets'
$DstTargetsPath = Join-Path $DstDir 'dev-panel-targets-v01.jsonl'
$DstSealPath = Join-Path $DstDir 'dev-targets-seal-v01.json'
$ReceiptPath = Join-Path $DstDir 'dev-targets-export-receipt-v01.json'

function Get-FileSha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

# 1. Verify closed-out Stage B DEV audit agrees and never bound held-out
$audit = Get-Content -Raw -LiteralPath $CloseoutAuditPath | ConvertFrom-Json
if ([bool]$audit.held_out_opened_or_bound -or [bool]$audit.r3_evaluation_panel_opened) {
    throw 'Boundary violation in phase4-final-closeout-audit-v01.json!'
}
if ([string]$audit.hashes.target_join_sha256 -cne $ExpectedTargetSha256) {
    throw "Closeout audit hash mismatch: $($audit.hashes.target_join_sha256)"
}
if (Test-Path -LiteralPath $DstTargetsPath) {
    throw "Refusing to overwrite existing exported DEV targets: $DstTargetsPath"
}

# 2. Verify source DEV target file identity & content BEFORE exporting
$srcSha = Get-FileSha256 $SrcTargetsPath
if ($srcSha -cne $ExpectedTargetSha256) {
    throw "Source dev-panel-targets-v01.jsonl SHA-256 mismatch: $srcSha != $ExpectedTargetSha256"
}
$srcSeal = Get-Content -Raw -LiteralPath $SrcSealPath | ConvertFrom-Json
if ([string]$srcSeal.partition -cne 'jev_l1_dev_v01' -or [string]$srcSeal.target_join_sha256 -cne $ExpectedTargetSha256) {
    throw 'Source dev-targets-seal-v01.json mismatch!'
}

$man = Get-Content -Raw -LiteralPath $ManifestPath | ConvertFrom-Json
$lines = Get-Content -LiteralPath $SrcTargetsPath
if ($lines.Count -ne 640 -or $man.neighborhood_ids.Count -ne 640) {
    throw "Row count mismatch: targets=$($lines.Count), manifest=$($man.neighborhood_ids.Count)"
}
for ($i = 0; $i -lt 640; $i++) {
    $row = $lines[$i] | ConvertFrom-Json
    $nid = [string]$row.neighborhood_id
    if (-not $nid.StartsWith('v08n-jev_l1_dev_v01-')) {
        throw "Unexpected non-DEV neighborhood_id at line ${i}: $nid"
    }
    if ($nid -cne [string]$man.neighborhood_ids[$i]) {
        throw "Neighborhood mismatch at ${i}: $nid != $($man.neighborhood_ids[$i])"
    }
}

# 3. Export ONLY the two DEV target files into dedicated DEV workspace with ReadOnly shuga access
$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$shugaSid = ([Security.Principal.NTAccount]::new("$env:COMPUTERNAME\shuga")).Translate([Security.Principal.SecurityIdentifier])

$dacl = [Security.AccessControl.DirectorySecurity]::new()
$dacl.SetOwner($admins)
$dacl.SetAccessRuleProtection($true, $false)
$dacl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($system, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
$dacl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($admins, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
$dacl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($shugaSid, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
$null = [IO.Directory]::CreateDirectory($DstDir, $dacl)

Copy-Item -LiteralPath $SrcTargetsPath -Destination $DstTargetsPath -Force
Copy-Item -LiteralPath $SrcSealPath -Destination $DstSealPath -Force

# Lock copied files explicitly under Admins FullControl + shuga Read
$icacls = Join-Path $env:SystemRoot 'System32\icacls.exe'
& $icacls $DstTargetsPath /reset /C /Q | Out-Null
& $icacls $DstSealPath /reset /C /Q | Out-Null

$dstSha = Get-FileSha256 $DstTargetsPath
if ($dstSha -cne $ExpectedTargetSha256) {
    throw "Post-copy SHA-256 verification failed: $dstSha != $ExpectedTargetSha256"
}

$receipt = [ordered]@{
    schema = 'lane-2b-1-closed-out-dev-targets-export-v01'
    status = 'DEV_TARGETS_EXPORTED_READONLY_VERIFIED'
    observed_utc = [DateTime]::UtcNow.ToString('o')
    partition = 'jev_l1_dev_v01'
    neighborhood_count = 640
    source_path = $SrcTargetsPath
    exported_path = $DstTargetsPath
    sha256 = $dstSha
    expected_sha256 = $ExpectedTargetSha256
    custody_acl_modified = $false
    held_out_opened_or_bound = $false
    r3_evaluation_panel_opened = $false
}
[IO.File]::WriteAllText($ReceiptPath, ($receipt | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
& $icacls $ReceiptPath /reset /C /Q | Out-Null

Write-Output "DEV_TARGETS_EXPORT_OK sha256=$dstSha path=$DstTargetsPath"
