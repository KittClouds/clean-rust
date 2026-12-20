param([string]$WorkspaceRoot='C:\code land\clean-rust')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path -LiteralPath $WorkspaceRoot).Path
$attempt=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01\attempts\a007'
$prior=Join-Path $repo 'Orraea-Odin\mnemosyne-bc01\attempts\a006'
New-Item -ItemType Directory -Force -Path $attempt | Out-Null
$out=Join-Path $attempt 'G0-PREFLIGHT.json'
if((Test-Path -LiteralPath $out -PathType Leaf) -or (Test-Path -LiteralPath "$out.sha256" -PathType Leaf)) { throw 'A007 G0 is append-only and already exists' }
function Sha([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Resolve-PathValue([string]$Path){$p=$Path.Replace('/','\');if($p -match '^[A-Za-z]:\\'){return $p};return Join-Path $repo $p}
$g0Path=Join-Path $prior 'G0-PREFLIGHT.json'
$receiptPath=Join-Path $prior 'A006-RECEIPT.json'
$sourcePath=Join-Path $prior 'A006-SOURCE-MANIFEST.json'
$artifactPath=Join-Path $prior 'A006-ARTIFACT-MANIFEST.json'
if((Sha $g0Path) -ne 'fa491309ca3bb778c7d50b51c5312df825008da454320115f71494ebf423e61f'){throw 'Frozen a006 G0 preflight identity changed'}
if((Sha $receiptPath) -ne '0b1837fec0051519b99f35386614b795520c89cd6d46552efcede1bd54f666a9'){throw 'Frozen a006 receipt identity changed'}
if((Sha $sourcePath) -ne '19b8c982918e4a7d5844787c4f3edbcfcefc1d1ddb1d4d106e7f5a53a43379e6'){throw 'Frozen a006 source manifest identity changed'}
if((Sha $artifactPath) -ne '13adcda1e950d6097bc4968ffb898fbdc7742e6852bb0f44e4bd3e13a1f9f576'){throw 'Frozen a006 artifact manifest identity changed'}
$old=Get-Content -LiteralPath $g0Path -Raw | ConvertFrom-Json
$a006=Get-Content -LiteralPath $artifactPath -Raw | ConvertFrom-Json
$map=[System.Collections.Generic.SortedDictionary[string,object]]::new([StringComparer]::OrdinalIgnoreCase)
function Add-Row($Row,[string]$Group){
    $path=[string]$Row.path
    $full=Resolve-PathValue $path
    if(-not(Test-Path -LiteralPath $full -PathType Leaf)){throw "Frozen artifact missing: $path"}
    $item=Get-Item -LiteralPath $full
    $hash=Sha $full
    if($item.Length -ne [long]$Row.bytes -or $hash -ne [string]$Row.sha256){throw "Frozen artifact mismatch: $path"}
    $key=$path.Replace('\','/')
    if($map.ContainsKey($full)){
        $existing=$map[$full]
        if($existing.sha256 -ne $hash -or $existing.bytes -ne [long]$item.Length){throw "Conflicting frozen identity: $path"}
    } else {
        $map.Add($full,[ordered]@{path=$key;bytes=[long]$item.Length;sha256=$hash;group=$Group})
    }
}
foreach($row in $old.frozen_sets){Add-Row $row 'a001-a005-and-a007-inherited'}
foreach($row in $a006.artifacts){Add-Row $row 'a006-artifacts-and-binaries'}
foreach($path in @($g0Path,"$g0Path.sha256")){
    $item=Get-Item -LiteralPath $path
    $key=$path.Replace('\','/')
    $map[$path]=[ordered]@{path=$key;bytes=[long]$item.Length;sha256=(Sha $path);group='a006-preflight-record'}
}
if($map.Count -lt 230){throw "Expected at least 230 inherited files, found $($map.Count)"}
foreach($name in @('mnemosyne_bc01_a007_test.exe','mnemosyne_bc01_a007_bench.exe')){if(Test-Path -LiteralPath "G:\mnemosyne-bc01-target\$name"){throw "A007 output must be append-only; target already exists: $name"}}
$doc=[ordered]@{
    schema='mnemosyne-bc01-a007-g0-preflight-v1'
    campaign='ginger-kitsune-odin-lab-v01'
    attempt='mnemosyne-bc01-a007'
    authority='proposed'
    scientific_qualification='HOLD'
    status='passed'
    published_owner_go=[ordered]@{local_id='owner-go-mnemosyne-bc01-a007-demand-paged-v2-cold-h-and-unbuffered-io-v01';revision_id='r-orraenix-713e422404a8eb0942f140c2ac43808465a881d64ae84a605b82ce3ac86d6293';commit_id='c-orraenix-713e422404a8eb0942f140c2ac43808465a881d64ae84a605b82ce3ac86d6293';payload_sha256='a23f1e1c0ff8c40da385caa7289e8fa395606fbfd45ad19dc0b288f2f7765812'}
    frozen_a006=[ordered]@{g0_rows=[int]$old.verified_file_rows;receipt_sha256=(Sha $receiptPath);source_manifest_sha256=(Sha $sourcePath);artifact_manifest_sha256=(Sha $artifactPath)}
    verified_file_rows=$map.Count
    frozen_sets=@($map.Values)
}
$json=($doc|ConvertTo-Json -Depth 12 -Compress)+"`n"
[IO.File]::WriteAllText($out,$json,[Text.UTF8Encoding]::new($false))
$hash=Sha $out
[IO.File]::WriteAllText("$out.sha256","$hash  G0-PREFLIGHT.json`n",[Text.UTF8Encoding]::new($false))
Write-Output "A007 G0 preflight passed: $($map.Count) frozen file identities; receipt sha256=$hash"
