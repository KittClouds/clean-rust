param(
    [Parameter(Mandatory=$true)][string]$SupersessionPath,
    [switch]$ValidateOnly
)
$ErrorActionPreference='Stop'

function Assert-RunnerIdentity($actual,$expected){
    if(-not $actual -or $actual.Name -ne 'python.exe' -or
       $actual.ProcessId -ne $expected.ProcessId -or
       $actual.CommandLine -ne $expected.CommandLine){
        throw 'Runner identity changed; do not terminate another process'
    }
    # ConvertFrom-Json may materialize ISO dates as DateTime. Compare exact UTC
    # ticks, not an ISO string against an automatically converted DateTime.
    $expectedCreated=([datetime]$expected.created_utc).ToUniversalTime()
    if($actual.CreationDate.ToUniversalTime().Ticks -ne $expectedCreated.Ticks){
        throw 'Runner creation time changed; do not terminate a reused PID'
    }
}

$shift=Get-Content -LiteralPath $SupersessionPath -Raw | ConvertFrom-Json
if($shift.status -ne 'CURRENT_LINEAR_FINISH_24_QUEUED_CAMPAIGN_SUPERSEDED'){
    throw 'Missing prospective supersession binding'
}
$coordinator=Get-CimInstance Win32_Process -Filter "ProcessId=$($shift.legacy_coordinator.ProcessId)"
$trainer=Get-CimInstance Win32_Process -Filter "ProcessId=$($shift.preserved_trainer.ProcessId)"
Assert-RunnerIdentity $coordinator $shift.legacy_coordinator
Assert-RunnerIdentity $trainer $shift.preserved_trainer
if($trainer.ParentProcessId -ne $coordinator.ProcessId){throw 'Current trainer ownership changed'}
if($ValidateOnly){
    # Live, non-mutating control, plus negative reused-PID/command controls.
    foreach($property in @('created_utc','CommandLine','ProcessId')){
        $fake=$shift.preserved_trainer | Select-Object *
        if($property -eq 'created_utc'){$fake.created_utc=([datetime]$fake.created_utc).AddTicks(1)}
        elseif($property -eq 'ProcessId'){$fake.ProcessId=0}
        else{$fake.CommandLine='not the owned trainer'}
        $rejected=$false
        try{Assert-RunnerIdentity $trainer $fake}catch{$rejected=$true}
        if(-not $rejected){throw 'Negative runner identity control did not reject'}
    }
    Write-Output 'PASS exact identities and three negative controls; no process stopped'
    return
}
$repairPath=Join-Path (Split-Path -Parent $SupersessionPath) 'CAMPAIGN-QUEUE-DETACH-REPAIR-v02.json'
$repair=Get-Content -LiteralPath $repairPath -Raw | ConvertFrom-Json
if($repair.status -ne 'QUALIFIED_EXECUTION_GUARD_REPAIR' -or
   $repair.supersession_sha256 -ne (Get-FileHash -LiteralPath $SupersessionPath -Algorithm SHA256).Hash.ToLowerInvariant() -or
   $repair.source_sha256 -ne (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant()){
    throw 'Unbound detach repair source or prospective contract'
}
# Stop the exact queue manager only, never the trainer or its process tree.
Stop-Process -Id $coordinator.ProcessId -ErrorAction Stop
$survivor=Get-CimInstance Win32_Process -Filter "ProcessId=$($shift.preserved_trainer.ProcessId)"
Assert-RunnerIdentity $survivor $shift.preserved_trainer
Write-Output 'Legacy queue stopped; current trainer preserved'
