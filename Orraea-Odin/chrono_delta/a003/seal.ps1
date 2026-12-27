$ErrorActionPreference='Stop'
$t='C:/orraea-odin-target/chrono_delta'
foreach($x in @(@('CHRONO-DELTA-A001','9774AA5B041FC7359780619C7C8B65FEC58E98E527B4511D1DA3BFE615BED920'),@('a002/CHRONO-DELTA-A002','D00E2E20A3EE086752D424AB4C267846C216497FABB42EB7C7C98E3517A62B94'))){$m="$t/$($x[0])-MANIFEST.sha256";if((Get-FileHash $m).Hash -ne $x[1]){throw $m};foreach($line in Get-Content $m){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}};(Get-Content $m).Count}
if((Get-FileHash "$PSScriptRoot/../../bolmo_zf/src/blm_kernels.odin").Hash -ne (Get-Content "$t/a003/bolmo.sha256")){throw 'Bolmo source'}
$m=[IO.Path]::GetFullPath("$t/a003/MANIFEST.sha256")
Get-ChildItem $PSScriptRoot,"$t/a003" -Recurse -File | Where-Object FullName -ne $m | Sort-Object FullName | ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.FullName)"} | Set-Content $m
foreach($line in Get-Content $m){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}}
(Get-Content $m).Count
(Get-FileHash $m).Hash
