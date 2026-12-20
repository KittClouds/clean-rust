param([switch]$Rollback)
$ErrorActionPreference='Stop'
$root='D:\orraenix-workbench-r02'
$before='D:\orraenix-library-r01\previous'
$after='D:\orraenix-library-r01\release'
if($Rollback){$before,$after=$after,$before}
$files=@('orraenix-workspace.exe','workbench.py','serve-workbench-tunnel.py')
foreach($file in $files){
 if((Get-FileHash "$root\$file").Hash -ne (Get-FileHash "$before\$file").Hash){throw "Changed $file"}
 Copy-Item -LiteralPath "$after\$file" -Destination "$root\$file.next" -Force
 if((Get-FileHash "$root\$file.next").Hash -ne (Get-FileHash "$after\$file").Hash){throw "Staging failure $file"}
}
foreach($file in $files){
 $save="$root\$file.$([guid]::NewGuid()).previous"
 [IO.File]::Replace("$root\$file.next","$root\$file",$save)
 Get-FileHash "$root\$file" | Format-List Hash,Path
}
