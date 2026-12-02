#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Locks down the live Kammi Library admin credential file under SYSTEM + Administrators
    so ordinary unelevated shuga shells and E012Stage5Worker cannot read it.
.DESCRIPTION
    Never reads, logs, or prints secret bytes. Supports locking ACLs in-place (-Mode InPlaceAcl,
    default so a running daemon path stays intact) or moving into a dedicated custody directory
    (-Mode MoveToCustody). Emits a create-only review receipt in
    C:\ProgramData\Kammi-E012-Stage5-Local-v01\review\library-credential-lockdown-v01.json.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$CredentialPath,
    [ValidateSet('InPlaceAcl', 'MoveToCustody')][string]$Mode = 'InPlaceAcl',
    [string]$CustodyRoot = 'C:\ProgramData\Kammi-Library-Custody-v01',
    [string[]]$ExtraReadSids = @(),
    [string]$ReceiptName = 'library-credential-lockdown-v01.json'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$stage5Root = 'C:\ProgramData\Kammi-E012-Stage5-Local-v01'
$reviewDir = Join-Path $stage5Root 'review'
$receiptPath = Join-Path $reviewDir $ReceiptName
if (Test-Path -LiteralPath $receiptPath) {
    throw "Refusing to overwrite existing lockdown receipt: $receiptPath"
}

$resolvedSource = (Resolve-Path -LiteralPath $CredentialPath).Path
$sourceItem = Get-Item -Force -LiteralPath $resolvedSource
if ($sourceItem.Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw "Refusing to operate on a reparse point: $resolvedSource"
}
if ($sourceItem.PSIsContainer) {
    throw "CredentialPath must be a file, not a directory: $resolvedSource"
}

$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$worker = Get-LocalUser -Name 'E012Stage5Worker'
$probe = Get-LocalUser -Name 'E012Stage5AuthProbe'

function Set-StrictCustodyFileAcl([string]$Path, [string[]]$ExtraSids) {
    $acl = [Security.AccessControl.FileSecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'None', 'None', 'Allow'))
    }
    foreach ($sidText in $ExtraSids) {
        $sid = [Security.Principal.SecurityIdentifier]::new($sidText)
        if ($sid.Value -in @($worker.SID.Value, $probe.SID.Value)) {
            throw "Refusing to grant worker or author-probe SID access to Library credential: $($sid.Value)"
        }
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid, 'Read', 'None', 'None', 'Allow'))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Ensure-StrictCustodyDirectory([string]$DirPath) {
    if (-not (Test-Path -LiteralPath $DirPath)) {
        $null = New-Item -ItemType Directory -Path $DirPath
    }
    $item = Get-Item -Force -LiteralPath $DirPath
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Custody directory is a reparse point: $DirPath"
    }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($principal in @($system, $admins)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $principal, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    Set-Acl -LiteralPath $DirPath -AclObject $acl
}

$targetPath = $resolvedSource
if ($Mode -eq 'MoveToCustody') {
    Ensure-StrictCustodyDirectory $CustodyRoot
    $dest = Join-Path $CustodyRoot $sourceItem.Name
    if (Test-Path -LiteralPath $dest) {
        throw "Custody destination already exists: $dest"
    }
    Move-Item -LiteralPath $resolvedSource -Destination $dest
    $targetPath = $dest
}

Set-StrictCustodyFileAcl -Path $targetPath -ExtraSids $ExtraReadSids

# Verify final ACL strictly (never reading file contents!)
$finalAcl = Get-Acl -LiteralPath $targetPath
$allowedSids = @($system.Value, $admins.Value) + $ExtraReadSids
$rules = @($finalAcl.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]))
$unexpected = @($rules | Where-Object {
    $_.IsInherited -or $_.IdentityReference.Value -notin $allowedSids
})
if (-not $finalAcl.AreAccessRulesProtected -or
    $finalAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $admins.Value -or
    $unexpected.Count -gt 0) {
    throw "Post-lockdown ACL verification failed on $targetPath"
}

$receipt = [ordered]@{
    schema = 'e012.pc.stage5-library-credential-lockdown.v1'
    status = 'CREDENTIAL_LOCKED_PENDING_ORDINARY_SHUGA_PROBE_AND_ROTATION'
    mode = $Mode
    source_path = $resolvedSource
    locked_path = $targetPath
    owner_sid = $finalAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value
    inheritance_disabled = $finalAcl.AreAccessRulesProtected
    sddl = $finalAcl.Sddl
    allowed_sids = $allowedSids
    worker_sid_excluded = ($worker.SID.Value -notin $allowedSids)
    probe_sid_excluded = ($probe.SID.Value -notin $allowedSids)
    secret_bytes_read = $false
    rotation_recommended = $true
    next_step = 'Rotate the Library admin credential if ordinary shuga previously had read access, then run Verify-ShugaDenial-v07.ps1 from an unelevated shuga shell.'
    utc = [datetime]::UtcNow.ToString('o')
}

$stream = [IO.File]::Open($receiptPath, 'CreateNew', 'Write', 'None')
try {
    $bytes = [Text.Encoding]::UTF8.GetBytes(($receipt | ConvertTo-Json -Depth 6) + "`n")
    $stream.Write($bytes, 0, $bytes.Length)
} finally {
    $stream.Dispose()
}

Write-Host "Locked credential ACL verified. Receipt written to: $receiptPath"
Write-Host "SDDL: $($finalAcl.Sddl)"
