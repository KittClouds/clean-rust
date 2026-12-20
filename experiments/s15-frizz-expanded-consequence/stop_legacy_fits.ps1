param([Parameter(Mandatory=$true)][string]$RepairPath)
$ErrorActionPreference='Stop'
$repair=Get-Content -LiteralPath $RepairPath -Raw | ConvertFrom-Json
$coordinator=Get-CimInstance Win32_Process -Filter "ProcessId=$($repair.legacy_coordinator.pid)"
$trainer=Get-CimInstance Win32_Process -Filter "ProcessId=$($repair.legacy_trainer.pid)"
if(-not $coordinator -or -not $trainer){throw 'Expected original runners absent; do not stop another process'}
foreach($pair in @(@($coordinator,$repair.legacy_coordinator),@($trainer,$repair.legacy_trainer))){
    $actual=$pair[0]
    $expected=$pair[1]
    if($actual.Name -ne 'python.exe' -or $actual.CommandLine -ne $expected.command_line -or
       $actual.CreationDate.ToUniversalTime().ToString('o') -ne $expected.created_utc){
        throw 'Runner ownership/creation identity changed'
    }
}
if($trainer.ParentProcessId -ne $coordinator.ProcessId){throw 'Trainer ownership changed'}
# Stop the queue first so it cannot advance or write a false child-failure receipt.
Stop-Process -Id $coordinator.ProcessId -ErrorAction Stop
Stop-Process -Id $trainer.ProcessId -ErrorAction Stop
