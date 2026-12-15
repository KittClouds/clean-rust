param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath,
    [Parameter(Mandatory=$true)][string]$FinalizerPath,
    [Parameter(Mandatory=$true)][string]$OutputPath
)

$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest

function Get-Sha256([string]$Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Write-NewJson([string]$Path,$Value){
    if(Test-Path -LiteralPath $Path){throw "Refusing to overwrite Library manifest: $Path"}
    $bytes=[Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json -InputObject $Value -Depth 32)+"`n")
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
}

$freezePath=[IO.Path]::GetFullPath($FreezeManifestPath)
$freeze=Get-Content -LiteralPath $freezePath -Raw|ConvertFrom-Json -AsHashtable
$root=[IO.Path]::GetFullPath([string]$freeze.experiment_root)
$finalizerPath=[IO.Path]::GetFullPath($FinalizerPath)
$finalizer=Get-Content -LiteralPath $finalizerPath -Raw|ConvertFrom-Json -AsHashtable
$artifactPaths=@(
    'evidence/owner-directive-v04.txt','evidence/TQ-EQ1-V04-EXECUTION-CONTRACT.md','evidence/dependency-reconciliation-v04.json',
    'evidence/source-manifest-clean-v04.json','evidence/treatment-manifest-v04.json','evidence/domain-manifest-v04.json','evidence/fixtures-v04.json',
    'evidence/premeasurement-bindings-v04.json','evidence/toolchain-manifest-v04.json','evidence/resource-passport-v04.json',
    'evidence/freeze-a-v04.json','evidence/freeze-a-v04-receipt.json',
    'evidence/freeze-b-v04.json','evidence/freeze-b-v04-receipt.json','evidence/receipts/freeze-b-copy-verification-v04.json',
    'evidence/bin/eq1-runner-v04.exe','evidence/bin/eq1-alloc-v04.exe','evidence/receipts/verification-v04.json',
    'evidence/raw/timing-v04.jsonl','evidence/raw/allocations-v04.jsonl','evidence/raw/lifecycle-v04.jsonl','evidence/raw/phases-v04.jsonl','evidence/raw/memory-v04.json',
    'evidence/execution-finalizer-v04.json','evidence/TQ-EQ1-V04-RECONCILIATION-REPORT.md','evidence/TQ-EQ1-V04-SCIENTIFIC-CLOSEOUT.md'
)
foreach($file in (Get-ChildItem -LiteralPath (Join-Path $root 'evidence\dependencies-v04') -Recurse -File|Sort-Object FullName)){
    $artifactPaths += [IO.Path]::GetRelativePath($root,$file.FullName).Replace('\','/')
}
foreach($file in (Get-ChildItem -LiteralPath (Join-Path $root 'evidence\guard-synthetic') -Recurse -File|Sort-Object FullName)){
    $artifactPaths += [IO.Path]::GetRelativePath($root,$file.FullName).Replace('\','/')
}
$seenArtifactPaths=[System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach($command in $freeze.execution.commands){
    if([string]$command.command_id -ceq 'library-manifest-v04'){break}
    foreach($relative in @($command.stdout_path,$command.stderr_path,$command.command_receipt_path)){
        $path=Join-Path $root ([string]$relative).Replace('/',[IO.Path]::DirectorySeparatorChar)
        if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw "Required frozen command log/receipt is absent before Library registration: $relative"}
        $artifactPaths += [string]$relative
    }
}
$artifacts=[System.Collections.Generic.List[object]]::new()
$artifactHashes=[System.Collections.Generic.List[object]]::new()
foreach($relative in $artifactPaths){
    if(!$seenArtifactPaths.Add([string]$relative)){throw "Duplicate Library artifact path: $relative"}
    $path=Join-Path $root $relative.Replace('/',[IO.Path]::DirectorySeparatorChar)
    if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw "Library manifest artifact is missing: $relative"}
    $item=Get-Item -LiteralPath $path
    $mediaType=if($path.EndsWith('.json')){'application/json'}elseif($path.EndsWith('.jsonl')){'application/x-ndjson'}elseif($path.EndsWith('.md')){'text/markdown'}elseif($path.EndsWith('.txt')){'text/plain'}elseif($path.EndsWith('.exe')){'application/vnd.microsoft.portable-executable'}else{'application/octet-stream'}
    $hash=Get-Sha256 $path
    $artifactHashes.Add([ordered]@{path=$relative;bytes=[int64]$item.Length;sha256=$hash;media_type=$mediaType})
    $relativeLibraryPath='.'+[IO.Path]::DirectorySeparatorChar+[IO.Path]::GetRelativePath((Split-Path -Parent $OutputPath),$path)
    $artifacts.Add([ordered]@{path=$relativeLibraryPath;artifact_class=if($relative -like '*REPORT.md' -or $relative -like '*CLOSEOUT.md'){'summary'}elseif($relative -like '*.stdout.log' -or $relative -like '*.stderr.log'){'log'}elseif($relative -like '*receipt*.json' -or $relative -like '*verification*.json' -or $relative -like '*finalizer*.json'){'receipt'}elseif($relative -like '*.exe'){'artifact'}else{'artifact'};media_type=$mediaType;label=$relative})
}
$preflightRelative='evidence/library-artifact-preflight-v04.json'
$preflightPath=Join-Path $root $preflightRelative.Replace('/',[IO.Path]::DirectorySeparatorChar)
$postSubmissionIds=@('library-manifest-v04','library-register-v04','library-readback-v04','library-readback-audit-v04')
$postSubmissionPaths=[System.Collections.Generic.List[string]]::new()
foreach($command in ($freeze.execution.commands|Where-Object{$postSubmissionIds -contains [string]$_.command_id})){
    foreach($relative in @($command.stdout_path,$command.stderr_path,$command.command_receipt_path)+@($command.payload_output_paths)){$postSubmissionPaths.Add([string]$relative)}
}
$preflight=[ordered]@{
    schema='tq-eq1-library-artifact-preflight/v1';identity='tq-r01-eq1-v04-library-artifact-preflight';retention='metadata-only';hash_algorithm='SHA-256'
    artifact_hashes=@($artifactHashes.ToArray());source_manifest_sha256=$finalizer.frozen_parents.source_manifest_sha256
    freeze_a_manifest_sha256=$finalizer.frozen_parents.freeze_a_manifest_sha256;freeze_b_manifest_sha256=$finalizer.frozen_parents.freeze_b_manifest_sha256
    execution_finalizer_sha256=(Get-Sha256 $finalizerPath)
    post_submission_closure=[ordered]@{
        boundary='The immutable manifest cannot contain hashes for its own generation or later Library operations without a self-reference cycle.'
        declared_paths=@($postSubmissionPaths.ToArray());verification_receipt='evidence/receipts/library-registration-readback-v04.json'
        verification='The readback receipt hashes the post-submission command logs, receipts, request sidecar, and Library receipt output; the frozen wrapper receipt binds that verification receipt.'
        all_scientific_measurement_outputs_in_primary_record=$true
    }
}
Write-NewJson $preflightPath $preflight
$artifacts.Add([ordered]@{path='.\library-artifact-preflight-v04.json';artifact_class='receipt';media_type='application/json';label='V04 metadata-only artifact hash preflight'})
$runKey=[string]$freeze.library_run_key
$runSlug=$runKey.Substring($runKey.LastIndexOf(':')+1)
$status=if([string]$finalizer.status -ceq 'ENGINEERING_RUN_COMPLETE'){'proposed'}else{'failed'}
$record=[ordered]@{
    campaign='turboquant-refinery-r01-eq1';run_slug=$runSlug
    title='TurboQuant R01 EQ1 V04 clean reconciliation';summary='Fresh developmental qualification retry of the frozen baseline-versus-direct construction comparison. See the V04 finalizer for the actual terminal outcome. V03 is linked as non-promotable historical context only; no prior measurements are pooled.'
    status=$status
    config_sha256=[ordered]@{freeze_a=(Get-Sha256 $freezePath);freeze_b=$finalizer.frozen_parents.freeze_b_manifest_sha256;source_manifest=$finalizer.frozen_parents.source_manifest_sha256;treatment_manifest=$finalizer.frozen_parents.treatment_manifest_sha256;domain_manifest=$finalizer.frozen_parents.domain_manifest_sha256;fixture_manifest=$finalizer.frozen_parents.fixture_manifest_sha256;dependency_reconciliation=$finalizer.frozen_parents.dependency_reconciliation_sha256;toolchain_manifest=$finalizer.frozen_parents.toolchain_manifest_sha256;premeasurement_bindings=(Get-Sha256 (Join-Path $root 'evidence\premeasurement-bindings-v04.json'))}
    source_sha256=[ordered]@{owner_directive=$freeze.authority_directive_sha256;candidate_tree=$finalizer.frozen_parents.candidate_tree_sha256;incumbent_tree=$finalizer.frozen_parents.incumbent_tree_sha256;harness_tree=$finalizer.frozen_parents.harness_tree_sha256;active_local_dependency_tree=$finalizer.frozen_parents.active_local_dependency_tree_sha256}
    provenance=[ordered]@{produced_by=[ordered]@{label='codex';basis='manifest_declared'};retention='metadata_only';predecessor_run='research:run:turboquant-refinery-r01-eq1:v03-complete-nonpromotable-20261205-045309z-r2:a001';predecessor_measurements_pooled=$false}
    review=[ordered]@{kind='ai_only';reviewers=@()};tags=@('turboquant','engineering-only','v04-clean-lineage','developmental','no-integration-authority')
    artifacts=@($artifacts.ToArray())
}
Write-NewJson ([IO.Path]::GetFullPath($OutputPath)) $record
Write-Output (ConvertTo-Json -InputObject ([ordered]@{status=$status;campaign=$record.campaign;run_slug=$runSlug;artifact_count=$artifacts.Count;metadata_only=$true;output=$OutputPath}) -Compress)
