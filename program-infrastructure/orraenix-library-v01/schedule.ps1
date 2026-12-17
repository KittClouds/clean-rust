$ErrorActionPreference='Stop'
$taskName='ORRAENIX-Library-Outbox-v01'
$folder='D:\orraenix-outbox-v01'
$python=Join-Path (Split-Path (Get-Command python.exe).Source) 'pythonw.exe'
if(!(Test-Path -LiteralPath $python)){throw 'No pythonw'}
$action=New-ScheduledTaskAction -Execute $python -Argument "-I -B $folder\drain.py"
$trigger=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)
$settings=New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 4)
$user=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Principal $user
Start-ScheduledTask -TaskName $taskName
