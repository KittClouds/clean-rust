#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [string]$PreflightPath = (Join-Path $env:TEMP 'kammi-v3-live-cutover-preflight-v01.json'),
    [string]$CandidateDir = 'D:\phoenix-target-overgraph\kammi-v3-custody-v03\release',
    [string]$InstallDir = 'C:\Program Files\KammiV3\local-agent-v03',
    [string]$DataDir = 'D:\kammi-v3-data',
    [string]$BackupBase = 'D:\kammi-v3-local-agent-v04-cutovers'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$taskName = 'KammiV3LocalGraphDaemon'
$oldExe = 'C:\Program Files\KammiV3\bin\kammid.exe'
$oldRunner = 'C:\ProgramData\KammiV3\Run-KammiV3.ps1'
$mcpShim = 'C:\Program Files\KammiV3\bin\kammi-mcp.exe'
$workerToken = Join-Path $env:LOCALAPPDATA 'KammiV3\worker.token'
$ownerPubkey = 'C:\ProgramData\KammiV3\server\owner-pubkey.txt'
$readerToken = 'C:\ProgramData\KammiV3\server\reader.token'
$workerTokenServer = 'C:\ProgramData\KammiV3\server\worker.token'
$scorerToken = 'C:\ProgramData\KammiV3\scorer\scorer.token'
$custodyToken = 'C:\ProgramData\KammiV3\server\custody.token'
$allowlist = 'D:\kammi-v3-evidence-allowlist'
$gatewayHealthUrl = 'http://127.0.0.1:4196/health'
$publicHealthUrl = 'https://kammi-link.kittcloudworx.dpdns.org/health'
$expected = @{
    'kammid.exe' = '3b75045f059513a8ffedc2caeff55e42c58fd9b35aa481bfabf5c85ed57d8e41'
    'kammi-local-mcp.exe' = 'b524aab2288d82d2dcfb9075a9d01a13ec5704d1332aacb0779e33b0f7b0b1b8'
    'kammi.exe' = '3ad623f7820c76372213efbe5d384a64bd2b259ac08f1b8a7ebe535f1a149632'
}
$backupRoot = $null
$cloneRoot = $null
$oldActions = $null
$oldTaskXml = $null
$oldRunnerAcl = $null
$runnerCandidate = $null
$runnerBackupPath = $null
$ownerSid = $null
$serviceSid = $null
$runnerChanged = $false
$v02Stopped = $false
$candidateStartAttempted = $false
$candidateStarted = $false
$candidatePid = 0
$cutoverState = 'preparing'

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-Hash([string]$Path, [string]$Hash, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "$Label is missing." }
    $actual = Get-Sha256 $Path
    if ($actual -ne $Hash) { throw "$Label hash mismatch: $actual" }
}

function Quote-Arg([string]$Value) {
    '"' + $Value.Replace('"', '\"') + '"'
}

function Get-FileInventory([string]$Root) {
    $base = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $files = @(Get-ChildItem -LiteralPath $Root -File -Recurse -Force -ErrorAction Stop)
    $out = foreach ($file in $files) {
        [ordered]@{
            path = $file.FullName.Substring($base.Length)
            bytes = [long]$file.Length
            sha256 = Get-Sha256 $file.FullName
        }
    }
    @($out | Sort-Object path)
}

function Compare-FileInventories([object[]]$Expected, [object[]]$Actual) {
    $expectedByPath = @{}
    $actualByPath = @{}
    foreach ($entry in $Expected) { $expectedByPath[[string]$entry.path] = $entry }
    foreach ($entry in $Actual) { $actualByPath[[string]$entry.path] = $entry }
    $differences = [Collections.Generic.List[string]]::new()
    foreach ($path in @($expectedByPath.Keys + $actualByPath.Keys | Sort-Object -Unique)) {
        if (-not $expectedByPath.ContainsKey($path)) { $differences.Add("extra:$path"); continue }
        if (-not $actualByPath.ContainsKey($path)) { $differences.Add("missing:$path"); continue }
        $left = $expectedByPath[$path]
        $right = $actualByPath[$path]
        if ([long]$left.bytes -ne [long]$right.bytes -or [string]$left.sha256 -ne [string]$right.sha256) {
            $differences.Add("content:$path")
        }
    }
    [pscustomobject]@{ matches=($differences.Count -eq 0); expected_count=$expectedByPath.Count; actual_count=$actualByPath.Count; differences=@($differences | Select-Object -First 8) }
}

function Assert-SameGraph([object]$ExpectedGraph, [object]$ActualGraph, [string]$Label) {
    if ([string]$ExpectedGraph.identity_sha256 -ne [string]$ActualGraph.identity_sha256) { throw "$Label graph identity changed." }
    foreach ($field in @('node_count','active_node_count','edge_count','pain_signal_count','contradiction_edge_count','supersedes_edge_count')) {
        if ($null -eq $ExpectedGraph.$field -or $null -eq $ActualGraph.$field) { throw "$Label graph is missing required comparison field '$field'." }
        if ([long]$ExpectedGraph.$field -ne [long]$ActualGraph.$field) {
            throw "$Label graph $field changed."
        }
    }
}

