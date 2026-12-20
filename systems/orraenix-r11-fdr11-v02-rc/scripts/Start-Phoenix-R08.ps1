param(
    [switch]$FixtureWrites,
    [switch]$LiveWrites,
    [string]$FixtureDataDir = 'D:\phoenix-r08-fixtures'
)

$ErrorActionPreference = 'Stop'
if ($FixtureWrites -and $LiveWrites) {
    throw 'Choose either -FixtureWrites or -LiveWrites, not both.'
}
$workspaceRoot = 'D:\phoenix-r08\workspace'
$workspace = Join-Path $workspaceRoot 'workspace-v1.json'
$recovery = 'D:\phoenix-r08\recovery'
$target = 'D:\phoenix-target-overgraph-r08-a001\debug'
$app = Join-Path $target 'phoenix-library-shell.exe'
$bridge = Join-Path $target 'phoenix_hall_store.exe'

foreach ($path in @($app, $bridge)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "R08 executable is missing: $path"
    }
}
if (-not (Test-Path -LiteralPath $workspaceRoot -PathType Container)) {
    New-Item -ItemType Directory -Path $workspaceRoot | Out-Null
}
if (-not (Test-Path -LiteralPath $recovery -PathType Container)) {
    New-Item -ItemType Directory -Path $recovery | Out-Null
}

$env:PHOENIX_HALL_STORE_EXE = $bridge
$env:PHOENIX_R08_RECOVERY_DIR = $recovery
$env:PHOENIX_WINDOW_PROFILE = 'R08 isolated review'
if ($FixtureWrites) {
    $fixture = (Resolve-Path -LiteralPath $FixtureDataDir).Path
    $resolvedFixture = [System.IO.Path]::GetFullPath($fixture)
    $allowedRoot = [System.IO.Path]::GetFullPath('D:\phoenix-r08-fixtures').TrimEnd('\')
    if ($resolvedFixture -ne $allowedRoot -and -not $resolvedFixture.StartsWith($allowedRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'Fixture writes are restricted to D:\phoenix-r08-fixtures.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $resolvedFixture 'foxglove_chronicles.sqlite') -PathType Leaf)) {
        throw 'The isolated Foxglove fixture database is missing.'
    }
    $env:PHOENIX_HALL_FIXTURE_DATA_DIR = $resolvedFixture
    Remove-Item Env:PHOENIX_HALL_LOCAL_OWNER_WRITES -ErrorAction SilentlyContinue
} elseif ($LiveWrites) {
    Remove-Item Env:PHOENIX_HALL_FIXTURE_DATA_DIR -ErrorAction SilentlyContinue
    $env:PHOENIX_HALL_LOCAL_OWNER_WRITES = '1'
} else {
    Remove-Item Env:PHOENIX_HALL_FIXTURE_DATA_DIR -ErrorAction SilentlyContinue
    Remove-Item Env:PHOENIX_HALL_LOCAL_OWNER_WRITES -ErrorAction SilentlyContinue
}

$process = Start-Process -FilePath $app -ArgumentList @('--workspace', $workspace) -PassThru
Write-Output "Phoenix R08 started. PID=$($process.Id) Workspace=$workspace FixtureWrites=$([bool]$FixtureWrites) LiveWrites=$([bool]$LiveWrites)"
