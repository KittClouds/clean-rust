param([Parameter(Mandatory=$true)][string]$SupersessionPath)
$ErrorActionPreference='Stop'
$shift=Get-Content -LiteralPath $SupersessionPath -Raw | ConvertFrom-Json
if($shift.status -ne 'CURRENT_LINEAR_FINISH_24_QUEUED_CAMPAIGN_SUPERSEDED'){
    throw 'Missing prospective supersession binding'
}
$coordinator=Get-CimInstance Win32_Process -Filter "ProcessId=$($shift.legacy_coordinator.ProcessId)"
$trainer=Get-CimInstance Win32_Process -Filter "ProcessId=$($shift.preserved_trainer.ProcessId)"
foreach($pair in @(@($coordinator,$shift.legacy_coordinator),@($trainer,$shift.preserved_trainer))){
    $actual=$pair[0]
    $expected=$pair[1]
    if(-not $actual -or $actual.Name -ne 'python.exe' -or
       $actual.CommandLine -ne $expected.CommandLine -or
       $actual.CreationDate.ToUniversalTime().ToString('o') -ne $expected.created_utc){
        throw 'Runner identity changed; do not terminate another process'
    }
}
if($trainer.ParentProcessId -ne $coordinator.ProcessId){throw 'Current trainer ownership changed'}
# Stop this exact queue manager only. Never use a process-tree kill.
Stop-Process -Id $coordinator.ProcessId -ErrorAction Stop
$survivor=Get-CimInstance Win32_Process -Filter "ProcessId=$($shift.preserved_trainer.ProcessId)"
if(-not $survivor -or $survivor.CommandLine -ne $shift.preserved_trainer.CommandLine){
    throw 'Current trainer did not survive queue detach'
}
Write-Output 'Legacy queue stopped; current trainer preserved'
