#Requires -Version 5.1
[CmdletBinding()]
param([switch] $CheckOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$expected='C:\code land\clean-rust\program-infrastructure\kammi-link-v01\target\release\kammi-link-gateway.exe'
$candidate='D:\cargo-targets\kammi-link-named-library-v01\release\kammi-link-gateway.exe'
$origin='https://kammi-link.kittcloudworx.dpdns.org'
$health='http://127.0.0.1:4196/health'
$before=Invoke-RestMethod -Uri $health -TimeoutSec 5
if($before.status -cne 'ok' -or $before.library_enabled -ne $true){throw 'Unexpected live gateway health'}
$active=@(Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort 4196 -State Listen)
if($active.Count -ne 1){throw 'Expected one exact gateway listener'}
$oldProc=Get-Process -Id $active[0].OwningProcess
$live=Get-CimInstance Win32_Process -Filter "ProcessId=$($oldProc.Id)"
if($live.ExecutablePath -ine $expected -or -not $live.CommandLine.StartsWith('"' + $live.ExecutablePath + '" ',[StringComparison]::OrdinalIgnoreCase)){
    throw 'Existing gateway executable or command line identity differs.'
}
$launchArgs=$live.CommandLine.Substring($live.ExecutablePath.Length+3)
if($launchArgs -notlike "*--public-origin*$origin*"){throw 'Existing public origin differs.'}
$stage="$expected.library-stage-$([Guid]::NewGuid().ToString('n'))"
$backup="$expected.pre-named-library-$([DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ'))"
$oldHash=(Get-FileHash -LiteralPath $expected).Hash
$newHash=(Get-FileHash -LiteralPath $candidate).Hash
if($oldHash -cne '0A8E7C1D986F75BBF69D45619927E222B5B758698D123EC70CE5FAF4A3437737' -or
   $newHash -cne '533971E3F4A12C288712122BBC2132001177DF926574F8DF1890A94645172C36') { throw 'Installed or candidate gateway hash changed after qualification.' }
if($CheckOnly) {
    [pscustomobject]@{status='NAMED_LIBRARY_PREFLIGHT_PASS'; predecessor_sha256=$oldHash; candidate_sha256=$newHash} | ConvertTo-Json -Compress
    return
}
Copy-Item -LiteralPath $candidate -Destination $stage
if((Get-FileHash -LiteralPath $stage).Hash -cne $newHash){throw 'Staged release hash mismatch.'}
$stopped=$false
$swapped=$false
$replacement=$null
function Start-Gateway {
    Start-Process -FilePath $expected -ArgumentList $launchArgs -WindowStyle Hidden -PassThru
}
function Wait-Gateway([int] $GatewayPid) {
    for($i=0;$i -lt 100;$i++){
        try {
            $now=Invoke-RestMethod -Uri $health -TimeoutSec 2
            $listen=@(Get-NetTCPConnection -LocalAddress 127.0.0.1 -LocalPort 4196 -State Listen)
            if($now.status -ceq 'ok' -and $now.library_enabled -eq $true -and $listen.Count -eq 1 -and $listen[0].OwningProcess -eq $GatewayPid){return $now}
        } catch {}
        Start-Sleep -Milliseconds 350
    }
    throw 'The restarted process did not establish healthy loopback Library service.'
}
try {
    Stop-Process -Id $oldProc.Id
    $stopped=$true
    if(-not $oldProc.WaitForExit(10000)){throw 'Predecessor process did not exit.'}
    [IO.File]::Replace($stage,$expected,$backup)
    $swapped=$true
    $replacement=Start-Gateway
    $null=Wait-Gateway $replacement.Id
    $legacy=Invoke-RestMethod -Uri "$origin/.well-known/oauth-protected-resource/mcp/v1" -TimeoutSec 8
    $library=Invoke-RestMethod -Uri "$origin/.well-known/oauth-protected-resource/mcp/library/v1" -TimeoutSec 8
    if($legacy.resource -cne "$origin/mcp/v1" -or $legacy.resource_name -cne 'Kinetic Kammi Link L0' -or
       $library.resource -cne "$origin/mcp/library/v1" -or $library.resource_name -cne 'Kammi Lab Library'){
        throw 'Unexpected public resource metadata.'
    }
    $probeStatus = 0
    $probeChallenge = ''
    try {
        $probe = Invoke-WebRequest -UseBasicParsing -Uri "$origin/mcp/library/v1" -Method Post -Body '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' -ContentType 'application/json' -TimeoutSec 8
        $probeStatus = [int]$probe.StatusCode
    } catch {
        $probeResponse = $_.Exception.Response
        if ($null -eq $probeResponse) { throw }
        $probeStatus = [int]$probeResponse.StatusCode
        if ($probeResponse.Headers -is [Net.WebHeaderCollection]) {
            $probeChallenge = $probeResponse.Headers['WWW-Authenticate']
        } else {
            $probeChallenge = $probeResponse.Headers.WwwAuthenticate -join ','
        }
    }
    if($probeStatus -ne 401 -or $probeChallenge -notlike '*/oauth-protected-resource/mcp/library/v1*'){
        throw 'The new public route did not require authentication.'
    }
    [pscustomobject]@{status='NAMED_LIBRARY_ENDPOINT_READY';binary_sha256=$newHash;previous_sha256=$oldHash;backup=$backup;legacy_name=$legacy.resource_name;library_name=$library.resource_name;anonymous_status=$probeStatus} | ConvertTo-Json -Compress
} catch {
    $problem=$_
    if($replacement -and -not $replacement.HasExited){
        Stop-Process -Id $replacement.Id
        if(-not $replacement.WaitForExit(10000)){throw 'Candidate did not exit for rollback.'}
    }
    if($swapped){
        $restore="$expected.rollback-stage-$([Guid]::NewGuid().ToString('n'))"
        Copy-Item -LiteralPath $backup -Destination $restore
        [IO.File]::Replace($restore,$expected,"$backup.failed-candidate")
        if((Get-FileHash -LiteralPath $expected).Hash -cne $oldHash){throw 'Restored gateway hash differs from the predecessor.'}
    }
    if($stopped -and $oldProc.HasExited){
        $restored=Start-Gateway
        $null=Wait-Gateway $restored.Id
        Write-Output 'PREDECESSOR_RESTORED'
    }
    throw $problem
}
