#Requires -Version 5.1
#Requires -RunAsAdministrator
param([Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$RetryAdmissionSha256)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = 'C:\ProgramData\Kammi-E012-Stage5-Relay-Production-v01'
$custody = Join-Path $root 'custody'
$inputRoot = Join-Path $root 'input'
$result = Join-Path $root 'worker-result'
$workBoundary = 'D:\Kammi-E012-Stage5-Relay-Production-Work-v02'
$work = Join-Path $workBoundary 'worker'
$archive = Join-Path $custody 'retained-attempt-01'
$workerSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-21-1437352242-3184704396-2143392977-1011')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')

function Hash([string]$Path) { (Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant() }

function Assert-BoundDirectory([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.FullName -cne $Path) { throw 'RETRY_DIRECTORY_IDENTITY_MISMATCH' }
    for ($current=$item; $null -ne $current; $current=$current.Parent) {
        if ($current -isnot [IO.DirectoryInfo] -or ($current.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'RETRY_DIRECTORY_NOT_PLAIN'
        }
    }
}

function Private-Directory([string]$Path) {
    if (Test-Path -LiteralPath $Path) { throw 'RETRY_ARCHIVE_ALREADY_EXISTS' }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in @($admins,$system)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    $null = [IO.Directory]::CreateDirectory($Path,$acl)
}

function Write-NewJson([string]$Path,$Object) {
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes(($Object|ConvertTo-Json -Depth 20 -Compress)+"`n")
    $stream=[IO.File]::Open($Path,'CreateNew','Write','None')
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}

$retryPath = Join-Path $custody 'retry-admission-v01.json'
if ((Hash $retryPath) -cne $RetryAdmissionSha256.ToLowerInvariant()) {throw 'RETRY_ADMISSION_DIGEST_MISMATCH'}
$retry = Get-Content -LiteralPath $retryPath -Raw | ConvertFrom-Json
if ($retry.schema -cne 'kammi.e012.family0.retained-bundle-retry-admission.v1' -or
    $retry.run_id -cne 'rdc.e012.pc.family0.stage5.v1' -or $retry.command_timeout_seconds -ne 240 -or
    $retry.overall_timeout_seconds -ne 1200 -or !$retry.reuse_existing_panels -or
    ([DateTime]::Parse($retry.expires_utc).ToUniversalTime() -le [DateTime]::UtcNow.AddSeconds(1200))) {
    throw 'RETRY_ADMISSION_SCOPE_INVALID'
}
foreach ($path in $root,$custody,$inputRoot,$result,$workBoundary,$work) { Assert-BoundDirectory $path }
$prior = Join-Path $root 'review\host-receipt.json'
if ((Hash $prior) -cne '35970ae37a28321346a6e6a808ad4a2373c4e2e17e9d206460af89765a721a12') {
    throw 'RETRY_PREVIOUS_HOST_RECEIPT_DRIFT'
}
$scheduler = New-Object -ComObject 'Schedule.Service'
$scheduler.Connect()
$task = $scheduler.GetFolder('\').GetTask('E012-Stage5-Relay-Production-Worker-v01')
if ($task.State -in @(2,4) -or $task.LastTaskResult -ne 2) { throw 'RETRY_PREVIOUS_TASK_STATE_MISMATCH' }
$binding = Join-Path $inputRoot 'relay-binding.json'
$proof = Join-Path $custody 'bundle-proof.json'
$old = Get-Content -LiteralPath $binding -Raw | ConvertFrom-Json
$oldProof = Get-Content -LiteralPath $proof -Raw | ConvertFrom-Json
$originalBindingSha = Hash $binding
$originalNormalized = $old | ConvertTo-Json -Depth 20 -Compress
if ($oldProof.synthetic -ne $false -or $oldProof.run_id -cne $retry.run_id -or
    $oldProof.binding_sha256 -cne $originalBindingSha -or @($oldProof.exposures).Count -ne 4 -or
    $old.command_timeout_seconds -ne 120 -or @($old.tasks).Count -ne 4) {throw 'RETRY_PREVIOUS_FROZEN_BINDINGS_DRIFT'}
foreach ($taskBinding in $old.tasks) {
    $hidden = Get-Item -LiteralPath $taskBinding.hidden.path -Force
    if (!$hidden.FullName.StartsWith($inputRoot+'\',[StringComparison]::OrdinalIgnoreCase) -or
        ($hidden.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Hash $hidden.FullName) -cne $taskBinding.hidden.sha256) {throw 'RETRY_RETAINED_PANEL_MISMATCH'}
}
if (Test-Path -LiteralPath (Join-Path $result 'matrix-output\label-matrix.json')) {throw 'RETRY_UNEXPECTED_COMPLETE_MATRIX'}
$sealed = Join-Path $root 'sealed'
Assert-BoundDirectory $sealed
if (@(Get-ChildItem -LiteralPath $sealed -Force).Count) {throw 'RETRY_SEALED_OUTPUT_NOT_EMPTY'}

$resultAcl = Get-Acl -LiteralPath $result
$workAcl = Get-Acl -LiteralPath $work
$oldCanary = Join-Path $result 'preexisting-canary.txt'
$canaryAcl = Get-Acl -LiteralPath $oldCanary
$canaryBytes = [IO.File]::ReadAllBytes($oldCanary)
$oldBindingAcl = Get-Acl -LiteralPath $binding
$oldProofAcl = Get-Acl -LiteralPath $proof
$archivedWork = Join-Path $workBoundary 'retained-worker-attempt-01'
$preservedResult = Join-Path $archive 'worker-result'
if ((Test-Path -LiteralPath $archivedWork) -or (Test-Path -LiteralPath $archive)) {throw 'RETRY_ARCHIVE_ALREADY_PRESENT'}
Private-Directory $archive
# Both directory moves are within their verified fixed volume roots. The caller holds the D: root handle.
[IO.Directory]::Move($work,$archivedWork)
[IO.Directory]::Move($result,$preservedResult)
[IO.File]::Move($binding,(Join-Path $archive 'relay-binding.json'))
[IO.File]::Move($proof,(Join-Path $archive 'bundle-proof.json'))
$null = [IO.Directory]::CreateDirectory($work,$workAcl)
$null = [IO.Directory]::CreateDirectory($result,$resultAcl)
$canary = Join-Path $result 'preexisting-canary.txt'
$file=[IO.File]::Open($canary,'CreateNew','Write','None')
try{$file.Write($canaryBytes,0,$canaryBytes.Length);$file.Flush($true)}finally{$file.Dispose()}
Set-Acl -LiteralPath $canary -AclObject $canaryAcl
$old.command_timeout_seconds = 240
Write-NewJson $binding $old
Set-Acl -LiteralPath $binding -AclObject $oldBindingAcl
$roundtrip = Get-Content -LiteralPath $binding -Raw | ConvertFrom-Json
if ($roundtrip.command_timeout_seconds -ne 240) {throw 'RETRY_WATCHDOG_REBIND_MISMATCH'}
$roundtrip.command_timeout_seconds = 120
if (($roundtrip | ConvertTo-Json -Depth 20 -Compress) -cne $originalNormalized) {throw 'RETRY_UNDECLARED_BINDING_CHANGE'}
$oldProof.binding_sha256 = Hash $binding
Write-NewJson $proof $oldProof
Set-Acl -LiteralPath $proof -AclObject $oldProofAcl
Write-NewJson (Join-Path $custody 'retry-binding-receipt-v01.json') ([ordered]@{
    schema='kammi.e012.family0.retained-bundle-rebind.v1';original_binding_sha256=$originalBindingSha;
    retry_binding_sha256=$oldProof.binding_sha256;changed_field='command_timeout_seconds';old_seconds=120;new_seconds=240;
    other_binding_fields_identical=$true;frozen_panel_files_verified=4;panel_open_requests=0;
    first_attempt_preserved=$true;overall_timeout_seconds=1200})
