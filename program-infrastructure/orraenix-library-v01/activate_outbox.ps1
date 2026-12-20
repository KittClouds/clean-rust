param([switch]$Rollback)
$ErrorActionPreference='Stop'
$root='D:\orraenix-workbench-r02'
$before='D:\orraenix-outbox-v01\previous'
$after='D:\orraenix-outbox-v01\release'
if($Rollback){$before,$after=$after,$before}
$files=@('orraenix-workspace.exe','workbench.py','serve-workbench-tunnel.py')
foreach($file in $files){
 if((Get-FileHash "$root\$file").Hash -ne (Get-FileHash "$before\$file").Hash){throw "Changed $file"}
 Copy-Item -LiteralPath "$after\$file" -Destination "$root\$file.next" -Force
 if((Get-FileHash "$root\$file.next").Hash -ne (Get-FileHash "$after\$file").Hash){throw "Staging failure $file"}
}
if(!$Rollback){
 foreach($profile in @("$root\website-agent.json","D:\orraenix-gemini-r01\gemini-agent.json")){
  $pin=[IO.Path]::ChangeExtension($profile,'outbox.pin')
  $expected=(Get-Content -LiteralPath (Join-Path $after ([IO.Path]::GetFileName($pin))) -Raw).Trim()
  if((Get-FileHash -LiteralPath $profile).Hash -ne $expected){throw "Profile changed $profile"}
  if(Test-Path -LiteralPath $pin){
   if([IO.File]::ReadAllText($pin).Trim() -ne $expected){throw "Existing pin changed"}
  }else{[IO.File]::WriteAllText($pin,$expected)}
 }
}
foreach($file in $files){
 $save="$root\$file.$([guid]::NewGuid()).previous"
 [IO.File]::Replace("$root\$file.next","$root\$file",$save)
 Get-FileHash "$root\$file" | Format-List Hash,Path
}

