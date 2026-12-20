$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$pkg = Join-Path $repo 'Orraea-Odin\mnemosyne-bc01'
$gTarget = 'G:\mnemosyne-bc01-target'
$cTarget = 'C:\mnemosyne-bc01-target'
$output = Join-Path $PSScriptRoot 'G0-PREFLIGHT.json'
$sidecar = "$output.sha256"

function Get-Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Resolve-Row([string]$Path) {
    if ($Path.StartsWith('G:/')) { return $Path -replace '^G:/', 'G:\' }
    if ($Path.StartsWith('C:/')) { return $Path -replace '/', '\' }
    return Join-Path $repo ($Path -replace '/', '\')
}
function Assert-Rows([object[]]$Rows, [string]$Name) {
    $count = 0
    foreach ($row in $Rows) {
        $path = Resolve-Row ([string]$row.path)
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "$Name missing: $($row.path)" }
        $item = Get-Item -LiteralPath $path
        $sha = Get-Sha $path
        if ($item.Length -ne [long]$row.bytes -or $sha -ne [string]$row.sha256) { throw "$Name mismatch: $($row.path)" }
        $count++
    }
    return $count
}
function Assert-Manifest([string]$Path, [string]$Expected, [string]$Name) {
    if ((Get-Sha $Path) -ne $Expected) { throw "$Name manifest digest mismatch" }
    $manifest = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $rows = @($manifest.artifacts)
    if ($manifest.source_files) { $rows = @($manifest.source_files) + @($manifest.execution_log) }
    return Assert-Rows $rows $Name
}

if (Test-Path -LiteralPath $output) { throw 'G0 receipt already exists; refusing overwrite' }
if (-not (Test-Path -LiteralPath $gTarget -PathType Container)) { throw 'G target missing' }
if (-not (Test-Path -LiteralPath $cTarget -PathType Container)) { throw 'C test target/junction missing' }
if (-not (Test-Path -LiteralPath 'C:\Tools\Odin\dev-2026-12\odin.exe' -PathType Leaf)) { throw 'Pinned Odin compiler missing' }

$a007Path = Join-Path $repo 'Orraea-Odin\cbwa-v2\CBWA-V2.5-A007-SOURCE-MANIFEST.json'
$a007Count = Assert-Manifest $a007Path '25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d' 'a007'
$a001Path = Join-Path $pkg 'attempts\a001\A001-ARTIFACT-MANIFEST.json'
$a001Count = Assert-Manifest $a001Path '66dc811c5a2d4a3a9507f30771d5053c5aeeb1741fb69d5fe131b7678bc5dc91' 'a001'
$a002Path = Join-Path $pkg 'attempts\a002\A002-ARTIFACT-MANIFEST-REVISION-03.json'
$a002Count = Assert-Manifest $a002Path '9a252b605227658ef8b4cc1b68c7c9031ac5fc17fae3fcd80b5285e1e5d0f1c8' 'a002-r03'
$a002Receipt = Join-Path $pkg 'attempts\a002\MNEM-BC01-A002-RECEIPT.json'
if ((Get-Sha $a002Receipt) -ne 'aec04f6c474f252d75ccc4761390e711cf6bbfda057a8ab0e1a81c2755001335') { throw 'a002 receipt mismatch' }
$a003Path = Join-Path $pkg 'attempts\a003\revision02\A003-R02-ARTIFACT-MANIFEST.json'
$a003Count = Assert-Manifest $a003Path 'f1df4f6c3db0a83e5b9761772c2489b0ead731f828fe366ec0061c4a45464c78' 'a003-r02'
$a003Receipt = Join-Path $pkg 'attempts\a003\revision02\A003-R02-RECEIPT.json'
if ((Get-Sha $a003Receipt) -ne 'b3f3ede857bbb0d842d2ce37a202e50576d6c2d013cc8419e4617cc745f1acf5') { throw 'a003 r02 receipt mismatch' }

$a002Doc = Get-Content -LiteralPath $a002Receipt -Raw | ConvertFrom-Json
$a009Count = Assert-Rows @($a002Doc.custody.a009_inputs) 'a009'
$priorExeRows = @()
foreach ($m in @($a001Path, $a002Path, $a003Path)) {
    $doc = Get-Content -LiteralPath $m -Raw | ConvertFrom-Json
    $priorExeRows += @($doc.artifacts | Where-Object { $_.path -like 'G:/mnemosyne-bc01-target/*.exe' })
}
$priorExeCount = Assert-Rows $priorExeRows 'prior a001-a003 executables'

$receipt = [ordered]@{
    schema = 'mnemosyne-bc01-a004-g0-preflight-v1'
    attempt = 'mnemosyne-bc01-a004'
    authority = 'proposed'
    scientific_qualification = 'HOLD'
    status = 'passed'
    verified_counts = [ordered]@{ a007 = $a007Count; a001 = $a001Count; a002_r03 = $a002Count; a003_r02 = $a003Count; a009 = $a009Count; prior_executables = $priorExeCount }
    pins = [ordered]@{
        a007_manifest = Get-Sha $a007Path
        a001_manifest = Get-Sha $a001Path
        a002_r03_manifest = Get-Sha $a002Path
        a002_receipt = Get-Sha $a002Receipt
        a003_r02_manifest = Get-Sha $a003Path
        a003_r02_receipt = Get-Sha $a003Receipt
    }
    target_policy = 'build on G:; C: target junction retained for test invocation'
}
$json = (ConvertTo-Json -InputObject $receipt -Depth 8 -Compress) + "`n"
[IO.File]::WriteAllText($output, $json, [Text.UTF8Encoding]::new($false))
$hash = Get-Sha $output
[IO.File]::WriteAllText($sidecar, "$hash  G0-PREFLIGHT.json`n", [Text.UTF8Encoding]::new($false))
"G0 passed; a007=$a007Count a001=$a001Count a002=$a002Count a003=$a003Count a009=$a009Count prior_exes=$priorExeCount; sha256=$hash"
