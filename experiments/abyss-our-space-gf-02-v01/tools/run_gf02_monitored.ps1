param(
    [Parameter(Mandatory = $true)][ValidateSet('DEV', 'SELECT', 'STRESS')][string]$Role,
    [Parameter(Mandatory = $true)][string]$Attempt,
    [Parameter(Mandatory = $true)][string]$ExperimentRoot,
    [Parameter(Mandatory = $true)][string]$PopulationDirectory,
    [Parameter(Mandatory = $true)][string]$OutputDirectory,
    [Parameter(Mandatory = $true)][string]$ReceiptPath,
    [string]$TargetDirectory = 'D:\abyss-our-space-gf-02-target',
    [long]$PrivateMemoryCapBytes = 2147483648,
    [int]$SampleIntervalMilliseconds = 20
)

$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath($ExperimentRoot)
$population = [IO.Path]::GetFullPath($PopulationDirectory)
$output = [IO.Path]::GetFullPath($OutputDirectory)
$receipt = [IO.Path]::GetFullPath($ReceiptPath)
$target = [IO.Path]::GetFullPath($TargetDirectory)
$exe = Join-Path $target 'release\abyss-gf02-lab.exe'
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw "Missing release runner: $exe"
}
New-Item -ItemType Directory -Path $output -Force | Out-Null

$info = [Diagnostics.ProcessStartInfo]::new($exe)
$info.UseShellExecute = $false
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
[void]$info.ArgumentList.Add($root)
[void]$info.ArgumentList.Add($Role)
[void]$info.ArgumentList.Add($output)
[void]$info.ArgumentList.Add($population)
$process = [Diagnostics.Process]::new()
$process.StartInfo = $info
[void]$process.Start()
$stdoutTask = $process.StandardOutput.ReadToEndAsync()
$stderrTask = $process.StandardError.ReadToEndAsync()
$peakPrivate = 0L
$peakWorking = 0L
$killed = $false
while (-not $process.HasExited) {
    $process.Refresh()
    $privateBytes = $process.PrivateMemorySize64
    $workingBytes = $process.WorkingSet64
    if ($privateBytes -gt $peakPrivate) { $peakPrivate = $privateBytes }
    if ($workingBytes -gt $peakWorking) { $peakWorking = $workingBytes }
    if ($privateBytes -gt $PrivateMemoryCapBytes) {
        $process.Kill()
        $killed = $true
        break
    }
    Start-Sleep -Milliseconds $SampleIntervalMilliseconds
}
$process.WaitForExit()
$stdout = $stdoutTask.GetAwaiter().GetResult()
$stderr = $stderrTask.GetAwaiter().GetResult()
[IO.File]::WriteAllText((Join-Path $output 'stdout.txt'), $stdout)
[IO.File]::WriteAllText((Join-Path $output 'stderr.txt'), $stderr)

$result = [ordered]@{
    schema = 'abyss.gf02.resource-monitor.v1'
    role = $Role
    attempt = $Attempt
    pid = $process.Id
    exit_code = $process.ExitCode
    killed_at_private_cap = $killed
    private_memory_cap_bytes = $PrivateMemoryCapBytes
    peak_private_bytes = $peakPrivate
    peak_working_set_bytes = $peakWorking
    sample_interval_ms = $SampleIntervalMilliseconds
    target = $target
    cpu_target = 'native'
    output = $output
    population = $population
}
$result | ConvertTo-Json | Set-Content -LiteralPath $receipt -Encoding utf8
$result | ConvertTo-Json
