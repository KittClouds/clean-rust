#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$source = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger-rs-operational\store'
$credential = 'C:\code land\clean-rust\program-infrastructure\kammi-ledger\.kammi-dev\operational\admin.secret'
$destination = 'D:\Kammi-Library-Recovery-v01'
$snapshot = Join-Path $destination 'store'
$review = Join-Path $destination 'review'
$priorReceipt = Join-Path $review 'recovery-receipt-v01.json'
$verifier = 'C:\ProgramData\Kammi-Library-Custody-v03\runtime\bin\kammi-migrate.exe'
$verifierHash = 'A9FFE2DD59BC444D97BDF1DC39ED6B4B109037C7381E084AACDF834DBEB7916B'
$acceptance = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'
$parts = @('checkpoints', 'genesis', 'journal', 'objects')
$rootFile = 'STORE.json'
$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$author = [Security.Principal.WindowsIdentity]::GetCurrent().User

function Assert-PlainPath([string]$Path) {
    $cursor = [IO.Path]::GetFullPath($Path)
    while ($cursor) {
        if ([IO.File]::GetAttributes($cursor) -band [IO.FileAttributes]::ReparsePoint) { throw 'REPARSE_POINT_REFUSED' }
        $cursor = [IO.Path]::GetDirectoryName($cursor)
    }
}

function New-RecoveryDirectory([string]$Path, [bool]$ReadableReceipt = $false) {
    if (Test-Path -LiteralPath $Path) { throw 'RECOVERY_DESTINATION_EXISTS' }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in $admins, $system) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    if ($ReadableReceipt) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $author, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    $null = [IO.Directory]::CreateDirectory($Path, $acl)
}

function Read-WriterFingerprint($Headers) {
    $s = Invoke-RestMethod -Uri 'http://127.0.0.1:8765/v1/status' -Headers $Headers -TimeoutSec 8
    if ($s.flight_gate -ne 'OPEN' -or $s.acceptance_identity -ne $acceptance -or
        @($s.active_lease_resources).Count -ne 0 -or $s.projection_lag -ne 0) {
        throw 'LIVE_WRITER_NOT_QUIESCENT'
    }
    $listener = @(Get-NetTCPConnection -LocalPort 8765 -State Listen)
    if ($listener.Count -ne 1 -or $listener[0].LocalAddress -ne '127.0.0.1' -or
        $listener[0].OwningProcess -ne $s.writer.pid) { throw 'LIVE_LISTENER_MISMATCH' }
    [ordered]@{
        writer_pid = $s.writer.pid
        journal_head = $s.journal_head
        events = $s.journal_events
        memory_head = $s.memory.journal_head
        acceptance = $s.acceptance_identity
    }
}

function Get-RecoveryInventory([string]$Root) {
    $files = [Collections.Generic.Dictionary[string, IO.FileInfo]]::new([StringComparer]::OrdinalIgnoreCase)
    $files.Add($rootFile, [IO.FileInfo]::new((Join-Path $Root $rootFile)))
    $pending = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    foreach ($part in $parts) { $pending.Push([IO.DirectoryInfo]::new((Join-Path $Root $part))) }
    while ($pending.Count -ne 0) {
        $dir = $pending.Pop()
        if ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'RECOVERY_DIRECTORY_REPARSE_POINT' }
        foreach ($item in $dir.EnumerateFileSystemInfos()) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'RECOVERY_ENTRY_REPARSE_POINT' }
            if ($item -is [IO.DirectoryInfo]) {
                if ($item.Name -ne 'staging') { $pending.Push($item) }
            } else {
                $files.Add($item.FullName.Substring($Root.Length + 1), $item)
            }
        }
    }
    return ,$files
}

function Compare-RecoveryInventories($Expected, $Observed, [bool]$CompareWriteTime) {
    if ($Expected.Count -ne $Observed.Count) { throw 'RECOVERY_INVENTORY_COUNT_MISMATCH' }
    foreach ($name in $Expected.Keys) {
        if (!$Observed.ContainsKey($name) -or $Expected[$name].Length -ne $Observed[$name].Length) {
            throw 'RECOVERY_INVENTORY_SIZE_MISMATCH'
        }
        if ($CompareWriteTime -and $Expected[$name].LastWriteTimeUtc -ne $Observed[$name].LastWriteTimeUtc) {
            throw 'LIVE_INVENTORY_CHANGED_DURING_COPY'
        }
    }
}