function Copy-Tree([string]$Source, [string]$Destination, [switch]$PreserveAcl) {
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { throw "Data directory missing: $Source" }
    if (Test-Path -LiteralPath $Destination) { throw "Refusing to reuse a non-empty destination: $Destination" }
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $copyMode = if ($PreserveAcl) { '/COPYALL' } else { '/COPY:DAT' }
    $logPath = Join-Path $backupRoot 'robocopy.log'
    & robocopy.exe $Source $Destination /E $copyMode /DCOPY:DAT /R:1 /W:1 /XJ /NFL /NDL /NP /NJH /NJS /LOG:$logPath | Out-Null
    $code = $LASTEXITCODE
    if ($code -ge 8) { throw "Data copy failed with Robocopy exit code $code." }
}

function Invoke-WorkerCheckpoint {
    if (-not (Test-Path -LiteralPath $mcpShim -PathType Leaf)) { throw 'Installed V02 MCP shim is missing.' }
    if (-not (Test-Path -LiteralPath $workerToken -PathType Leaf)) { throw 'The existing user-scoped Worker token file is unavailable.' }
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $mcpShim
    $psi.Arguments = '--addr 127.0.0.1:4193 --token-file ' + (Quote-Arg $workerToken)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $proc = [Diagnostics.Process]::new()
    $proc.StartInfo = $psi
    if (-not $proc.Start()) { throw 'Could not start the existing MCP shim for checkpoint.' }
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()
    $proc.StandardInput.WriteLine('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"local-permissions-cutover","version":"1"}}}')
    $proc.StandardInput.WriteLine('{"jsonrpc":"2.0","method":"notifications/initialized"}')
    $proc.StandardInput.WriteLine('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"graph_checkpoint","arguments":{}}}')
    $proc.StandardInput.Flush()
    Start-Sleep -Milliseconds 1200
    $proc.StandardInput.Close()
    if (-not $proc.WaitForExit(10000)) { $proc.Kill(); throw 'Checkpoint MCP call timed out.' }
    if (-not $stdoutTask.Wait(2000) -or -not $stderrTask.Wait(2000)) { throw 'Checkpoint MCP output did not close.' }
    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result
    if ($proc.ExitCode -ne 0 -or $stderr.Length -gt 0) { throw 'Checkpoint MCP call failed; details were kept out of output.' }
    $responses = @()
    foreach ($line in ($stdout -split '\r?\n' | Where-Object { $_.Trim() })) {
        try { $responses += ,(ConvertFrom-Json -InputObject $line) } catch { }
    }
    $response = $responses | Where-Object { $_.id -eq 2 } | Select-Object -First 1
    if (-not $response -or $response.error) { throw 'The live graph did not confirm a checkpoint.' }
    $text = [string]$response.result.content[0].text
    $payload = ConvertFrom-Json -InputObject $text
    if (-not $payload.checkpointed) { throw 'The live graph checkpoint was not confirmed.' }
    $payload.stats
}

function Wait-ForListener([int]$Port, [bool]$ShouldExist, [int]$Seconds = 45) {
    $deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
    do {
        $exists = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $Port -State Listen -ErrorAction SilentlyContinue).Count -gt 0
        if ($exists -eq $ShouldExist) { return }
        Start-Sleep -Milliseconds 500
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Listener 127.0.0.1:$Port did not reach the expected state."
}

function Wait-Health([string]$Url, [int]$Seconds = 60) {
    $deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
    do {
        try {
            $health = Invoke-RestMethod -Uri $Url -TimeoutSec 3
            if ($health.status -eq 'ok') { return $health }
        } catch { }
        Start-Sleep -Milliseconds 700
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "Health check failed for $Url."
}

function Wait-LocalCliProcess([Diagnostics.Process]$Process, [int]$Seconds, [string]$Label) {
    if ($Process.WaitForExit($Seconds * 1000)) { return }
    $children = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.ParentProcessId -eq $Process.Id -and $_.Name -eq 'kammi-local-mcp.exe'
    })
    foreach ($child in $children) {
        try { Stop-Process -Id $child.ProcessId -Force -ErrorAction Stop } catch { }
    }
    try { Stop-Process -Id $Process.Id -Force -ErrorAction Stop } catch { }
    $null = $Process.WaitForExit(5000)
    throw "$Label timed out after $Seconds seconds; its probe processes were stopped before rollback."
}

