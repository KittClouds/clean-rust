<#
.SYNOPSIS
    Mock failure-injection test suite for Run-Stage5SyntheticRehearsal-v10.ps1 password rotation order.
.DESCRIPTION
    Extracts and executes the verbatim Get-Utf8Sha256 and Register-TaskAndRebindV06 functions from
    Run-Stage5SyntheticRehearsal-v10.ps1 using in-memory mocks. Touches zero real Windows accounts
    or scheduled tasks.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$v10Path = Join-Path $PSScriptRoot 'Run-Stage5SyntheticRehearsal-v10.ps1'
$tokens = $null; $errs = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($v10Path, [ref]$tokens, [ref]$errs)
if ($errs.Count -gt 0) { throw "Parse errors in v10 script: $($errs.Count)" }

# Extract exact verbatim functions from v10 AST
$funcs = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in @('Get-Utf8Sha256', 'Register-TaskAndRebindV06') }, $true)
if ($funcs.Count -ne 2) { throw "Expected 2 extracted functions, got $($funcs.Count)" }
foreach ($fn in $funcs) { Invoke-Expression $fn.Extent.Text }

$RunId = 'rehearsal-v10'

function New-MockHarness([string]$FailAt = 'None') {
    $state = [ordered]@{
        FailAt = $FailAt
        Events = [System.Collections.ArrayList]::new()
        AccountPassword = 'initial-v06-password'
        V06TaskPassword = 'initial-v06-password'
        V10TaskPassword = $null
        V06Xml = '<Task><Exec>Invoke-Synthetic-v06.ps1</Exec></Task>'
        V06Sddl = 'D:PAI(A;;FA;;;SY)(A;;FA;;;BA)(A;;FR;;;S-1-5-21-1437352242-3184704396-2143392977-1005)'
    }

    $v06Obj = New-Object PSObject -Property @{
        Xml = $state.V06Xml
        Definition = [PSCustomObject]@{ Kind = 'V06Def' }
        Sddl = $state.V06Sddl
    }
    $v06Obj | Add-Member -MemberType ScriptMethod -Name GetSecurityDescriptor -Value { param($secInfo) return $this.Sddl }

    $folder = New-Object PSObject
    $folder | Add-Member -MemberType NoteProperty -Name _State -Value $state
    $folder | Add-Member -MemberType NoteProperty -Name _V06 -Value $v06Obj
    $folder | Add-Member -MemberType ScriptMethod -Name GetTask -Value {
        param($name)
        if ($name -eq 'E012-Stage5-Local-Synthetic-v06') { return $this._V06 }
        throw "Unknown task: $name"
    }
    $folder | Add-Member -MemberType ScriptMethod -Name RegisterTaskDefinition -Value {
        param($name, $def, $flags, $user, $password, $logonType, $sddl)
        $null = $this._State.Events.Add("RegisterTaskDefinition:${name}:flags=${flags}")
        if ($name -eq 'E012-Stage5-Local-Synthetic-v06') {
            if ($this._State.FailAt -eq 'V06Rebind') { throw 'INJECTED_V06_REBIND_FAILURE' }
            $this._State.V06TaskPassword = $password
            return $this._V06
        }
        if ($this._State.FailAt -eq 'V10Register') { throw 'INJECTED_V10_REGISTRATION_FAILURE' }
        $this._State.V10TaskPassword = $password
        $t = New-Object PSObject -Property @{ Sddl = $sddl; LastRunTime = [datetime]::UtcNow }
        $t | Add-Member -MemberType ScriptMethod -Name GetSecurityDescriptor -Value { param($secInfo) return $this.Sddl }
        return $t
    }

    $service = New-Object PSObject
    $service | Add-Member -MemberType NoteProperty -Name _Folder -Value $folder
    $service | Add-Member -MemberType ScriptMethod -Name GetFolder -Value { param($p) return $this._Folder }
    $service | Add-Member -MemberType ScriptMethod -Name NewTask -Value {
        param($flags)
        $acts = New-Object PSObject
        $acts | Add-Member -MemberType ScriptMethod -Name Create -Value { param($t) return [PSCustomObject]@{ Path = ''; Arguments = '' } }
        return [PSCustomObject]@{
            RegistrationInfo = [PSCustomObject]@{ Description = '' }
            Settings = [PSCustomObject]@{ ExecutionTimeLimit = ''; MultipleInstances = 0; DisallowStartIfOnBatteries = $false; StopIfGoingOnBatteries = $false }
            Principal = [PSCustomObject]@{ UserId = ''; LogonType = 0; RunLevel = 0 }
            Actions = $acts
        }
    }

    return [PSCustomObject]@{ State = $state; Service = $service }
}

