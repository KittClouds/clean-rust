$ErrorActionPreference = 'Stop'
$root = 'C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-ig01r-ig02a-20261204'
$target = 'D:\phoenix-target-overgraph\genesis-ig01r-ig02a-20261204'
$out = Join-Path $root 'receipts\IG01R-REFERENCE-AND-EXECUTION-MANIFEST-V01.json'
$pinsPath = Join-Path $root 'receipts\phase-a-pin-verification-r01.json'

function Get-HashRecord([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    $stream = [IO.File]::OpenRead($full)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $digest = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose(); $stream.Dispose() }
    return [pscustomobject]@{ path = $full; bytes = (Get-Item -LiteralPath $full).Length; sha256 = $digest }
}

$pins = Get-Content -LiteralPath $pinsPath -Raw | ConvertFrom-Json
if ($pins.status -ne 'pass') { throw 'Source and workload pin receipt is not passing.' }
$sourceFiles = @()
$sourceFiles += Get-ChildItem -LiteralPath (Join-Path $root 'diagnostics\src') -Recurse -File
$sourceFiles += Get-ChildItem -LiteralPath (Join-Path $root 'diagnostics\tests') -Recurse -File
$sourceFiles += Get-ChildItem -LiteralPath (Join-Path $root 'scripts') -File | Where-Object { $_.Extension -in @('.ps1', '.py') }
$sourceFiles += Get-Item -LiteralPath (Join-Path $root 'diagnostics\Cargo.toml')
$sourceFiles += Get-Item -LiteralPath (Join-Path $root 'diagnostics\Cargo.lock')
$executables = foreach ($label in @('r0', 'p0', 'p1', 'p2')) {
    Get-HashRecord (Join-Path $root "diagnostics\bin\ig02a-$label.exe")
}
$sources = foreach ($file in ($sourceFiles | Sort-Object FullName -Unique)) { Get-HashRecord $file.FullName }
$inputs = @(
    Get-HashRecord 'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SECTIONS.json'
    Get-HashRecord 'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\fob-v4\bench-dev\LONGPROSE_DEV_V01_SMOKE_QUERIES.json'
    Get-HashRecord 'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine-scale-w1\src\bin\osel_timing.rs'
)
$doc = [ordered]@{
    schema = 'genesis.ig02a.reference-execution-manifest/v1'
    attempt_id = 'genesis-camp-iv-ig01r-ig02a-20261204-a001'
    phase = 'A-qualified; B-ready; C-D conditional'
    authority = 'owner-go; development-only; proposed-evidence; metadata-only'
    inherited_failure = 'Preserve prior R0 x LONGPROSE output-persistence failure; no usable prior observations; no overwrite or reinterpretation.'
    source_pins = $pins
    source_pin_receipt = Get-HashRecord $pinsPath
    diagnostic_sources = @($sources)
    release_executables = @($executables)
    input_files = @($inputs)
    workload_grid = @(
        [pscustomobject]@{ layout = 'IDX-R0'; longprose_queries = 36; scale_queries = 200; order = 1 }
        [pscustomobject]@{ layout = 'IDX-P0'; longprose_queries = 36; scale_queries = 200; order = 2 }
        [pscustomobject]@{ layout = 'IDX-P1'; longprose_queries = 36; scale_queries = 200; order = 3 }
        [pscustomobject]@{ layout = 'IDX-P2'; longprose_queries = 36; scale_queries = 200; order = 4 }
    )
    authorized_b_query_invocations = 944
    native_profile = [ordered]@{ multi_field = $true; v3_ab = $true; candidate_policy = 'ExactLimit(150)'; menu_depth = 24; delivery_items = 24; delivery_bytes = 32768; delivery_tokens = 1500 }
    resource_contract = [ordered]@{
        memory_limit_bytes = 4294967296; memory_enforcement = 'Windows Job Object job and per-process commit caps; children launched suspended and assigned before resume; runs serialized'
        disk_limit_bytes = 8589934592; disk_enforcement = '1-second sampled stop at 6 GiB over attempt and target roots, retaining 2 GiB headroom; tested stop trigger; not a filesystem quota'
        cumulative_supervised_seconds = 5400; elapsed_enforcement = 'supervisor reads append-only elapsed ledger and refuses or terminates at remaining budget'
        temp_roots = @($target, $root)
    }
    interpretation = 'Instrumented single-pass developmental observations. Timing fields are diagnostic-only and do not qualify performance.'
    frozen_boundaries = @('13 standalone kernel modules byte-identical', '42/42 RG01 source selection exact', 'four historical diagnostic executables unchanged', 'no frozen parent edits', 'no production integration', 'no protected corpus')
}
$json = $doc | ConvertTo-Json -Depth 32
[IO.File]::WriteAllText($out, $json + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
Write-Output ((Get-HashRecord $out) | ConvertTo-Json -Compress)