function Invoke-LocalCliProbe(
    [string]$BinDir,
    [string]$PipeName,
    [string]$LogPrefix,
    [string]$Label,
    [string]$DaemonLog
) {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = Join-Path $BinDir 'kammi.exe'
    $start.WorkingDirectory = $BinDir
    $start.Arguments = 'library whoami --pipe ' + (Quote-Arg $PipeName)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $start
    try {
        if (-not $process.Start()) { throw "Could not start $Label." }
        # Keep the direct process handle. PowerShell 5.1 Start-Process -PassThru
        # can return a null ExitCode for a short-lived redirected child.
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $waitFailure = $null
        try { Wait-LocalCliProcess $process 20 $Label } catch { $waitFailure = $_ }
        if (-not $stdout.Wait(2000) -or -not $stderr.Wait(2000)) {
            throw "$Label output did not close. Logs: $LogPrefix.*"
        }
        [IO.File]::WriteAllText("$LogPrefix.stdout.json", $stdout.Result)
        [IO.File]::WriteAllText("$LogPrefix.stderr.log", $stderr.Result)
        if ($waitFailure) { throw $waitFailure }
        $exitCode = $process.ExitCode
        if ($exitCode -ne 0) {
            $details = @(Get-Content -LiteralPath "$LogPrefix.stderr.log" -Tail 3)
            if ($DaemonLog -and (Test-Path -LiteralPath $DaemonLog -PathType Leaf)) {
                $details += @(Get-Content -LiteralPath $DaemonLog -Tail 5 | Where-Object { $_ -match '^local Library' })
            }
            throw "$Label failed with exit code $exitCode. $($details -join ' ') Logs: $LogPrefix.*"
        }
        try { return (ConvertFrom-Json -InputObject $stdout.Result) }
        catch { throw "$Label returned invalid identity JSON. Logs: $LogPrefix.*" }
    }
    finally { $process.Dispose() }
}

function Set-ProtectedInstallAcl([string]$Path) {
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
    $inherit = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $prop = [Security.AccessControl.PropagationFlags]::None
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new('S-1-5-18'),'FullControl',$inherit,$prop,'Allow'))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'),'FullControl',$inherit,$prop,'Allow'))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($serviceSid),'ReadAndExecute',$inherit,$prop,'Allow'))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new($ownerSid),'ReadAndExecute',$inherit,$prop,'Allow'))
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Set-RestrictedBackupAcl([string]$Path) {
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
    $inherit = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $prop = [Security.AccessControl.PropagationFlags]::None
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new('S-1-5-18'),'FullControl',$inherit,$prop,'Allow'))
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'),'FullControl',$inherit,$prop,'Allow'))
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function Stop-ProcessForPort([int]$Port, [int]$ExpectedPid) {
    $listeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort $Port -State Listen -ErrorAction SilentlyContinue)
    foreach ($listener in $listeners) {
        if ($ExpectedPid -gt 0 -and $listener.OwningProcess -ne $ExpectedPid) { throw "Unexpected process owns port $Port." }
        Stop-Process -Id $listener.OwningProcess -Force -ErrorAction Stop
    }
    Wait-ForListener $Port $false 30
}

function Restore-PreviousRunner([string]$Reason) {
    if ($candidateStartAttempted -or $runnerChanged) {
        try { Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue } catch { }
        $stopDeadline = [DateTime]::UtcNow.AddSeconds(30)
        do {
            $candidateListeners = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue)
            if ($candidateListeners.Count -eq 0) { break }
            foreach ($listener in $candidateListeners) {
                $candidatePath = [IO.Path]::GetFullPath((Join-Path $InstallDir 'kammid.exe'))
                $v02Path = [IO.Path]::GetFullPath($oldExe)
                if ($candidatePid -gt 0 -and [int]$listener.OwningProcess -eq $candidatePid) {
                    Stop-Process -Id $listener.OwningProcess -Force -ErrorAction Stop
                } elseif ([int]$listener.OwningProcess -eq [int]$v02Pid) {
                    Stop-Process -Id $listener.OwningProcess -Force -ErrorAction Stop
                } else {
                    $process = Get-CimInstance Win32_Process -Filter "ProcessId=$($listener.OwningProcess)"
                    $imagePath = if ($process) { [string]$process.ExecutablePath } else { '' }
                    if ([string]::IsNullOrWhiteSpace($imagePath)) {
                        throw 'Rollback could not identify the process on the V3 port; it was left untouched.'
                    }
                    $processPath = [IO.Path]::GetFullPath($imagePath)
                    if ([string]::Equals($processPath,$candidatePath,[StringComparison]::OrdinalIgnoreCase)) {
                        Stop-Process -Id $listener.OwningProcess -Force -ErrorAction Stop
                    } elseif ([string]::Equals($processPath,$v02Path,[StringComparison]::OrdinalIgnoreCase)) {
                        Stop-Process -Id $listener.OwningProcess -Force -ErrorAction Stop
                    } else {
                        throw 'Rollback found an unexpected process on the V3 port; it was left untouched.'
                    }
                }
            }
            if ([DateTime]::UtcNow -ge $stopDeadline) { break }
            Start-Sleep -Milliseconds 500
        } while ($true)
        Wait-ForListener 4193 $false 10
    }
    $stagedRunner = "$oldRunner.local-v03.tmp"
    if (Test-Path -LiteralPath $stagedRunner -PathType Leaf) { Remove-Item -LiteralPath $stagedRunner -Force }
    if ($runnerChanged -and $backupRoot -and (Test-Path -LiteralPath (Join-Path $backupRoot 'Run-KammiV3.ps1.before') -PathType Leaf)) {
        $restoreTemp = "$oldRunner.rollback.tmp"
        Copy-Item -LiteralPath (Join-Path $backupRoot 'Run-KammiV3.ps1.before') -Destination $restoreTemp -Force
        Set-Acl -LiteralPath $restoreTemp -AclObject $oldRunnerAcl
        Move-Item -LiteralPath $restoreTemp -Destination $oldRunner -Force
        if ((Get-Sha256 $oldRunner) -ne [string]$currentRunnerHash) { throw 'Previous runner hash was not restored.' }
        $script:runnerChanged = $false
    }
    # Both builds use the same V03 storage. Preserve writes accepted after the backup.
    Start-ScheduledTask -TaskName $taskName
    $restoredHealth = Wait-Health 'http://127.0.0.1:4193/health' 60
    if ($restoredHealth.status -ne 'ok' -or $restoredHealth.version -ne '0.3.0') { throw 'Previous V03 runner did not recover.' }
    $script:cutoverState = 'rolled_back'
    [ordered]@{status='rolled_back'; reason=$Reason; previous_health=$restoredHealth.status; live_store_restored_from_backup=$false} |
        ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $backupRoot 'rollback-receipt.json') -Encoding UTF8
}

