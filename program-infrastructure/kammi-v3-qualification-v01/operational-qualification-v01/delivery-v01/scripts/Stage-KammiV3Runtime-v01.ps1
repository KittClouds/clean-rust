#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$sourceRoot = 'C:\code land\clean-rust\program-infrastructure\kammi-v3\target\release'
$installRoot = 'C:\Program Files\KammiV3'
$binRoot = Join-Path $installRoot 'bin'
$receiptPath = Join-Path $PSScriptRoot 'runtime-stage-receipt-v01.json'
$expected = [ordered]@{
    'kammid.exe' = '15cd08a20761ab1de9e365103c23a964ef4a1e416de5e9d19d7f09b652f90554'
    'kammi-mcp.exe' = '1419d445f1d79e60235bebc02e2557853dccf01c9b9a47a6e155e7dddfd721dd'
}
if (Test-Path -LiteralPath $receiptPath) { throw 'RECEIPT_EXISTS' }
if (Test-Path -LiteralPath $installRoot) { throw 'INSTALL_ROOT_ALREADY_EXISTS' }
$currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User
$systemSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$adminsSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$inherit = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
$propNone = [Security.AccessControl.PropagationFlags]::None
$allow = [Security.AccessControl.AccessControlType]::Allow
$full = [Security.AccessControl.FileSystemRights]::FullControl
$rx = [Security.AccessControl.FileSystemRights]::ReadAndExecute
function Set-DirectoryBoundary([string]$Path) {
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRuleSpecific($rule) }
    $acl.SetOwner($adminsSid)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($systemSid,$full,$inherit,$propNone,$allow))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($adminsSid,$full,$inherit,$propNone,$allow))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($currentSid,$rx,$inherit,$propNone,$allow))
    Set-Acl -LiteralPath $Path -AclObject $acl
}
function Set-FileBoundary([string]$Path) {
    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRuleSpecific($rule) }
    $acl.SetOwner($adminsSid)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($systemSid,$full,$allow))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($adminsSid,$full,$allow))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($currentSid,$rx,$allow))
    Set-Acl -LiteralPath $Path -AclObject $acl
}
[void](New-Item -ItemType Directory -Path $installRoot)
[void](New-Item -ItemType Directory -Path $binRoot)
Set-DirectoryBoundary $installRoot
Set-DirectoryBoundary $binRoot
$records = @()
foreach ($name in $expected.Keys) {
    $src = Join-Path $sourceRoot $name
    $dst = Join-Path $binRoot $name
    $actual = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -cne $expected[$name]) { throw "SOURCE_HASH_MISMATCH:$name" }
    [IO.File]::Copy($src,$dst,$false)
    Set-FileBoundary $dst
    $installedHash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($installedHash -cne $expected[$name]) { throw "INSTALLED_HASH_MISMATCH:$name" }
    $records += [ordered]@{file=$name;sha256=$installedHash;bytes=(Get-Item -LiteralPath $dst).Length;acl_sddl=(Get-Acl -LiteralPath $dst).Sddl}
}
$report = [ordered]@{
    schema='kammi.v3.runtime-stage-receipt/v01'
    status='FROZEN_BINARIES_STAGED_AND_HASH_VERIFIED'
    install_root=$installRoot
    actor_sid=$currentSid.Value
    root_acl_sddl=(Get-Acl -LiteralPath $installRoot).Sddl
    bin_acl_sddl=(Get-Acl -LiteralPath $binRoot).Sddl
    binaries=$records
    source_modified=$false
    qualification_receipts_modified=$false
    finished_utc=[DateTime]::UtcNow.ToString('o')
}
$json=($report|ConvertTo-Json -Depth 8)+[Environment]::NewLine
[IO.File]::WriteAllText($receiptPath,$json,[Text.UTF8Encoding]::new($false))
Write-Output "STAGE_STATUS=$($report.status)"
Write-Output "RECEIPT_PATH=$receiptPath"