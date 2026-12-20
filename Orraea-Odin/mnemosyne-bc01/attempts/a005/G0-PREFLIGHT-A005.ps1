param([string]$WorkspaceRoot = 'C:\code land\clean-rust')
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath $WorkspaceRoot).Path
$pkg = Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$out = Join-Path $pkg 'attempts\a005'
$receiptPath = Join-Path $out 'G0-PREFLIGHT.json'
$sidecarPath = "$receiptPath.sha256"

function Get-Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Resolve-Row([string]$Path) {
    if ($Path.StartsWith('G:/')) { return $Path.Replace('/', '\') }
    if ($Path.StartsWith('C:/')) { return $Path.Replace('/', '\') }
    return Join-Path $repo ($Path.Replace('/', '\'))
}
function Verify-Rows([object[]]$Rows, [string]$Label) {
    $verified = [System.Collections.Generic.List[object]]::new()
    foreach ($row in $Rows) {
        $path = Resolve-Row ([string]$row.path)
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "$Label missing: $($row.path)" }
        $item = Get-Item -LiteralPath $path
        $sha = Get-Sha $path
        if ($item.Length -ne [long]$row.bytes -or $sha -ne [string]$row.sha256) { throw "$Label mismatch: $($row.path)" }
        $verified.Add([ordered]@{path=[string]$row.path;bytes=[long]$item.Length;sha256=$sha})
    }
    return ,$verified.ToArray()
}
function Verify-Manifest([string]$Path, [string]$Expected, [string]$Label) {
    if ((Get-Sha $Path) -ne $Expected) { throw "$Label manifest digest mismatch" }
    $m = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $rows = @($m.artifacts)
    if ($m.source_files) { $rows = @($m.source_files) + @($m.execution_log) }
    return Verify-Rows $rows $Label
}
if (Test-Path -LiteralPath $receiptPath) { throw 'A005 G0 receipt already exists; refusing overwrite' }

$sets = [ordered]@{}
$a007Path = Join-Path $repo 'Orraea-Odin\cbwa-v2\CBWA-V2.5-A007-SOURCE-MANIFEST.json'
$sets.a007 = Verify-Manifest $a007Path '25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d' 'a007'
$a001 = Join-Path $pkg 'attempts\a001\A001-ARTIFACT-MANIFEST.json'
$a002 = Join-Path $pkg 'attempts\a002\A002-ARTIFACT-MANIFEST-REVISION-03.json'
$a003 = Join-Path $pkg 'attempts\a003\revision02\A003-R02-ARTIFACT-MANIFEST.json'
$a004 = Join-Path $pkg 'attempts\a004\A004-ARTIFACT-MANIFEST.json'
$sets.a001 = Verify-Manifest $a001 '66dc811c5a2d4a3a9507f30771d5053c5aeeb1741fb69d5fe131b7678bc5dc91' 'a001'
$sets.a002 = Verify-Manifest $a002 '9a252b605227658ef8b4cc1b68c7c9031ac5fc17fae3fcd80b5285e1e5d0f1c8' 'a002-r03'
$sets.a003 = Verify-Manifest $a003 'f1df4f6c3db0a83e5b9761772c2489b0ead731f828fe366ec0061c4a45464c78' 'a003-r02'
$sets.a004_artifacts = Verify-Manifest $a004 'e72381db4a7262dbd1033e91982ba8c8942cdcc79f3348265037aabbb9da388b' 'a004-artifacts'
$a004Source = Join-Path $pkg 'attempts\a004\A004-SOURCE-MANIFEST.json'
if ((Get-Sha $a004Source) -ne 'dd2f8a0249f7f87bc68d0347d7bec25cb737445c1dfe5e821199a60e8e197b18') { throw 'a004 source manifest digest mismatch' }
$sets.a004_sources = Verify-Rows @((Get-Content $a004Source -Raw | ConvertFrom-Json).source_files) 'a004-sources'
if ((Get-Sha (Join-Path $pkg 'attempts\a004\A004-RECEIPT.json')) -ne 'd09543f52e0cc011418a8fdff93470c92d42558e6b4a38c7f4ddf526d11aada2') { throw 'a004 receipt digest mismatch' }
$sets.a004_receipt = @([ordered]@{path='Orraea-Odin/mnemosyne-bc01/attempts/a004/A004-RECEIPT.json';bytes=(Get-Item (Join-Path $pkg 'attempts\a004\A004-RECEIPT.json')).Length;sha256=Get-Sha (Join-Path $pkg 'attempts\a004\A004-RECEIPT.json')})
$sets.prior_executables = @()
foreach ($mPath in @($a001,$a002,$a003,$a004)) {
    $doc = Get-Content -LiteralPath $mPath -Raw | ConvertFrom-Json
    $rows = @($doc.artifacts | Where-Object { $_.path -like 'G:/mnemosyne-bc01-target/*.exe' })
    $sets.prior_executables += @(Verify-Rows $rows 'prior-executables')
}
$a009Receipt = Get-Content (Join-Path $pkg 'attempts\a004\A004-RECEIPT.json') -Raw | ConvertFrom-Json
$sets.a009 = Verify-Rows @($a009Receipt.custody.verified_a009) 'a009'
$summary = [ordered]@{
    schema='mnemosyne-bc01-a005-g0-preflight-v1';attempt='mnemosyne-bc01-a005';authority='proposed';scientific_qualification='HOLD';status='passed'
    pins=[ordered]@{a007='25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d';a004_receipt='d09543f52e0cc011418a8fdff93470c92d42558e6b4a38c7f4ddf526d11aada2';a004_artifacts='e72381db4a7262dbd1033e91982ba8c8942cdcc79f3348265037aabbb9da388b';a004_sources='dd2f8a0249f7f87bc68d0347d7bec25cb737445c1dfe5e821199a60e8e197b18'}
    verified_counts=[ordered]@{a007=$sets.a007.Count;a001=$sets.a001.Count;a002_r03=$sets.a002.Count;a003_r02=$sets.a003.Count;a004_artifacts=$sets.a004_artifacts.Count;a004_sources=$sets.a004_sources.Count;prior_executables=$sets.prior_executables.Count;a009=$sets.a009.Count}
    verified_sets=$sets
}
[IO.File]::WriteAllText($receiptPath,(($summary|ConvertTo-Json -Depth 12 -Compress)+"`n"),[Text.UTF8Encoding]::new($false))
$hash=Get-Sha $receiptPath
[IO.File]::WriteAllText($sidecarPath,"$hash  G0-PREFLIGHT.json`n",[Text.UTF8Encoding]::new($false))
Write-Output "A005 G0 passed; a007=$($sets.a007.Count), a001=$($sets.a001.Count), a002=$($sets.a002.Count), a003=$($sets.a003.Count), a004 artifacts=$($sets.a004_artifacts.Count), sources=$($sets.a004_sources.Count), prior executables=$($sets.prior_executables.Count), a009=$($sets.a009.Count); sha256=$hash"
