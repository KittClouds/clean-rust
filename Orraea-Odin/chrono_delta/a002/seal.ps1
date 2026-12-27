$ErrorActionPreference='Stop'
$t='C:/orraea-odin-target/chrono_delta'
$base="$t/CHRONO-DELTA-A001-MANIFEST.sha256"
if((Get-FileHash $base).Hash -ne '9774AA5B041FC7359780619C7C8B65FEC58E98E527B4511D1DA3BFE615BED920'){throw 'baseline'}
function Confirm-Seal($path){
 $lines=Get-Content $path
 foreach($line in $lines){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}}
 Write-Host "$($lines.Count) verified $((Get-FileHash $path).Hash)"
}
Confirm-Seal $base
foreach($f in 'chrono_delta_run_raw.json','chrono_delta_snapshot.bin','inputs.bin'){
 if((Get-FileHash "$t/run1/$f").Hash -ne (Get-FileHash "$t/a002/run1/$f").Hash){throw $f}
}
$m=[IO.Path]::GetFullPath("$t/a002/CHRONO-DELTA-A002-MANIFEST.sha256")
Get-ChildItem $PSScriptRoot,"$t/a002" -Recurse -File | Where-Object FullName -ne $m | Sort-Object FullName | ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.FullName)"} | Set-Content $m
Confirm-Seal $m
