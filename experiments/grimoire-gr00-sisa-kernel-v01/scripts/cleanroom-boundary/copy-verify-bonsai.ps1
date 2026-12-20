# Copy and verify the Ternary Bonsai 2 27B PTQ1_0 pack and its Prism llama.cpp runtime into the
# clean-room sandbox, so the sandbox has no runtime dependency on another project's folders.
#
# The LoRA adapter in the source folder is NOT copied. The Swift PQ2_0 pack is NOT copied.
# Every copied file is hashed at source and destination, and the destination must equal the source.
# The pack and the server executable must also match the hashes recorded by the qualification.
#
# Usage:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File copy-verify-bonsai.ps1 [-Sandbox <dir>] [-Receipt <path>]
param(
  [string]$Sandbox = (Join-Path $env:USERPROFILE 'cleanroom-gr00\model-runtime'),
  [string]$Receipt = (Join-Path $PSScriptRoot '..\..\receipts\GR00-BONSAI-COPY-VERIFY-V02.json')
)
$ErrorActionPreference = 'Stop'

$rtSrc = 'D:\phoenix-runtimes\prism-llama.cpp\prism-b10685-7dffb15\win-cuda-12.4\runtime'
$packSrc = 'D:\phoenix-models\candidates\ternary-bonsai-2-27b\6ed5e12bf84b7a63069882c91dd9e9218647d17b\Ternary-Bonsai-2-27B-PTQ1_0.gguf'
# Publisher LFS hash for revision 6ed5e12bf84b7a63069882c91dd9e9218647d17b (Hugging Face X-Linked-ETag).
# The qualification record drops the last character (63 hex characters); see receipt.
$expectPackSha = '53107f530aa52eb00912263ab1ee29bd199261c87cd7b4ad4ca1318c1fe33ee3'
$expectPackBytes = 5946648928
$expectExe = 'e0ea4fd53e6f0c741cbd28093b427f333ada0eb03b83073e1f99c483793ea976'

$rtDst = Join-Path $Sandbox 'runtime'
$packDst = Join-Path $Sandbox 'model\Ternary-Bonsai-2-27B-PTQ1_0.gguf'
New-Item -ItemType Directory -Force -Path $rtDst, (Split-Path $packDst) | Out-Null

$pairs = @()
Get-ChildItem $rtSrc -Recurse -File | ForEach-Object {
  $rel = $_.FullName.Substring($rtSrc.Length).TrimStart('\')
  $pairs += , @($_.FullName, (Join-Path $rtDst $rel), $rel)
}
$pairs += , @($packSrc, $packDst, 'model/Ternary-Bonsai-2-27B-PTQ1_0.gguf')

$rows = @()
foreach ($p in $pairs) {
  $src = $p[0]; $dst = $p[1]; $rel = $p[2]
  New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
  if (-not (Test-Path $dst) -or (Get-Item $dst).Length -ne (Get-Item $src).Length) {
    Copy-Item $src $dst -Force
  }
  $hs = (Get-FileHash $src -Algorithm SHA256).Hash.ToLower()
  $hd = (Get-FileHash $dst -Algorithm SHA256).Hash.ToLower()
  $rows += [pscustomobject]@{ file = $rel; bytes = (Get-Item $dst).Length; sha256_source = $hs; sha256_copy = $hd; equal = ($hs -eq $hd) }
  "{0} equal={1}" -f $rel, ($hs -eq $hd)
}

$packRow = $rows | Where-Object { $_.file -like 'model/*' }
$exeRow = $rows | Where-Object { $_.file -eq 'llama-server.exe' }
$checks = [ordered]@{
  all_files_equal = (@($rows | Where-Object { -not $_.equal }).Count -eq 0)
  pack_sha256_matches_publisher_lfs_hash = ($packRow.sha256_copy -eq $expectPackSha)
  pack_size_matches_documented = ($packRow.bytes -eq $expectPackBytes)
  server_matches_recorded_hash = ($exeRow.sha256_copy -eq $expectExe)
  file_count = $rows.Count
}
$checks.GetEnumerator() | ForEach-Object { "{0}={1}" -f $_.Key, $_.Value }

$receiptObj = [ordered]@{
  schema = 'grimoire.gr00.cleanroom.bonsai-copy-verify.v02'
  date = '2026-12-07'
  authorization = 'Owner: "Yes, copy and verify" (cross-project runtime dependency is removed by copying into the sandbox).'
  model = 'prism-ml/Ternary-Bonsai-2-27B-gguf, revision 6ed5e12bf84b7a63069882c91dd9e9218647d17b, file Ternary-Bonsai-2-27B-PTQ1_0.gguf'
  runtime = 'Prism llama.cpp prism-b10685-7dffb15, win-cuda-12.4 runtime folder'
  excluded = @('bonsai-abliterate-lora.gguf (refusal-removal adapter, not used)', 'Swift-Bonsai-2-PQ2_0.gguf (unprobed, not used)')
  destination = '%USERPROFILE%\cleanroom-gr00\model-runtime'
  source_locations_are_not_copied_into_repo = $true
  checks = $checks
  files = $rows
  status = $(if ($checks.all_files_equal -and $checks.pack_sha256_matches_publisher_lfs_hash -and $checks.pack_size_matches_documented -and $checks.server_matches_recorded_hash) { 'COPY VERIFIED; PACK IDENTITY CONFIRMED against publisher LFS hash' } else { 'VERIFICATION FAILED' })
}
$receiptObj | ConvertTo-Json -Depth 6 | Set-Content -Path $Receipt -Encoding utf8
"receipt=$Receipt"
"status=$($receiptObj.status)"