try {
    Write-Host 'Checking the saved read-only preflight and candidate binaries...'
    if (-not (Test-Path -LiteralPath $PreflightPath -PathType Leaf)) { throw 'Read-only preflight file is missing.' }
    $preflight = Get-Content -LiteralPath $PreflightPath -Raw | ConvertFrom-Json
    $ownerSid = [string]$preflight.owner.user_sid
    $serviceSid = [string]$preflight.task.principal_sid
    if (-not $ownerSid -or -not $serviceSid) { throw 'Preflight is missing the owner or service SID.' }
    $currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    if ($currentSid -ne $ownerSid) { throw 'Elevated session is not the same Windows user that owns the local route.' }
    if ($preflight.task.name -ne $taskName -or $preflight.task.principal -ne 'KammiV3Worker' -or $preflight.task.logon_type -ne 'Password' -or $preflight.task.run_level -ne 'Limited') { throw 'Live task identity differs from the inspected V02 configuration.' }
    if ((Get-Sha256 $oldExe) -ne [string]$preflight.installed_v02.sha256) { throw 'Installed V02 binary changed since preflight.' }
    $currentRunnerHash = Get-Sha256 $oldRunner
    if ((Get-Sha256 (Join-Path $CandidateDir 'kammid.exe')) -ne $expected['kammid.exe']) { throw 'V03 daemon candidate hash mismatch.' }
    if ((Get-Sha256 (Join-Path $CandidateDir 'kammi-local-mcp.exe')) -ne $expected['kammi-local-mcp.exe']) { throw 'V03 MCP adapter candidate hash mismatch.' }
    if ((Get-Sha256 (Join-Path $CandidateDir 'kammi.exe')) -ne $expected['kammi.exe']) { throw 'V03 CLI candidate hash mismatch.' }
    if (Test-Path -LiteralPath $InstallDir) {
        foreach ($name in @('kammid.exe','kammi-local-mcp.exe','kammi.exe')) { Assert-Hash (Join-Path $InstallDir $name) $expected[$name] "Existing installed $name" }
        $installedAcl = Get-Acl -LiteralPath $InstallDir
        foreach ($rule in $installedAcl.Access) {
            if ($rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Allow -and $rule.IdentityReference -match 'Everyone|BUILTIN\\Users|Authenticated Users' -and $rule.FileSystemRights.ToString() -match 'Write|Modify|FullControl') {
                throw 'Existing V03 install directory grants write access too broadly.'
            }
        }
        $readableSids = @()
        foreach ($rule in $installedAcl.Access) {
            if ($rule.AccessControlType -eq [Security.AccessControl.AccessControlType]::Allow -and ($rule.FileSystemRights -band [Security.AccessControl.FileSystemRights]::ReadAndExecute)) {
                try { $readableSids += $rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } catch { }
            }
        }
        if ($ownerSid -notin $readableSids -or $serviceSid -notin $readableSids) { throw 'Existing V03 install directory does not grant read/execute to the owner and daemon account.' }
    }
    if ((Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4198 -State Listen -ErrorAction SilentlyContinue)) { throw 'Compatibility-test port 4198 is already in use.' }

    $beforeGateway = Invoke-RestMethod -Uri $gatewayHealthUrl -TimeoutSec 8
    if ($beforeGateway.status -ne 'ok' -or -not $beforeGateway.library_enabled) { throw 'Optimized Library gateway is not healthy; no cutover made.' }
    $publicBefore = $null
    try { $publicBefore = Invoke-RestMethod -Uri $publicHealthUrl -TimeoutSec 10 } catch { }

    $task = Get-ScheduledTask -TaskName $taskName
    $taskInfo = Get-ScheduledTaskInfo -TaskName $taskName
    if ([string]$task.Principal.UserId -ne [string]$preflight.task.principal -or [string]$task.Principal.LogonType -ne 'Password' -or [string]$task.Principal.RunLevel -ne 'Limited') { throw 'Live task principal changed since preflight.' }
    $oldActions = @($task.Actions)
    if ($oldActions.Count -ne 1) { throw 'Expected exactly one existing daemon task action.' }
    $oldTaskXml = Export-ScheduledTask -TaskName $taskName

    $timestamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
    New-Item -ItemType Directory -Path $BackupBase -Force | Out-Null
    $backupRoot = Join-Path $BackupBase $timestamp
    if (Test-Path -LiteralPath $backupRoot) { throw 'Unique backup directory already exists.' }
    New-Item -ItemType Directory -Path $backupRoot | Out-Null
    Set-RestrictedBackupAcl $backupRoot
    $taskXmlPath = Join-Path $backupRoot 'scheduled-task-before.xml'
    [IO.File]::WriteAllText($taskXmlPath, $oldTaskXml, [Text.UTF8Encoding]::new($false))
    $actionBackup = [ordered]@{execute=$oldActions[0].Execute; arguments=$oldActions[0].Arguments; working_directory=$oldActions[0].WorkingDirectory; principal=[string]$task.Principal.UserId; logon_type=[string]$task.Principal.LogonType; run_level=[string]$task.Principal.RunLevel}
    [IO.File]::WriteAllText((Join-Path $backupRoot 'scheduled-task-before.json'), ($actionBackup | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))

    Write-Host 'Taking a read-only checkpoint of the current Library graph...'
    $checkpoint = Invoke-WorkerCheckpoint
    $before = Invoke-RestMethod -Uri 'http://127.0.0.1:4193/health' -TimeoutSec 5
    if ($before.version -ne '0.3.0') { throw 'This repair requires a live V03 predecessor.' }
    if ($before.status -ne 'ok' -or [string]$before.graph.identity_sha256 -ne [string]$checkpoint.identity_sha256 -or [long]$before.graph.revision -ne [long]$checkpoint.revision) { throw 'Live V03 graph health did not match its fresh checkpoint.' }
    $listener = Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen | Select-Object -First 1
    $v02Pid = [int]$listener.OwningProcess

    if (-not (Test-Path -LiteralPath $InstallDir)) {
        Write-Host 'Installing the side-by-side V03 binaries...'
        New-Item -ItemType Directory -Path $InstallDir | Out-Null
        Set-ProtectedInstallAcl $InstallDir
        foreach ($name in @('kammid.exe','kammi-local-mcp.exe','kammi.exe')) {
            $source = Join-Path $CandidateDir $name
            $destination = Join-Path $InstallDir $name
            Copy-Item -LiteralPath $source -Destination $destination
            Assert-Hash $destination $expected[$name] "Installed $name"
        }
        [IO.File]::WriteAllText((Join-Path $InstallDir 'pipe-server-sid.txt'), $serviceSid, [Text.Encoding]::ASCII)
    }
    $installedPin = Join-Path $InstallDir 'pipe-server-sid.txt'
    if ([IO.File]::ReadAllText($installedPin).Trim() -ne $serviceSid) { throw 'Installed pipe owner pin does not match the existing task account.' }

    $runner = [IO.File]::ReadAllText($oldRunner)
    $knownExecutables = @(
        "& 'C:\Program Files\KammiV3\bin\kammid.exe'",
        "& 'C:\Program Files\KammiV3\local-agent-v01\kammid.exe'",
        "& 'C:\Program Files\KammiV3\local-agent-v02\kammid.exe'",
        "& '$InstallDir\kammid.exe'"
    )
    $matchedExecutables = @($knownExecutables | Where-Object { [regex]::Matches($runner, [regex]::Escape($_)).Count -eq 1 })
    if ($matchedExecutables.Count -ne 1) { throw 'Current runner must contain exactly one known Kammi daemon path.' }
    $runnerCandidate = $runner.Replace($matchedExecutables[0], "& '$InstallDir\kammid.exe'")
    $requirePattern = '(?m)^([ \t]*--require-auth)(.*)$'
    if ([regex]::Matches($runnerCandidate, $requirePattern).Count -ne 1) { throw 'Current runner require-auth argument did not match the reviewed structure.' }
    $ownerSidPattern = '(?m)--local-owner-sid\s+[''\"]?([^''\"\s]+)[''\"]?'
    $ownerSidMatches = [regex]::Matches($runnerCandidate, $ownerSidPattern)
    if ($ownerSidMatches.Count -gt 1) { throw 'Current runner contains multiple local owner SID arguments.' }
    if ($ownerSidMatches.Count -eq 1) {
        if ($ownerSidMatches[0].Groups[1].Value -ne $ownerSid) { throw 'Current runner is bound to a different owner SID.' }
    } else {
        $runnerCandidate = [regex]::Replace($runnerCandidate, $requirePattern, ('$1 --local-owner-sid ' + "'" + $ownerSid + "'$2"))
    }
    if ($runnerCandidate -match '(?i)--(?:reader|worker|scorer|custody)-token\s+(?!file)') { throw 'Transformed runner contains a raw-token argument.' }
    $runnerTokens = $null
    $runnerParseErrors = $null
    [Management.Automation.Language.Parser]::ParseInput($runnerCandidate,[ref]$runnerTokens,[ref]$runnerParseErrors) | Out-Null
    if ($runnerParseErrors.Count -gt 0) { throw 'Transformed V03 runner failed PowerShell syntax validation.' }
    $oldRunnerAcl = Get-Acl -LiteralPath $oldRunner
    $runnerBackupPath = Join-Path $backupRoot 'Run-KammiV3.ps1.before'
    Copy-Item -LiteralPath $oldRunner -Destination $runnerBackupPath
    if ((Get-Sha256 $runnerBackupPath) -ne [string]$currentRunnerHash) { throw 'Current runner backup hash did not match its live preflight read.' }

    Write-Host 'Saving a verified copy of the live graph, then testing the new owner pipe on that copy...'
    # Arm rollback before stopping: any failure from this point must restore the previous task and data.
    $v02Stopped = $true
    # Stop the V02 task, then verify the listener owner before terminating any remaining child.
    try { Stop-ScheduledTask -TaskName $taskName -ErrorAction Stop } catch { }
    $stopDeadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $still = @(Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen -ErrorAction SilentlyContinue)
        if ($still.Count -eq 0) { break }
        if ([DateTime]::UtcNow -ge $stopDeadline) {
            foreach ($entry in $still) {
                if ($entry.OwningProcess -ne $v02Pid) { throw 'An unexpected process took over port 4193 during stop.' }
                Stop-Process -Id $v02Pid -Force -ErrorAction Stop
            }
            break
        }
        Start-Sleep -Milliseconds 500
    } while ($true)
    Wait-ForListener 4193 $false 20
    $backupStore = Join-Path $backupRoot 'store'
    Copy-Tree -Source $DataDir -Destination $backupStore -PreserveAcl
    $backupInventory = Get-FileInventory $backupStore
    if ($backupInventory.Count -eq 0) { throw 'V02 data backup is empty.' }
    $inventoryPath = Join-Path $backupRoot 'store-manifest.json'
    [IO.File]::WriteAllText($inventoryPath, (ConvertTo-Json -InputObject $backupInventory -Depth 6), [Text.UTF8Encoding]::new($false))
    $sourceInventory = Get-FileInventory $DataDir
    $backupComparison = Compare-FileInventories $sourceInventory $backupInventory
    if (-not $backupComparison.matches) { throw "V02 data backup mismatch: $($backupComparison.differences -join ', ')." }

    # Prove the release opens the exact V02 data on an isolated loopback port before cutover.
    $cloneRoot = Join-Path $backupRoot 'compat-clone'
    $cloneData = Join-Path $cloneRoot 'store'
    New-Item -ItemType Directory -Path $cloneRoot | Out-Null
    Copy-Tree -Source $backupStore -Destination $cloneData
    $compatBin = Join-Path $cloneRoot 'bin'
    New-Item -ItemType Directory -Path $compatBin | Out-Null
    foreach ($name in $expected.Keys) {
        $binary = Join-Path $compatBin $name
        Copy-Item -LiteralPath (Join-Path $InstallDir $name) -Destination $binary
        Assert-Hash $binary $expected[$name] "Compatibility $name"
    }
    [IO.File]::WriteAllText((Join-Path $compatBin 'pipe-server-sid.txt'), $ownerSid, [Text.Encoding]::ASCII)
    $compatPipe = '\\.\pipe\kammi-v3-local-research-compat-' + $timestamp
    $compatArgs = @(
        '--data-dir', (Quote-Arg $cloneData), '--bind', '127.0.0.1:4198',
        '--owner-pubkey-file', (Quote-Arg $ownerPubkey), '--reader-token-file', (Quote-Arg $readerToken),
        '--worker-token-file', (Quote-Arg $workerTokenServer), '--scorer-token-file', (Quote-Arg $scorerToken),
        '--custody-token-file', (Quote-Arg $custodyToken), '--artifact-allowlist-dir', (Quote-Arg $allowlist),
        '--local-owner-sid', (Quote-Arg $ownerSid), '--local-pipe-name', (Quote-Arg $compatPipe), '--require-auth'
    ) -join ' '
    $compatOut = Join-Path $backupRoot 'compat.stdout.log'
    $compatErr = Join-Path $backupRoot 'compat.stderr.log'
    $compat = Start-Process -FilePath (Join-Path $compatBin 'kammid.exe') -ArgumentList $compatArgs -WorkingDirectory $compatBin -WindowStyle Hidden -RedirectStandardOutput $compatOut -RedirectStandardError $compatErr -PassThru
    try {
        $compatHealth = Wait-Health 'http://127.0.0.1:4198/health' 60
        Assert-SameGraph $checkpoint $compatHealth.graph 'V03 compatibility open'
        $compatWho = Invoke-LocalCliProbe $compatBin $compatPipe (Join-Path $backupRoot 'compat-whoami') 'V03 compatibility identity probe' $compatErr
        if ($compatWho.agent_id -ne 'local-owner' -or $compatWho.principal_sid -ne $ownerSid -or -not $compatWho.connection_id) { throw 'V03 compatibility identity did not match the configured local owner.' }
    }
    finally {
        if (-not $compat.HasExited) { Stop-Process -Id $compat.Id -Force -ErrorAction SilentlyContinue }
        Wait-ForListener 4198 $false 30
        if (Test-Path -LiteralPath $cloneRoot) {
            $resolved = [IO.Path]::GetFullPath($cloneRoot)
            $parent = [IO.Path]::GetFullPath($backupRoot).TrimEnd('\') + '\'
            if (-not $resolved.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase)) { throw 'Compatibility cleanup path escaped the cutover backup root.' }
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }

    Write-Host 'Compatibility identity passed. Switching the existing task runner to the side-by-side V03 install...'
    $runnerTemp = "$oldRunner.local-v03.tmp"
    if (Test-Path -LiteralPath $runnerTemp) { throw 'A prior temporary runner file exists; refusing to overwrite it.' }
    [IO.File]::WriteAllText($runnerTemp, $runnerCandidate, [Text.UTF8Encoding]::new($false))
    Set-Acl -LiteralPath $runnerTemp -AclObject $oldRunnerAcl
    $runnerChanged = $true
    Move-Item -LiteralPath $runnerTemp -Destination $oldRunner -Force
    $runnerHash = Get-Sha256 $oldRunner
    $candidateStartAttempted = $true
    Start-ScheduledTask -TaskName $taskName
    $candidateStarted = $true
    $updatedTask = Get-ScheduledTask -TaskName $taskName
    if ([string]$updatedTask.Principal.UserId -ne [string]$preflight.task.principal -or [string]$updatedTask.Principal.LogonType -ne 'Password' -or [string]$updatedTask.Principal.RunLevel -ne 'Limited') { throw 'Task principal changed during cutover.' }
    if ([string]$updatedTask.Actions[0].Execute -ne [string]$oldActions[0].Execute -or [string]$updatedTask.Actions[0].Arguments -ne [string]$oldActions[0].Arguments -or [string]$updatedTask.Actions[0].WorkingDirectory -ne [string]$oldActions[0].WorkingDirectory) { throw 'Task action changed during cutover.' }
    Write-Host 'Waiting for the restarted Library daemon to become healthy...'
    $newHealth = Wait-Health 'http://127.0.0.1:4193/health' 90
    $newListener = Get-NetTCPConnection -LocalAddress '127.0.0.1' -LocalPort 4193 -State Listen | Select-Object -First 1
    if (-not $newListener) { throw 'V03 health answered without a local listener.' }
    $newProcess = Get-CimInstance Win32_Process -Filter "ProcessId=$($newListener.OwningProcess)"
    if (-not $newProcess -or [string]::IsNullOrWhiteSpace([string]$newProcess.ExecutablePath)) { throw 'Could not verify the installed V03 daemon image for port 4193.' }
    if ([IO.Path]::GetFullPath([string]$newProcess.ExecutablePath) -ne [IO.Path]::GetFullPath((Join-Path $InstallDir 'kammid.exe'))) { throw 'Port 4193 is not served by the installed V03 daemon.' }
    $candidatePid = [int]$newListener.OwningProcess
    Assert-SameGraph $before.graph $newHealth.graph 'V03 live startup'
    Write-Host 'Checking the live owner identity through the local MCP pipe (20-second limit)...'
    $liveWhoami = Invoke-LocalCliProbe $InstallDir '\\.\pipe\kammi-v3-local-research' (Join-Path $backupRoot 'live-whoami') 'Installed V03 local owner identity probe'
    if ($liveWhoami.agent_id -ne 'local-owner' -or $liveWhoami.principal_sid -ne $ownerSid -or -not $liveWhoami.connection_id) { throw 'Installed local identity failed verification.' }
    $unauthStatus = 0
    try {
        $unauthStatus = [int](Invoke-WebRequest -UseBasicParsing -Uri 'http://127.0.0.1:4193/mcp' -Method Post -ContentType 'application/json' -Body '{}' -TimeoutSec 6).StatusCode
    } catch {
        if (-not $_.Exception.Response) { throw }
        $unauthStatus = [int]$_.Exception.Response.StatusCode
    }
    if ($unauthStatus -ne 401) { throw "Unauthenticated V03 HTTP MCP status was $unauthStatus, expected 401." }

    $afterGateway = Invoke-RestMethod -Uri $gatewayHealthUrl -TimeoutSec 8
    if ($afterGateway.status -ne 'ok' -or -not $afterGateway.library_enabled) { throw 'Library gateway did not pass its post-cutover health check.' }
    $publicStatus = 'unverified'
    try { $publicAfter = Invoke-RestMethod -Uri $publicHealthUrl -TimeoutSec 10; $publicStatus = [string]$publicAfter.status } catch { }
    $cutoverState = 'deployed'
    $identityReceipt = [ordered]@{
        agent_id=$liveWhoami.agent_id; role=$liveWhoami.role; principal_sid=$liveWhoami.principal_sid
        installation_id=$liveWhoami.installation_id; connection_id=$liveWhoami.connection_id; session_id=$liveWhoami.session_id
        observed_app=$liveWhoami.observed_app; attribution_basis=$liveWhoami.attribution_basis; confidence=$liveWhoami.confidence
        image_sha256=$liveWhoami.image_sha256; app_build_fingerprint=$liveWhoami.app_build_fingerprint
        permitted_scopes=$liveWhoami.permitted_scopes; authority=$liveWhoami.authority; rules_version=$liveWhoami.rules_version
    }
    $receipt = [ordered]@{
        schema='kammi-v3-local-agent-cutover/1'; status='deployed'; completed_utc=[DateTime]::UtcNow.ToString('o')
        owner_sid=$ownerSid; service_account=[string]$updatedTask.Principal.UserId; service_sid=$serviceSid
        local_pipe='\\.\pipe\kammi-v3-local-research'; local_identity=$identityReceipt
        v02_binary_sha256=(Get-Sha256 $oldExe); v03_binary_sha256=$expected['kammid.exe']; mcp_adapter_sha256=$expected['kammi-local-mcp.exe']; cli_sha256=$expected['kammi.exe']
        runner_path=$oldRunner; runner_sha256=$runnerHash; install_dir=$InstallDir
        data_dir=$DataDir; data_backup=$backupStore; data_backup_inventory_sha256=(Get-Sha256 $inventoryPath)
        v02_checkpoint_revision=[long]$checkpoint.revision; v03_revision_after_restart=[long]$newHealth.graph.revision
        graph_revision_note='Revision is renumbered on restart; stable identity and node/edge counts were compared.'
        graph_identity_sha256=[string]$newHealth.graph.identity_sha256
        v03_unauthenticated_mcp_status=$unauthStatus; optimized_gateway_local_status=[string]$afterGateway.status; optimized_gateway_public_status=$publicStatus
        task_definition_preserved=$true; v02_binary_preserved=$true; gateway_tunnel_modified=$false; research_records_modified=$false
    }
    $receiptPath = Join-Path $backupRoot 'cutover-receipt.json'
    [IO.File]::WriteAllText($receiptPath, ($receipt | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Write-Output (ConvertTo-Json -InputObject ([ordered]@{status='deployed'; backup=$backupStore; receipt=$receiptPath; graph_revision=$receipt.v03_revision_after_restart; local_identity=$liveWhoami.agent_id; observed_app=$liveWhoami.observed_app; attribution_confidence=$liveWhoami.confidence; gateway_local=$afterGateway.status; gateway_public=$publicStatus; unauthenticated_http=$unauthStatus; binaries=$expected}) -Depth 5 -Compress)
}
catch {
    $failure = $_.Exception.Message
    if ($v02Stopped -or $runnerChanged -or $candidateStartAttempted) {
        try { Restore-PreviousRunner $failure } catch { $failure += '; rollback error: ' + $_.Exception.Message }
    }
    $cutoverState = if ($v02Stopped -or $runnerChanged -or $candidateStartAttempted) { 'failed_or_rolled_back' } else { 'no_cutover' }
    if ($backupRoot -and (Test-Path -LiteralPath $backupRoot)) {
        [ordered]@{status=$cutoverState; failure=$failure; utc=[DateTime]::UtcNow.ToString('o')} |
            ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $backupRoot 'failure-receipt.json') -Encoding UTF8
    }
    Write-Error $failure
    exit 1
}
