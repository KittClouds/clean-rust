$ErrorActionPreference='Stop'
Push-Location $PSScriptRoot
try {
$t='C:/orraea-odin-target/chrono_delta'
foreach($x in @(@('a003/MANIFEST','944352DC3BC56F5650D3E30701D7A3A7C4B1EC303B5C37071EE024DF099AC992'),@('CHRONO-DELTA-A001','9774AA5B041FC7359780619C7C8B65FEC58E98E527B4511D1DA3BFE615BED920'),@('a002/CHRONO-DELTA-A002','D00E2E20A3EE086752D424AB4C267846C216497FABB42EB7C7C98E3517A62B94'))){$m="$t/$($x[0])-MANIFEST.sha256";if($x[0] -eq 'a003/MANIFEST'){$m="$t/a003/MANIFEST.sha256"};if((Get-FileHash $m).Hash -ne $x[1]){throw $m};foreach($line in Get-Content $m){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}};(Get-Content $m).Count}; $b=(Get-Content ../bolmo_zf/attempts/a001/BLM-A001-SOURCE-MANIFEST.json -Raw|ConvertFrom-Json).files;foreach($f in $b){if((Get-FileHash $f.path).Hash -ne $f.sha256){throw $f.path}};$b.Count
$a=Get-Content ../attn-law-a001/SOURCE-MANIFEST.json -Raw|ConvertFrom-Json
foreach($f in $a.files){if((Get-FileHash "../attn-law-a001/$($f.rel)").Hash -ne $f.sha256){throw $f.rel}}
$a.files.Count
$bc='C:/orraea-odin-target/bolmo_chrono/MANIFEST.sha256'
if((Get-FileHash $bc).Hash -ne '0D32459B0A44DFA747F36F7BA392A6A17D00C0376F223210FE011B2D0C920988'){throw $bc}
foreach($line in Get-Content $bc){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}}
(Get-Content $bc).Count
$o='C:/orraea-odin-target/temporal-reader-a001'
$m=[IO.Path]::GetFullPath("$o/MANIFEST.sha256")
Get-ChildItem $PSScriptRoot,$o -Recurse -File | Where-Object FullName -ne $m | Sort-Object FullName | ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.FullName)"} | Set-Content $m
foreach($line in Get-Content $m){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}}
(Get-Content $m).Count
(Get-FileHash $m).Hash
}finally{Pop-Location}
