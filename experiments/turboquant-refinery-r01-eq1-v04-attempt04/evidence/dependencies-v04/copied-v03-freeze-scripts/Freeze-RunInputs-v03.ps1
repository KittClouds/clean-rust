param(
    [Parameter(Mandatory=$true)][string]$ExperimentRoot,
    [Parameter(Mandatory=$true)][string]$RepositoryRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$experiment = [System.IO.Path]::GetFullPath($ExperimentRoot)
$repo = [System.IO.Path]::GetFullPath($RepositoryRoot)

function Get-FileEntries([string]$Directory, [string]$BasePath) {
    $rootPath = [System.IO.Path]::GetFullPath($Directory).TrimEnd('\') + '\'
    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($file in (Get-ChildItem -LiteralPath $Directory -Recurse -File | Sort-Object FullName)) {
        $relative = $file.FullName.Substring($rootPath.Length).Replace('\','/')
        $sha = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        $entries.Add([ordered]@{
            path = "$BasePath/$relative"
            bytes = [int64]$file.Length
            sha256 = $sha
        })
    }
    return ,$entries.ToArray()
}

function Get-TreeHash($Entries) {
    $builder = [System.Text.StringBuilder]::new()
    foreach ($entry in $Entries) {
        [void]$builder.Append($entry.path).Append([char]0).Append($entry.bytes).Append([char]0).Append($entry.sha256).Append("`n")
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($builder.ToString())
        return [Convert]::ToHexString($sha.ComputeHash($bytes)).ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Write-NewJson([string]$Path, $Value) {
    if (Test-Path -LiteralPath $Path) { throw "Refusing to overwrite frozen input: $Path" }
    $parent = Split-Path -Parent $Path
    [System.IO.Directory]::CreateDirectory($parent) | Out-Null
    $json = ConvertTo-Json -InputObject $Value -Depth 64
    $encoding = [System.Text.UTF8Encoding]::new($false)
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $bytes = $encoding.GetBytes($json + "`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-BytesSha256([byte[]]$Bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return [Convert]::ToHexString($sha.ComputeHash($Bytes)).ToLowerInvariant() }
    finally { $sha.Dispose() }
}

$referenceFiles = Get-FileEntries (Join-Path $experiment 'reference\compiled-incumbent') 'reference/compiled-incumbent'
$candidateFiles = Get-FileEntries (Join-Path $experiment 'candidate\phoenix-turboquant-candidate') 'candidate/phoenix-turboquant-candidate'
$harnessFiles = Get-FileEntries (Join-Path $experiment 'harness') 'harness'
$scriptFiles = Get-FileEntries (Join-Path $experiment 'scripts') 'scripts'
$frozenSourceFiles = Get-FileEntries (Join-Path $experiment 'reference\frozen-incumbent\source') 'reference/frozen-incumbent/source'
$now = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$directivePath = 'C:\Users\shuga\.codex\attachments\0da6709b-e585-4e56-95d5-8f06f8dd28f0\Pasted text.txt'
$generatorPath = Join-Path $repo 'experiments\memory-ascent-ii-02a-vector-anatomy-20261204\src\main.rs'

$treatments = [ordered]@{
    schema = 'tq-eq1-treatment-manifest/v3'
    identity = 'tq-r01-eq1-treatments-v03'
    frozen_utc = $now
    authority = 'owner-go-issued-2026-12-04'
    status = 'FROZEN_BEFORE_FORMAL_MEASUREMENTS'
    parent = [ordered]@{
        corrected_audit_manifest_sha256 = '6cdc5c6a594c256e6bbf63c493bfcf24689f0c4bf2944254cb8542b5586e84c4'
        package_tree_sha256 = 'e6ecca016efbdf632d73f49e4ff8781e4650c0affab8cac0ca4b9b64f64f0118'
        package_file_count = 37
        source_snapshot_manifest_sha256 = Get-Sha256 (Join-Path $experiment 'reference\frozen-incumbent\SOURCE-MANIFEST.json')
        owner_directive_sha256 = Get-Sha256 $directivePath
        ii02a_generator_sha256 = Get-Sha256 $generatorPath
    }
    treatments = @(
        [ordered]@{
            id = 'ENC-BASELINE'
            role = 'unmodified frozen row-major encoder followed by serial transpose'
            package_root = 'reference/compiled-incumbent'
            package_tree_sha256 = Get-TreeHash $referenceFiles
            package_files = $referenceFiles
        },
        [ordered]@{
            id = 'ENC-DIRECT'
            role = 'direct final eight-row block construction with unchanged row arithmetic'
            package_root = 'candidate/phoenix-turboquant-candidate'
            package_tree_sha256 = Get-TreeHash $candidateFiles
            package_files = $candidateFiles
        }
    )
    shared_harness = [ordered]@{
        root = 'harness'
        tree_sha256 = Get-TreeHash $harnessFiles
        files = $harnessFiles
    }
    excluded_optional_treatments = @('ENC-LOCAL-STAGE','ENC-PAR-TRANSPOSE')
    equivalence_prerequisite = 'codes, scale bits, metadata, hashes, validation and PHXTQ001-v1 serialized bytes match exactly'
    deployment_authority = 'none'
}
$treatmentPath = Join-Path $experiment 'evidence\treatment-manifest-v03.json'
Write-NewJson $treatmentPath $treatments

$geometries = @('isotropic','clustered','anisotropic','near_tied')
$treatmentIds = @('ENC-BASELINE','ENC-DIRECT')
$timing = [System.Collections.Generic.List[object]]::new()
foreach ($rows in @(256,4096,16384)) {
    foreach ($geometry in $geometries) {
        foreach ($bits in @(2,4)) {
            foreach ($workers in @(1,8)) {
                foreach ($treatment in $treatmentIds) { $timing.Add("warmup|$geometry|$rows|768|$bits|$workers|$treatment") }
                for ($repetition = 0; $repetition -lt 7; $repetition++) {
                    $order = if (($repetition % 2) -eq 0) { $treatmentIds } else { @('ENC-DIRECT','ENC-BASELINE') }
                    foreach ($treatment in $order) { $timing.Add("measure|$geometry|$rows|768|$bits|$workers|$repetition|$treatment") }
                }
            }
        }
    }
}
foreach ($bits in @(2,4)) {
    foreach ($treatment in $treatmentIds) { $timing.Add("warmup|isotropic|65536|768|$bits|8|$treatment") }
    for ($repetition = 0; $repetition -lt 3; $repetition++) {
        $order = if (($repetition % 2) -eq 0) { $treatmentIds } else { @('ENC-DIRECT','ENC-BASELINE') }
        foreach ($treatment in $order) { $timing.Add("measure|isotropic|65536|768|$bits|8|$repetition|$treatment") }
    }
}
$allocation = [System.Collections.Generic.List[object]]::new()
foreach ($rows in @(256,4096,16384,65536)) {
    foreach ($bits in @(2,4)) {
        $workerSet = if ($rows -eq 65536) { @(8) } else { @(1,8) }
        foreach ($workers in $workerSet) {
            foreach ($treatment in $treatmentIds) {
                for ($repetition = 0; $repetition -lt 3; $repetition++) {
                    $allocation.Add("isotropic|$rows|768|$bits|$workers|$repetition|$treatment")
                }
            }
        }
    }
}
$lifecycle = [System.Collections.Generic.List[object]]::new()
foreach ($rows in @(4096,16384)) {
    foreach ($bits in @(2,4)) {
        for ($repetition = 0; $repetition -lt 3; $repetition++) {
            $order = if (($repetition % 2) -eq 0) { $treatmentIds } else { @('ENC-DIRECT','ENC-BASELINE') }
            foreach ($treatment in $order) { $lifecycle.Add("isotropic|$rows|768|$bits|8|$repetition|$treatment") }
        }
    }
}
$domain = [ordered]@{
    schema = 'tq-eq1-domain-manifest/v3'
    identity = 'tq-r01-eq1-domain-v03'
    frozen_utc = $now
    source_treatment_manifest_sha256 = Get-Sha256 $treatmentPath
    timing_identity_count = $timing.Count
    timing_domain_sha256 = Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes(($timing -join "`n") + "`n"))
    timing_identities = $timing.ToArray()
    allocation_identity_count = $allocation.Count
    allocation_domain_sha256 = Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes(($allocation -join "`n") + "`n"))
    allocation_identities = $allocation.ToArray()
    lifecycle_identity_count = $lifecycle.Count
    lifecycle_domain_sha256 = Get-BytesSha256 ([System.Text.Encoding]::UTF8.GetBytes(($lifecycle -join "`n") + "`n"))
    lifecycle_identities = $lifecycle.ToArray()
    correctness = [ordered]@{ rows = @(1,7,8,9,15,16,17); dimensions = @(8,256,768); bits = @(2,4); geometries = $geometries; workers = @(1,8); numeric_boundary_cases = @('all_positive_zero','signed_zero','minimum_subnormal','norm_threshold_f32','norm_threshold_next_f32','maximum_finite') }
    phase_diagnostic = [ordered]@{ treatment = 'ENC-BASELINE'; rows = @(4096,16384); geometry = 'isotropic'; dimension = 768; bits = @(2,4); workers = 8; repetitions = 5 }
}
$domainPath = Join-Path $experiment 'evidence\domain-manifest-v03.json'
Write-NewJson $domainPath $domain

$sourceManifest = [ordered]@{
    schema = 'tq-eq1-source-manifest/v4'
    identity = 'tq-r01-eq1-source-v04'
    frozen_utc = $now
    repository_commit = 'bf00cfb006c47d7e8bf15ca46ebd4cbb4e55f089'
    current_source_audit = [ordered]@{ tree_sha256 = 'e6ecca016efbdf632d73f49e4ff8781e4650c0affab8cac0ca4b9b64f64f0118'; file_count = 37; mismatches = 0 }
    supersedes_source_manifest = [ordered]@{ path = 'reference/frozen-incumbent/SOURCE-MANIFEST-V03.json'; sha256 = Get-Sha256 (Join-Path $experiment 'reference\frozen-incumbent\SOURCE-MANIFEST-V03.json'); reason = 'timing harness hash comparison correction after second preserved premeasurement build failure' }
    preserved_failed_builds = @(
        [ordered]@{ path = 'evidence/raw/build-eq1-runner-20261204-v01.log'; sha256 = Get-Sha256 (Join-Path $experiment 'evidence\raw\build-eq1-runner-20261204-v01.log'); status = 'BUILD_FAILED_BEFORE_RUNNER_OR_MEASUREMENT' },
        [ordered]@{ path = 'evidence/raw/build-eq1-runner-20261204-v02.log'; sha256 = Get-Sha256 (Join-Path $experiment 'evidence\raw\build-eq1-runner-20261204-v02.log'); status = 'BUILD_FAILED_BEFORE_RUNNER_OR_MEASUREMENT' }
    )
    original_source_snapshot = [ordered]@{ tree_sha256 = Get-TreeHash $frozenSourceFiles; file_count = $frozenSourceFiles.Count; files = $frozenSourceFiles }
    treatment_manifest_sha256 = Get-Sha256 $treatmentPath
    domain_manifest_sha256 = Get-Sha256 $domainPath
    reference_tree_sha256 = Get-TreeHash $referenceFiles
    candidate_tree_sha256 = Get-TreeHash $candidateFiles
    harness_tree_sha256 = Get-TreeHash $harnessFiles
    script_tree_sha256 = Get-TreeHash $scriptFiles
    script_files = $scriptFiles
    owner_directive_sha256 = Get-Sha256 $directivePath
    ii02a_generator_sha256 = Get-Sha256 $generatorPath
    toolchain = [ordered]@{ rustc = 'rustc 1.96.0 (ac68faa20 2026-05-25)'; cargo = 'cargo 1.96.0 (30a34c682 2026-05-25)'; host = 'x86_64-pc-windows-msvc' }
    cargo = [ordered]@{ lockfile = 'harness/Cargo.lock'; target = 'D:\phoenix-target-overgraph\turboquant-refinery-r01-eq1-v01\target'; jobs = 1; incremental = 0; offline = $true; release = [ordered]@{ opt_level = 3; lto = 'fat'; codegen_units = 1; panic = 'abort'; debug = 0 } }
    resource_preflight = [ordered]@{ cpu = 'AMD Ryzen 7 5800X3D'; logical_processors = 16; physical_memory_bytes = 34359738368; free_ram_approx_mib = 7024; d_free_bytes_at_preflight = 345252204544; c_free_bytes_at_preflight = 210751344640; g_free_bytes_at_preflight = 336445440 }
    development_only = $true
    production_qualification = $false
    integration_authority = $false
}
$sourcePath = Join-Path $experiment 'reference\frozen-incumbent\SOURCE-MANIFEST-V04.json'
Write-NewJson $sourcePath $sourceManifest

Write-Output "Treatment manifest: $((Get-Sha256 $treatmentPath))"
Write-Output "Domain manifest: $((Get-Sha256 $domainPath))"
Write-Output "Source manifest v2: $((Get-Sha256 $sourcePath))"
