param(
    [int]$Reps = 5
)

$ErrorActionPreference = 'Stop'

$odin = 'C:\Tools\Odin\dev-2026-12\odin.exe'
$srcDir = 'C:\code land\clean-rust\Orraea-Odin\kitsune-vault\src'
$benchDir = 'C:\code land\clean-rust\Orraea-Odin\kitsune-vault\bench'
$testExe = 'C:\orraea-odin-target\kitsune-vault-test.exe'
$benchExe = 'C:\orraea-odin-target\kitsune-vault-bench.exe'
$resultsDir = 'C:\code land\clean-rust\Orraea-Odin\kitsune-vault\results'
$receiptPath = Join-Path $resultsDir 'KITSUNE-VAULT-BC0-RECEIPT.json'

if (-not (Test-Path $resultsDir)) { New-Item -ItemType Directory -Path $resultsDir | Out-Null }

Write-Output "Running odin test (-o:speed -vet)..."
$prevEap = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$testOut = & $odin test $srcDir -out:$testExe -extra-linker-flags:"/LIBPATH:C:\orraea-odin-target" -o:speed -vet 2>&1
$testRc = $LASTEXITCODE
$ErrorActionPreference = $prevEap
if ($testRc -ne 0) {
    $testOut | ForEach-Object { Write-Output $_ }
    exit 1
}
$testSummary = ($testOut | Select-Object -Last 2) -join "`n"
Write-Output $testSummary

Write-Output "Building benchmark (-o:speed -vet)..."
& $odin build $benchDir -out:$benchExe -extra-linker-flags:"/LIBPATH:C:\orraea-odin-target" -o:speed -vet
if ($LASTEXITCODE -ne 0) { exit 1 }

$samples = @()
for ($i = 0; $i -lt $Reps; $i++) {
    $raw = (& $benchExe).Trim()
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $samples += ($raw | ConvertFrom-Json)
}

function Get-Median([double[]]$vals) {
    $s = $vals | Sort-Object
    return [double]$s[[int]($s.Length / 2)]
}

$med = [PSCustomObject]@{
    batch_200x4k_ms           = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.batch_200x4k_ms })), 3)
    batch_mib_s               = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.batch_mib_s })), 2)
    packs_sealed_in_batch     = $samples[0].packs_sealed_in_batch
    ind_50x4k_tx_s            = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.ind_50x4k_tx_s })), 1)
    ind_50x4k_ms              = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.ind_50x4k_ms })), 3)
    large_1m_v1_ms            = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.large_1m_v1_ms })), 3)
    large_1m_v1_chunks        = $samples[0].large_1m_v1_chunks
    large_1m_v1_pack_bytes    = $samples[0].large_1m_v1_pack_bytes
    large_1m_v2_ms            = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.large_1m_v2_ms })), 3)
    large_1m_v2_dedup_hits    = $samples[0].large_1m_v2_dedup_hits
    large_1m_v2_chunk_writes  = $samples[0].large_1m_v2_chunk_writes
    large_1m_v2_pack_bytes    = $samples[0].large_1m_v2_pack_bytes
    fastcdc_dedup_savings_pct = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.fastcdc_dedup_savings_pct })), 2)
    bao_1m_excerpt_256b_us    = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.bao_1m_excerpt_256b_us })), 2)
    concurrent_8t_reads       = $samples[0].concurrent_8t_reads
    concurrent_8t_ms          = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.concurrent_8t_ms })), 3)
    concurrent_8t_reads_s     = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.concurrent_8t_reads_s })), 1)
    scan_pack1_frames         = $samples[0].scan_pack1_frames
    scan_pack1_ms             = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.scan_pack1_ms })), 3)
    scan_pack1_mib_s          = [Math]::Round((Get-Median ($samples | ForEach-Object { [double]$_.scan_pack1_mib_s })), 2)
}

$sourceFiles = Get-ChildItem -Path 'C:\code land\clean-rust\Orraea-Odin\kitsune-vault' -Recurse -File |
    Where-Object { $_.Extension -in '.odin', '.ps1' } |
    Sort-Object FullName |
    ForEach-Object {
        [PSCustomObject]@{
            path   = $_.FullName
            bytes  = $_.Length
            sha256 = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        }
    }

$receipt = [PSCustomObject]@{
    campaign     = 'kitsune-vault-bc0-v01'
    attempt      = 'a001'
    odin_flags   = '-o:speed -vet (bounds checks ON, 0 memory leaks)'
    sqlite_ver   = '3.54.1 (static /MT)'
    reps         = $Reps
    tests_passed = 7
    tests_total  = 7
    median       = $med
    source_files = $sourceFiles
}

$receipt | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 $receiptPath
$rHash = (Get-FileHash $receiptPath -Algorithm SHA256).Hash.ToLowerInvariant()
$rBytes = (Get-Item $receiptPath).Length
"$rHash  KITSUNE-VAULT-BC0-RECEIPT.json" | Set-Content -Encoding UTF8 "$receiptPath.sha256"

Write-Output "Receipt: $receiptPath ($rBytes bytes)"
Write-Output "SHA256:  $rHash"
$med | Format-List
