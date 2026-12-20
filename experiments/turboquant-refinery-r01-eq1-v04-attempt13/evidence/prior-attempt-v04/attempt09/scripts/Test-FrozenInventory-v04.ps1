param(
    [Parameter(Mandatory=$true)][string]$FreezeManifestPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$manifestPath = [System.IO.Path]::GetFullPath($FreezeManifestPath)
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
$experimentRoot = [System.IO.Path]::GetFullPath([string]$manifest.experiment_root).TrimEnd('\')
if (!(Test-Path -LiteralPath $experimentRoot -PathType Container)) { throw "Missing experiment output root: $experimentRoot" }
$expected = @{}
foreach ($entry in $manifest.files) {
    $key = [System.IO.Path]::GetFullPath([string]$entry.full_path)
    if ($expected.ContainsKey($key)) { throw "Duplicate frozen file path: $key" }
    $expected[$key] = $entry
}
$allowedOutputs = @{}
foreach ($relative in $manifest.execution.allowed_new_outputs) {
    $text = [string]$relative
    if ([System.IO.Path]::IsPathRooted($text) -or $text -match '(^|[\\/])\.\.?([\\/]|$)') { throw "Unsafe output allowlist entry: $text" }
    $path = [System.IO.Path]::GetFullPath((Join-Path $experimentRoot ($text.Replace('/',[System.IO.Path]::DirectorySeparatorChar))))
    if (!$path.StartsWith($experimentRoot + '\',[System.StringComparison]::OrdinalIgnoreCase)) { throw "Output allowlist escapes experiment root: $text" }
    if ($allowedOutputs.ContainsKey($path)) { throw "Duplicate output allowlist entry: $text" }
    $allowedOutputs[$path] = $text
}
if ($manifest.execution.commands) {
    $commandIds = @{}
    foreach ($command in $manifest.execution.commands) {
        if ($commandIds.ContainsKey([string]$command.command_id)) { throw "Duplicate frozen command identity: $($command.command_id)" }
        $commandIds[[string]$command.command_id] = $true
        foreach ($relative in @($command.stdout_path,$command.stderr_path,$command.command_receipt_path)+@($command.payload_output_paths)) {
            $path = [System.IO.Path]::GetFullPath((Join-Path $experimentRoot ([string]$relative).Replace('/',[System.IO.Path]::DirectorySeparatorChar)))
            if (!$allowedOutputs.ContainsKey($path)) { throw "Frozen command output is absent from exact allowlist: $relative" }
        }
    }
}

$actual = @{}
foreach ($scope in $manifest.inventory_scopes) {
    $root = [System.IO.Path]::GetFullPath([string]$scope.full_path).TrimEnd('\')
    if (!(Test-Path -LiteralPath $root -PathType Container)) { throw "Missing inventory scope: $root" }
    foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Force) {
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Reparse-point file in frozen scope: $($file.FullName)" }
        $path = [System.IO.Path]::GetFullPath($file.FullName)
        if ($actual.ContainsKey($path)) { throw "Overlapping inventory scopes include: $path" }
        $actual[$path] = $file
    }
}

$missing = [System.Collections.Generic.List[string]]::new()
$changed = [System.Collections.Generic.List[string]]::new()
$added = [System.Collections.Generic.List[string]]::new()
foreach ($path in $expected.Keys) {
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { $missing.Add($path); continue }
    $file = Get-Item -LiteralPath $path
    $entry = $expected[$path]
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ([int64]$file.Length -ne [int64]$entry.bytes -or $hash -ne [string]$entry.sha256) { $changed.Add($path) }
}
foreach ($path in $actual.Keys) {
    if (!$expected.ContainsKey($path)) { $added.Add($path) }
}
$rootFiles = Get-ChildItem -LiteralPath $experimentRoot -Recurse -File -Force
foreach ($file in $rootFiles) {
    if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "Reparse-point file under experiment root: $($file.FullName)" }
    $path = [System.IO.Path]::GetFullPath($file.FullName)
    if (!$expected.ContainsKey($path) -and !$allowedOutputs.ContainsKey($path) -and !$added.Contains($path)) { $added.Add($path) }
}

$result = [ordered]@{
    status = if ($missing.Count -eq 0 -and $changed.Count -eq 0 -and $added.Count -eq 0) { 'PASS' } else { 'FAIL' }
    expected_file_count = $expected.Count
    observed_scoped_file_count = $actual.Count
    exact_output_allowlist_count = $allowedOutputs.Count
    observed_experiment_file_count = $rootFiles.Count
    missing = @($missing.ToArray())
    changed = @($changed.ToArray())
    added = @($added.ToArray())
}
$result | ConvertTo-Json -Depth 8
