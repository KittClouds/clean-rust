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
$m="$o/MANIFEST.sha256"
if((Get-FileHash $m).Hash -ne '37F3E151E6745ADC83A295FAF5E9098532A35F011DF2A011BDB2F893FC656997'){throw $m}
foreach($manifest in $m,'C:/orraea-odin-target/credit_law/CREDIT-LAW-A001-MANIFEST.sha256'){
foreach($line in Get-Content $manifest){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}}
(Get-Content $manifest).Count
(Get-FileHash $manifest).Hash
}

if((Get-FileHash C:/orraea-odin-target/credit_law/CREDIT-LAW-A001-MANIFEST.sha256).Hash -ne '85CFA0591A2D296D2436193A9F66E3AD4A40874E189E682C1983076A18594E23'){throw 'credit seal'}
foreach($name in 'reader.odin','bolmo.odin','attention.odin'){
 if((Get-FileHash $name).Hash -ne (Get-FileHash "../temporal-reader-a001/$name").Hash){throw $name}
}
$o='C:/orraea-odin-target/temporal-reader-a002'
$m=[IO.Path]::GetFullPath("$o/MANIFEST.sha256")
if((Get-FileHash $m).Hash -ne 'DB7FA1D9AB90B7BBE88021D3CFE9BC1318F99D0D07B74A22D0518D9042A3DD92'){throw 'A002'}
foreach($manifest in $m,'C:/orraea-odin-target/forage_law/FORAGE-LAW-A001-MANIFEST.sha256','C:/orraea-odin-target/forage_law/v02/FORAGE-LAW-A001-V02-MANIFEST.sha256'){
foreach($line in Get-Content $manifest){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}}
(Get-Content $manifest).Count
(Get-FileHash $manifest).Hash
}
if((Get-FileHash ./diagnose.odin).Hash -ne (Get-FileHash ../temporal-reader-a002/diagnose.odin).Hash){throw 'diagnose'}
$f='C:/orraea-odin-target/forage_law'
if((Get-FileHash "$f/FORAGE-LAW-A001-MANIFEST.sha256").Hash -ne 'B445A27369CC0437C68A359C9520CD4A602873846249B9D4A5D0420B8F8839FB'){throw 'forage'}
if((Get-FileHash "$f/v02/FORAGE-LAW-A001-V02-MANIFEST.sha256").Hash -ne '571CA99B52F6985A48E4ED329D139D752F5B41EC3F61C45BE4C1C197D63F7E9F'){throw 'forage v02'}
$o='C:/orraea-odin-target/temporal-reader-a003'
$m=[IO.Path]::GetFullPath("$o/MANIFEST.sha256")
if(!(Test-Path $m)){
Get-ChildItem $PSScriptRoot,$o -Recurse -File | Sort-Object FullName | ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash)  $($_.FullName)"} | Set-Content $m
}
foreach($line in Get-Content $m){if((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)){throw $line}}
(Get-Content $m).Count
(Get-FileHash $m).Hash
} finally {Pop-Location}