$script:ActiveMockState = $null
function Set-LocalUser {
    param([string]$Name, [securestring]$Password)
    $null = $script:ActiveMockState.Events.Add("Set-LocalUser:$Name")
    if ($script:ActiveMockState.FailAt -eq 'SetLocalUser') { throw 'INJECTED_SET_LOCAL_USER_FAILURE' }
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
    try { $script:ActiveMockState.AccountPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

$mockAccount = [PSCustomObject]@{
    Name = 'E012Stage5Worker'
    SID  = [PSCustomObject]@{ Value = 'S-1-5-21-1437352242-3184704396-2143392977-1005' }
}

# TEST 1: Injected v10 task registration failure MUST leave v06 already rebound to active password!
$h1 = New-MockHarness -FailAt 'V10Register'
$script:ActiveMockState = $h1.State
$audit1 = [ordered]@{}
$threw1 = $false
try {
    $null = Register-TaskAndRebindV06 'E012-Stage5-Local-rehearsal-v10' 'E012-Stage5-Local-Synthetic-v06' $mockAccount '-File test.ps1' 12 $audit1 $h1.Service
} catch {
    if ($_.Exception.Message -like '*INJECTED_V10_REGISTRATION_FAILURE*') { $threw1 = $true } else { throw }
}
if (-not $threw1) { throw 'TEST 1 FAIL: expected injected v10 registration failure' }
if ($h1.State.V06TaskPassword -ne $h1.State.AccountPassword) {
    throw 'TEST 1 FAIL: v06 task left with STALE password after v10 registration failure!'
}
if ($h1.State.AccountPassword -eq 'initial-v06-password') { throw 'TEST 1 FAIL: password did not rotate' }
if (-not $audit1['E012Stage5Worker'].rebound_before_new_task) { throw 'TEST 1 FAIL: audit missing rebound_before_new_task' }
$expectedOrder1 = 'Set-LocalUser:E012Stage5Worker|RegisterTaskDefinition:E012-Stage5-Local-Synthetic-v06:flags=20|RegisterTaskDefinition:E012-Stage5-Local-rehearsal-v10:flags=22'
if (($h1.State.Events -join '|') -ne $expectedOrder1) { throw "TEST 1 FAIL: unexpected order $($h1.State.Events -join '|')" }
Write-Host "TEST 1 PASS: On injected v10 registration failure, v06 is ALREADY rebound to active rotated password (zero stale credentials)"

# TEST 2: Injected Set-LocalUser failure MUST leave original password and v06 untouched!
$h2 = New-MockHarness -FailAt 'SetLocalUser'
$script:ActiveMockState = $h2.State
$audit2 = [ordered]@{}
$threw2 = $false
try {
    $null = Register-TaskAndRebindV06 'E012-Stage5-Local-rehearsal-v10' 'E012-Stage5-Local-Synthetic-v06' $mockAccount '-File test.ps1' 12 $audit2 $h2.Service
} catch {
    if ($_.Exception.Message -eq 'INJECTED_SET_LOCAL_USER_FAILURE') { $threw2 = $true } else { throw }
}
if (-not $threw2) { throw 'TEST 2 FAIL: expected injected Set-LocalUser failure' }
if ($h2.State.V06TaskPassword -ne 'initial-v06-password' -or $h2.State.AccountPassword -ne 'initial-v06-password') {
    throw 'TEST 2 FAIL: credentials changed on Set-LocalUser failure'
}
if ($h2.State.Events.Count -ne 1) { throw "TEST 2 FAIL: unexpected extra calls $($h2.State.Events -join '|')" }
Write-Host "TEST 2 PASS: On Set-LocalUser failure, v06 and account remain untouched with original valid password"

# TEST 3: Normal success path binds v06 FIRST, then v10, with identical password & preserved XML/SDDL
$h3 = New-MockHarness -FailAt 'None'
$script:ActiveMockState = $h3.State
$audit3 = [ordered]@{}
$res3 = Register-TaskAndRebindV06 'E012-Stage5-Local-rehearsal-v10' 'E012-Stage5-Local-Synthetic-v06' $mockAccount '-File test.ps1' 12 $audit3 $h3.Service
if ($h3.State.V06TaskPassword -ne $h3.State.AccountPassword -or $h3.State.V10TaskPassword -ne $h3.State.AccountPassword) {
    throw 'TEST 3 FAIL: password mismatch across account, v06, and v10'
}
if (($h3.State.Events -join '|') -ne $expectedOrder1) { throw "TEST 3 FAIL: unexpected order $($h3.State.Events -join '|')" }
if (-not ($res3.rebound_v06_task.sddl_preserved -and $res3.rebound_v06_task.xml_sha256_preserved)) {
    throw 'TEST 3 FAIL: v06 SDDL/XML preservation flags not true'
}
Write-Host "TEST 3 PASS: Normal rotation binds v06 FIRST (flags=20), then v10 (flags=22), with matching password and preserved XML/SDDL"
Write-Host "ALL 3 ROTATION-ORDER TESTS PASSED"