Assert-PlainPath $source
Assert-PlainPath $credential
Assert-PlainPath $verifier
Assert-PlainPath 'D:\'
if ((Get-FileHash -LiteralPath $verifier).Hash -ne $verifierHash) { throw 'RECOVERY_VERIFIER_HASH_MISMATCH' }
$volume = Get-Volume -DriveLetter D
if ($volume.FileSystemType -ne 'NTFS') { throw 'RECOVERY_VOLUME_NOT_NTFS' }
$headers = @{ Authorization = 'Bearer ' + [IO.File]::ReadAllText($credential).Trim() }
$before = Read-WriterFingerprint $headers
$inventoryBefore = Get-RecoveryInventory $source
$sourceBytes = ($inventoryBefore.Values | Measure-Object -Property Length -Sum).Sum
if ($sourceBytes -lt 1 -or $volume.SizeRemaining -lt 5GB) { throw 'RECOVERY_DISK_SPACE_UNAVAILABLE' }

Assert-PlainPath $snapshot
Assert-PlainPath $priorReceipt
$acl = Get-Acl -LiteralPath $destination
if (!$acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $admins.Value) {
    throw 'RECOVERY_DESTINATION_ACL_MISMATCH'
}
foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
    if ($rule.IdentityReference.Value -notin $admins.Value,$system.Value) { throw 'RECOVERY_DESTINATION_ACL_MISMATCH' }
}
$prior = Get-Content -LiteralPath $priorReceipt -Raw | ConvertFrom-Json
if ($prior.status -ne 'RECOVERY_COPY_INCOMPLETE' -or $prior.failure_code -ne 'RECOVERY_INVENTORY_SIZE_MISMATCH' -or
    $before.journal_head -ne $prior.writer_before.journal_head -or $before.memory_head -ne $prior.writer_before.memory_head) {
    throw 'RECOVERY_RECONCILIATION_PREDECESSOR_MISMATCH'
}
$history = Join-Path $destination 'reconciliation-v02-superseded'
New-RecoveryDirectory $history
$report = [ordered]@{
    schema = 'kammi.live-protected-recovery.v1'
    status = 'RECOVERY_COPY_INCOMPLETE'
    stage = 'RECONCILE_RETAINED_COPY'
    writer_before = $before
    source_files = $inventoryBefore.Count
    source_bytes = [long]$sourceBytes
    copied_production_credentials = $false
    live_writer_stopped = $false
    excluded_derived_paths = @('locks','projection','staging')
    verifier_sha256 = $verifierHash.ToLowerInvariant()
    prior_receipt_sha256 = (Get-FileHash -LiteralPath $priorReceipt).Hash.ToLowerInvariant()
    reconciled_files = 0
    reconciled_bytes = [long]0
    mismatch_groups = [ordered]@{}
}
try {
    $retained = Get-RecoveryInventory $snapshot
    foreach ($name in $retained.Keys) {
        if (!$inventoryBefore.ContainsKey($name)) { throw 'RECOVERY_UNRECOGNIZED_RETAINED_FILE' }
    }
    foreach ($name in $inventoryBefore.Keys) {
        $expected = $inventoryBefore[$name]
        $existed = $retained.ContainsKey($name)
        if ($existed -and $expected.Length -eq $retained[$name].Length) { continue }
        $target = Join-Path $snapshot $name
        $targetParent = [IO.Path]::GetDirectoryName($target)
        Assert-PlainPath $expected.FullName
        Assert-PlainPath $targetParent
        $group = $name.Split([IO.Path]::DirectorySeparatorChar)[0]
        if (!$report.mismatch_groups.Contains($group)) { $report.mismatch_groups[$group] = 0 }
        $report.mismatch_groups[$group]++
        $entryId = $report.reconciled_files + 1
        $incoming = Join-Path $history ("incoming-{0}" -f $entryId)
        $superseded = Join-Path $history ("superseded-{0}" -f $entryId)
        [IO.File]::Copy($expected.FullName, $incoming, $false)
        if ([IO.FileInfo]::new($incoming).Length -ne $expected.Length) { throw 'RECOVERY_RECONCILED_FILE_SIZE_MISMATCH' }
        if ($existed) { Assert-PlainPath $target; [IO.File]::Move($target, $superseded) }
        [IO.File]::Move($incoming, $target)
        $report.reconciled_files++
        $report.reconciled_bytes += $expected.Length
    }
    $report.stage = 'CHECK_COPY_BOUNDARY'
    $observed = Get-RecoveryInventory $snapshot
    Compare-RecoveryInventories $inventoryBefore $observed $false
    Compare-RecoveryInventories $inventoryBefore (Get-RecoveryInventory $source) $true
    $after = Read-WriterFingerprint $headers
    $report.writer_after_copy = $after
    if (($before | ConvertTo-Json -Compress) -ne ($after | ConvertTo-Json -Compress)) {
        throw 'LIVE_HEAD_CHANGED_DURING_COPY'
    }
    $report.stage = 'VERIFY_RECOVERY_COPY'
    $journalBefore = @{}
    foreach ($name in $observed.Keys) {
        if ($name.StartsWith('journal\', [StringComparison]::OrdinalIgnoreCase)) {
            $file = $observed[$name].FullName
            $journalBefore[$file] = (Get-FileHash -LiteralPath $file).Hash
        }
    }
    if ($journalBefore.Count -eq 0) { throw 'RECOVERY_JOURNAL_ABSENT' }
    $verifyOut = Join-Path $destination 'verify-v02.stdout.log'
    $verifyErr = Join-Path $destination 'verify-v02.stderr.log'
    $start = @{
        FilePath = $verifier
        ArgumentList = @('verify', '--v2', $snapshot)
        WorkingDirectory = $destination
        RedirectStandardOutput = $verifyOut
        RedirectStandardError = $verifyErr
        WindowStyle = 'Hidden'
        PassThru = $true
        Wait = $true
    }
    $process = Start-Process @start
    $report.verify_exit = $process.ExitCode
    if ($process.ExitCode -ne 0) { throw 'RECOVERY_DEEP_VERIFY_FAILED' }
    foreach ($relative in 'recovery','objects\recovery','journal\main\recovery','journal\memory\recovery','journal\receipts\recovery') {
        if (Test-Path -LiteralPath (Join-Path $snapshot $relative)) { throw 'RECOVERY_OPEN_REPAIRED_STORE' }
    }
    foreach ($file in $journalBefore.Keys) {
        if ((Get-FileHash -LiteralPath $file).Hash -ne $journalBefore[$file]) { throw 'RECOVERY_VERIFY_CHANGED_JOURNAL' }
    }
    $verified = [IO.File]::ReadAllText($verifyOut)
    $main = [regex]::Match($verified, '(?s)main:\s+JournalReport\s*\{(.*?)\},\s+memory:')
    $memory = [regex]::Match($verified, '(?s)memory:\s+JournalReport\s*\{(.*?)\},\s+objects:')
    if (!$main.Success -or !$memory.Success -or
        !$main.Groups[1].Value.Contains($before.journal_head.Substring(7)) -or
        !$memory.Groups[1].Value.Contains($before.memory_head.Substring(7))) {
        throw 'RECOVERY_DEEP_VERIFY_HEAD_MISMATCH'
    }
    $report.deep_verified_journal_files = $journalBefore.Count
    $report.verifier_report_sha256 = (Get-FileHash -LiteralPath $verifyOut).Hash.ToLowerInvariant()
    $report.status = 'PROTECTED_RECOVERY_COPY_VERIFIED'
    $report.stage = 'COMPLETE'
} catch {
    $code = $_.Exception.GetBaseException().Message
    $report.failure_code = if ($code -cmatch '^[A-Z][A-Z_]{3,89}$') { $code } else { 'RECOVERY_OPERATION_FAILED' }
} finally {
    $report.utc = [DateTime]::UtcNow.ToString('o')
    $headers.Clear()
    $stream = [IO.File]::Open((Join-Path $review 'recovery-receipt-v02.json'), 'CreateNew', 'Write', 'None')
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 6) + [Environment]::NewLine)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
}
if ($report.status -ne 'PROTECTED_RECOVERY_COPY_VERIFIED') { exit 1 }
