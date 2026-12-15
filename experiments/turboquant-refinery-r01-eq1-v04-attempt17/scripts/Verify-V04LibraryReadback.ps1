param(
    [Parameter(Mandatory=$true)][string]$ReadbackPath,
    [Parameter(Mandatory=$true)][string]$OperationArtifactsJson,
    [Parameter(Mandatory=$true)][string]$ManifestPath,
    [Parameter(Mandatory=$true)][string]$OutputPath
)

$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest

function Get-Sha256([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Write-NewJson([string]$Path,$Value){
    if(Test-Path -LiteralPath $Path){throw "Refusing to overwrite Library readback receipt: $Path"}
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Value -Depth 32)+"`n")
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}

$readbackFull=[IO.Path]::GetFullPath($ReadbackPath)
$manifestFull=[IO.Path]::GetFullPath($ManifestPath)
$manifest=Get-Content -LiteralPath $manifestFull -Raw|ConvertFrom-Json -AsHashtable
$readbackText=Get-Content -LiteralPath $readbackFull -Raw
$readback=$readbackText|ConvertFrom-Json -AsHashtable
$operationPaths=@(ConvertFrom-Json -InputObject $OperationArtifactsJson)
$experimentRoot=Split-Path -Parent (Split-Path -Parent $manifestFull)
$operationEvidence=[System.Collections.Generic.List[object]]::new()
$operationReceiptsPassed=$true
foreach($operationPath in $operationPaths){
    $full=[IO.Path]::GetFullPath([string]$operationPath)
    if(!$full.StartsWith($experimentRoot+'\',[StringComparison]::OrdinalIgnoreCase)){throw "Library operation evidence escapes the experiment root: $full"}
    if(!(Test-Path -LiteralPath $full -PathType Leaf)){throw "Library operation evidence is absent: $full"}
    $item=Get-Item -LiteralPath $full
    $operationEvidence.Add([ordered]@{path=[IO.Path]::GetRelativePath($experimentRoot,$full).Replace('\','/');bytes=[int64]$item.Length;sha256=(Get-Sha256 $full)})
    if($full -match '\\evidence\\receipts\\library-(manifest|register|readback)-v04\.json$'){
        $commandReceipt=Get-Content -LiteralPath $full -Raw|ConvertFrom-Json -AsHashtable
        if([string]$commandReceipt.status -cne 'PASS'){$operationReceiptsPassed=$false}
    }
}
$expectedRunKey="research:run:$($manifest.campaign):$($manifest.run_slug)"
$identityMatches=([string]$readback.run.key -ceq $expectedRunKey -and [string]$readback.run.metadata.campaign -ceq [string]$manifest.campaign -and [string]$readback.run.metadata.run_slug -ceq [string]$manifest.run_slug -and [string]$readback.run.metadata.status -ceq [string]$manifest.status)
$expectedArtifacts=@($manifest.artifacts)
$observedArtifacts=@($readback.artifacts)
$mismatches=[System.Collections.Generic.List[object]]::new()
$seenLabels=[System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
$manifestDirectory=Split-Path -Parent $manifestFull
foreach($expected in $expectedArtifacts){
    $label=[string]$expected.label
    if(!$seenLabels.Add($label)){$mismatches.Add([ordered]@{label=$label;reason='duplicate manifest label'});continue}
    $localPath=[IO.Path]::GetFullPath((Join-Path $manifestDirectory ([string]$expected.path)))
    if(!(Test-Path -LiteralPath $localPath -PathType Leaf)){$mismatches.Add([ordered]@{label=$label;reason='local artifact absent'});continue}
    $localItem=Get-Item -LiteralPath $localPath
    $localHash=Get-Sha256 $localPath
    $matches=@($observedArtifacts|Where-Object{[string]$_.label -ceq $label})
    if($matches.Count -ne 1){$mismatches.Add([ordered]@{label=$label;reason='readback label missing or duplicated';observed_matches=$matches.Count});continue}
    if([int64]$matches[0].bytes -ne [int64]$localItem.Length -or [string]$matches[0].sha256 -cne $localHash){
        $mismatches.Add([ordered]@{label=$label;reason='readback size/hash mismatch';local_bytes=[int64]$localItem.Length;readback_bytes=[int64]$matches[0].bytes;local_sha256=$localHash;readback_sha256=[string]$matches[0].sha256})
    }
}
if($observedArtifacts.Count -ne $expectedArtifacts.Count){$mismatches.Add([ordered]@{reason='artifact count mismatch';expected=$expectedArtifacts.Count;observed=$observedArtifacts.Count})}
$status=if($identityMatches -and $operationReceiptsPassed -and $mismatches.Count -eq 0){'READBACK_VERIFIED'}else{'READBACK_MISMATCH'}
$result=[ordered]@{
    schema='tq-eq1-library-readback-verification/v1';identity='tq-r01-eq1-v04-library-readback-verification';status=$status
    expected_run_key=$expectedRunKey;observed_run_key=[string]$readback.run.key;expected_run_status=[string]$manifest.status;observed_run_status=[string]$readback.run.metadata.status
    identity_matches=$identityMatches;operation_receipts_passed=$operationReceiptsPassed;expected_artifact_count=$expectedArtifacts.Count;observed_artifact_count=$observedArtifacts.Count
    readback_stdout=[ordered]@{path=[IO.Path]::GetRelativePath($experimentRoot,$readbackFull).Replace('\','/');bytes=[int64](Get-Item $readbackFull).Length;sha256=(Get-Sha256 $readbackFull)}
    operation_evidence=@($operationEvidence.ToArray());manifest_sha256=(Get-Sha256 $manifestFull);mismatches=@($mismatches.ToArray());verified_utc=[DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
}
Write-NewJson ([IO.Path]::GetFullPath($OutputPath)) $result
Write-Output (ConvertTo-Json -InputObject ([ordered]@{status=$status;run_key=$expectedRunKey;artifacts=$expectedArtifacts.Count;output=$OutputPath}) -Compress)
if($status -cne 'READBACK_VERIFIED'){exit 125}
