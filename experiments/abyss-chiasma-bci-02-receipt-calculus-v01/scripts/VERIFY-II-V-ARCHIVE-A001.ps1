$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
Add-Type -AssemblyName System.IO.Compression.FileSystem
$workspace='C:\code land\clean-rust\experiments\abyss-chiasma-bci-02-receipt-calculus-v01'
$archive='D:\1Download\CHIASMA-BCI02-passes-II-V-replay-v01.zip'
$folder='D:\1Download\CHIASMA-BCI02-passes-II-V-replay-v01'
$copy=Join-Path $workspace 'sources\original\CHIASMA-BCI02-passes-II-V-replay-v01.zip'
$expectedSha='47f3d5250a847a14c27b182202920ba18136dbd6892dd28a258dad140db004fb'
$expectedBytes=20405
foreach($p in @($archive,$copy)){
 if((Get-Item $p).Length -ne $expectedBytes -or (Get-FileHash $p -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedSha){throw "Archive identity mismatch: $p"}
}
$zip=[IO.Compression.ZipFile]::OpenRead($archive)
try{
 $zipEntries=@($zip.Entries)
 $names=@($zipEntries|ForEach-Object FullName)
 if($names.Count -ne 11 -or @($names|Select-Object -Unique).Count -ne 11){throw 'Archive member count or uniqueness mismatch.'}
 foreach($name in $names){if([IO.Path]::IsPathRooted($name) -or $name.Contains('..') -or $name.Contains('/') -or $name.Contains('\')){throw "Unsafe member name: $name"}}
 $dict=@{};foreach($e in $zipEntries){$dict[$e.FullName]=$e}
 if(-not $dict.ContainsKey('MANIFEST.json')){throw 'Manifest missing from archive.'}
 $ms=$dict['MANIFEST.json'].Open();$reader=[IO.StreamReader]::new($ms,[Text.Encoding]::UTF8);try{$manifest=$reader.ReadToEnd()|ConvertFrom-Json}finally{$reader.Dispose()}
 $manifestBytes=$dict['MANIFEST.json'].Length
 $manifestSha=(Get-FileHash (Join-Path (Join-Path $workspace 'replay\II-V-REPLAY-A003\frozen-extraction') 'MANIFEST.json') -Algorithm SHA256).Hash.ToLowerInvariant()
 if(@($manifest.files).Count -ne 10 -or $manifestBytes -ne 2090 -or $manifestSha -ne 'bf6223c60086b2f832f64de7f5f4778bf7ed0d9e6b8750dca068fd9e7fea8bd3'){throw 'Pinned manifest identity mismatch.'}
 $checks=@()
 foreach($item in $manifest.files){
  $e=$dict[[string]$item.name]
  if($null -eq $e){throw "Archive member absent: $($item.name)"}
  $stream=$e.Open();$memory=[IO.MemoryStream]::new();try{$stream.CopyTo($memory);$bytes=$memory.ToArray()}finally{$stream.Dispose();$memory.Dispose()}
  $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant()
  $local=Join-Path $folder $item.name
  $localHash=(Get-FileHash $local -Algorithm SHA256).Hash.ToLowerInvariant()
  if($e.Length -ne [long]$item.bytes -or $hash -ne [string]$item.sha256 -or (Get-Item $local).Length -ne [long]$item.bytes -or $localHash -ne [string]$item.sha256){throw "Member hash/length mismatch: $($item.name)"}
  $checks += [pscustomobject]@{name=$item.name;bytes=[long]$item.bytes;sha256=$hash;archive_match=$true;transferred_folder_match=$true}
 }
 $expected=@(@($manifest.files|ForEach-Object name)+'MANIFEST.json'|Sort-Object)
 $actual=@($names|Sort-Object)
 if(@(Compare-Object $expected $actual).Count -ne 0){throw 'Archive member identity set mismatch.'}
 $report=[ordered]@{schema='CHIASMA_BCI02_PASS_II_V_ARCHIVE_VERIFICATION_V01';status='PASS_EXACT_ARCHIVE_AND_ALL_MEMBERS';archive_path=$archive;archive_bytes=$expectedBytes;archive_sha256=$expectedSha;workspace_archive_copy=$copy;manifest_member_count=10;manifest_bytes=$manifestBytes;manifest_sha256=$manifestSha;archive_member_count=$names.Count;member_identity_set_exact=$true;members=$checks;transfer_folder_path=$folder;verification_timing='Reverified directly from immutable ZIP before further replay; extracted copy separately matched.';timestamp_utc=[DateTime]::UtcNow.ToString('o')}
}finally{$zip.Dispose()}
$outPath=Join-Path $workspace 'results\BCI02-II-V-ARCHIVE-VERIFICATION-A001.json'
if(Test-Path $outPath){throw 'Refusing to overwrite archive verification.'}
[IO.File]::WriteAllText($outPath,(($report|ConvertTo-Json -Depth 12)+[Environment]::NewLine),[Text.UTF8Encoding]::new($false))
$report|Select-Object schema,status,archive_bytes,archive_sha256,manifest_member_count,manifest_bytes,manifest_sha256,archive_member_count,member_identity_set_exact,verification_timing,timestamp_utc|ConvertTo-Json -Depth 5