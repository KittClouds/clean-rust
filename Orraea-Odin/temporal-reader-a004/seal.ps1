$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
 $prev='C:/orraea-odin-target/temporal-reader-a003/MANIFEST.sha256'
 if((Get-FileHash $prev).Hash -ne 'B503D549C22F58B462693DD50203536BC17BE1ECF6E781E0C4BB817868DA9644'){throw 'A003'}
 & ../temporal-reader-a003/seal.ps1
 foreach($file in 'models.odin','policy.odin','reader.odin','attention.odin','bolmo.odin','diagnose.odin'){
  if((Get-FileHash $file).Hash -ne (Get-FileHash "../temporal-reader-a003/$file").Hash){throw $file}
 }
 $o='C:/orraea-odin-target/temporal-reader-a004'
 $m=[IO.Path]::GetFullPath("$o/MANIFEST.sha256")
 if(!(Test-Path $m)){
  Get-ChildItem $PSScriptRoot,$o -Recurse -File | Sort-Object FullName | ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.FullName)"} | Set-Content $m
 }
 foreach($line in Get-Content $m){
  if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}
 }
 (Get-Content $m).Count
 (Get-FileHash $m).Hash
} finally {Pop-Location}
