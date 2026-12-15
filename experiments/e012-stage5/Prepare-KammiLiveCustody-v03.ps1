#Requires -Version 5.1
#Requires -RunAsAdministrator
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = 'C:\ProgramData\Kammi-Library-Custody-v03'
$fixturePort = 18765
$fixtureTask = 'Kammi-Library-Custody-BootProbe-v03'
$manifestPath = Join-Path $PSScriptRoot 'KammiLiveCustodyRuntime-v02.json'
$manifestHash = '5BCAF1970E5A8C53928437A5C76E2135C4E2C0BCFC601F5D977E4BAE098560DD'
$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$coordinator = [Security.Principal.WindowsIdentity]::GetCurrent().User
$review = Join-Path $root 'review'
$receipt = Join-Path $review 'boot-probe-v03.json'
$daemon = Join-Path $root 'runtime\bin\kammi-ledgerd.exe'
$config = Join-Path $root 'fixture.json'
$secretFile = Join-Path $root 'fixture-token.secret'
$writerPath = Join-Path $root 'Start-ProtectedWriter-v01.ps1'

function New-PrivateDirectory([string]$Path, [bool]$CoordinatorMayRead = $false) {
    if (Test-Path -LiteralPath $Path) { throw "DESTINATION_EXISTS:$Path" }
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in $admins, $system) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    if ($CoordinatorMayRead) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $coordinator, 'ReadAndExecute', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
    }
    $null = [IO.Directory]::CreateDirectory($Path, $acl)
}

function Write-NewText([string]$Path, [string]$Text) {
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes($Text)
    $file = [IO.File]::Open($Path, 'CreateNew', 'Write', 'None')
    try { $file.Write($bytes, 0, $bytes.Length); $file.Flush($true) }
    finally { $file.Dispose() }
}

function New-Token {
    $bytes = [byte[]]::new(32)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes); return [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant() }
    finally { [Array]::Clear($bytes, 0, $bytes.Length); $rng.Dispose() }
}

if ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ne $manifestHash) { throw 'RUNTIME_MANIFEST_SHA256_MISMATCH' }
if ((Get-Item -LiteralPath 'C:\ProgramData' -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'PROGRAMDATA_REPARSE_POINT' }
if (Get-ScheduledTask -TaskName $fixtureTask -ErrorAction SilentlyContinue) { throw 'BOOT_PROBE_TASK_EXISTS' }
if (Get-NetTCPConnection -LocalPort $fixturePort -State Listen -ErrorAction SilentlyContinue) { throw 'BOOT_PROBE_PORT_OCCUPIED' }
$liveBefore = @(Get-NetTCPConnection -LocalPort 8765 -State Listen | Select-Object -ExpandProperty OwningProcess)
if ($liveBefore.Count -ne 1) { throw 'LIVE_LISTENER_IDENTITY_AMBIGUOUS' }
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
New-PrivateDirectory $root
New-PrivateDirectory $review $true
$report = [ordered]@{status='BOOT_PROBE_INCOMPLETE';stage='COPY_RELEASE_RUNTIME';manifest_sha256=$manifestHash;legacy_live_pid=$liveBefore[0];protected_inputs_used=$false}
$proc = $null
$taskRegistered = $false
try {
    foreach ($entry in $manifest.files) {
        if ($entry.destination -notmatch '^(bin|source|native|ort|bge)/[a-zA-Z0-9._ /-]+$' -or
            $entry.destination -match '(?:^|/)\.{1,2}(?:/|$)') { throw 'INVALID_RUNTIME_MEMBER_PATH' }
        $source = Get-Item -LiteralPath $entry.source -Force
        if ($source.PSIsContainer -or ($source.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $source.Length -ne $entry.bytes -or (Get-FileHash -LiteralPath $source.FullName).Hash -ne $entry.sha256) { throw 'RUNTIME_SOURCE_BINDING_MISMATCH' }
        $destination = Join-Path (Join-Path $root 'runtime') $entry.destination.Replace('/', '\')
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        [IO.File]::Copy($source.FullName, $destination, $false)
        if ((Get-FileHash -LiteralPath $destination).Hash -ne $entry.sha256) { throw 'STAGED_RUNTIME_SHA256_MISMATCH' }
    }
    $report.runtime_files = @($manifest.files).Count
    $report.stage = 'START_PROBE_AS_SYSTEM'
    $report.runtime_bytes = ($manifest.files | Measure-Object bytes -Sum).Sum
    $store = Join-Path $root 'fixture-store'
    New-PrivateDirectory $store
    Write-NewText (Join-Path $store 'STORE.json') '{"schema":"KAMMI_STORE_V2","version":1}'
    $token = New-Token
    Write-NewText $secretFile $token
    Write-NewText $config (([ordered]@{port=$fixturePort;store=$store;token_file=$secretFile;log_prefix='fixture'}) | ConvertTo-Json -Compress)
    $launcher = @'
param([Parameter(Mandatory)][string]$ConfigPath)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$c=Get-Content -Raw -LiteralPath $ConfigPath | ConvertFrom-Json
$runtime=Join-Path $root 'runtime'
foreach ($e in @(Get-ChildItem Env: | Where-Object Name -Like 'KAMMI_*')) { Remove-Item -LiteralPath ('Env:'+$e.Name) }
$env:KAMMI_ROOT=$c.store
$env:KAMMI_PORT=[string]$c.port
$env:KAMMI_TOKEN_FILE=$c.token_file
if ($c.PSObject.Properties.Name -contains 'signing_key_file') { $env:KAMMI_SIGNING_KEY_FILE=$c.signing_key_file }
$env:KAMMI_SOURCE_DIR=Join-Path $runtime 'source'
$env:KAMMI_LBUG_NATIVE_DIR=Join-Path $runtime 'native'
$env:KAMMI_EMBEDDER='bge:'+(Join-Path $runtime 'bge')
$env:ORT_DYLIB_PATH=Join-Path $runtime 'ort\onnxruntime.dll'
$env:PATH="$runtime\native;$runtime\ort;$env:SystemRoot\System32;$env:SystemRoot"
$stdout=Join-Path $root ($c.log_prefix+'.stdout.log')
$stderr=Join-Path $root ($c.log_prefix+'.stderr.log')
$p=Start-Process -FilePath (Join-Path $runtime 'bin\kammi-ledgerd.exe') -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru -Wait
exit $p.ExitCode
'@
    Write-NewText $writerPath $launcher
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    # Set a process policy for the protected local script, without changing system policy.
    $launchCommand = @'
$ErrorActionPreference='Stop'
try {
  & 'C:\ProgramData\Kammi-Library-Custody-v03\Start-ProtectedWriter-v01.ps1' -ConfigPath 'C:\ProgramData\Kammi-Library-Custody-v03\fixture.json'
} catch {
  [IO.File]::WriteAllText('C:\ProgramData\Kammi-Library-Custody-v03\fixture-launch-failure.log', [string]$_.Exception.GetBaseException().Message)
  exit 1
}
'@
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($launchCommand))
    $args = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -EncodedCommand ' + $encoded
    $action = New-ScheduledTaskAction -Execute $ps -Argument $args -WorkingDirectory $root
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::FromMinutes(4)) -MultipleInstances IgnoreNew
    $null = Register-ScheduledTask -TaskName $fixtureTask -Action $action -Principal $principal -Settings $settings
    $taskRegistered = $true
    Start-ScheduledTask -TaskName $fixtureTask
    $uri = "http://127.0.0.1:$fixturePort/v1/status"
    $deadline = [datetime]::UtcNow.AddSeconds(70)
    $state = $null
    do {
        try { $state = Invoke-RestMethod -Uri $uri -Headers @{Authorization="Bearer $token"} -TimeoutSec 3 }
        catch { Start-Sleep -Milliseconds 400 }
    } while ($null -eq $state -and [datetime]::UtcNow -lt $deadline)
    if ($null -eq $state) {
        $report.probe_task_result = (Get-ScheduledTaskInfo -TaskName $fixtureTask).LastTaskResult
        foreach($leaf in 'fixture-launch-failure.log','fixture.stderr.log') {
            $log = Join-Path $root $leaf
            if (Test-Path -LiteralPath $log -PathType Leaf) {
                $report[$leaf] = @(Get-Content -LiteralPath $log -Tail 8 | ForEach-Object {
                    if ($_.Length -gt 300) { $_.Substring(0,300) } else { $_.ToString() }
                })
            }
        }
        throw 'SYSTEM_WRITER_READINESS_TIMEOUT'
    }
    $proc = Get-CimInstance Win32_Process -Filter "ProcessId = $([int]$state.writer.pid)"
    if ($proc.ExecutablePath -ne $daemon -or (Invoke-CimMethod -InputObject $proc -MethodName GetOwnerSid).Sid -ne $system.Value) { throw 'SYSTEM_PROBE_PROCESS_IDENTITY_MISMATCH' }
    if ($state.journal_events -ne 0) { throw 'PROBE_JOURNAL_NOT_EMPTY' }
    $denied = $false
    try { $null = Invoke-RestMethod -Uri $uri -TimeoutSec 3 }
    catch { $denied = [int]$_.Exception.Response.StatusCode -eq 401 }
    if (-not $denied) { throw 'ANONYMOUS_PROBE_DID_NOT_RETURN_401' }
    $report.system_writer_pid = $proc.ProcessId
    $report.fixture_gate = $state.flight_gate
    $report.fixture_events = $state.journal_events
    $report.anonymous_http_status = 401
    $report.status = 'SYSTEM_BOOT_PROBE_PASS'
    $report.stage = 'COMPLETE'
} catch {
    $report.error = $_.Exception.GetBaseException().Message
} finally {
    if ($taskRegistered) {
        $matching = @(Get-CimInstance Win32_Process -Filter "Name='kammi-ledgerd.exe'" | Where-Object { $_.ExecutablePath -eq $daemon })
        foreach ($p in $matching) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
        Stop-ScheduledTask -TaskName $fixtureTask -ErrorAction SilentlyContinue
    }
    $liveAfter = @(Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess)
    $report.live_listener_unchanged = ($liveAfter.Count -eq 1 -and $liveAfter[0] -eq $liveBefore[0])
    $report.utc = [DateTime]::UtcNow.ToString('o')
    Write-NewText $receipt (($report | ConvertTo-Json -Depth 6) + "`n")
}
if ($report.status -ne 'SYSTEM_BOOT_PROBE_PASS' -or !$report.live_listener_unchanged) { exit 1 }
