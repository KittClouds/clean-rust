# AD-DF-03 stage runbook (a002). Exactly one of:
#   -Fresh              the authorized fresh stage (needs an owner GO naming the freeze commit)
#   -Rehearse <folder>  the same commands on exposed seeds with small counts, written to <folder>
# Every step runs once, in order, one process at a time. The first failing step stops the run. Existing outputs are never
# overwritten; a capped or failed run is kept and registered as censored or failed, never replaced.
param([switch]$Fresh, [string]$Rehearse)
$ErrorActionPreference = "Stop"
if ($Fresh -eq [bool]$Rehearse) { throw "give exactly one of -Fresh or -Rehearse <folder>" }
Set-Location "C:\code land\clean-rust\experiments\grimoire-gr05-autodidact-v01"

if ($Fresh) {
    $stage = "fresh"; $out = "receipts3"; $calibrationSeed = 5000; $renameSeeds = 10; $screenSeeds = 20; $contrastSeeds = 20
    $profileBase = 5901
} else {
    $stage = "exposed"; $out = $Rehearse; $calibrationSeed = 20261215; $renameSeeds = 3; $screenSeeds = 2; $contrastSeeds = 2
    $profileBase = 9301
    New-Item -ItemType Directory -Force $out | Out-Null
}
$screen = "$out/screen-$stage-a002.json"
$contrast = "$out/contrast-$stage-a002.json"
$rename = "$out/rename-control-$stage-a002.json"
$calibration = "$out/local-comparator-validation-$stage-a002.json"
$aggregate = "$out/aggregate-$stage-a002.json"
$check = "$out/prediction-check-$stage-a002.json"
foreach ($f in $screen, $contrast, $rename, $calibration, $aggregate, $check) {
    if (Test-Path $f) { throw "$f exists; receipts are written once" }
}
if (Test-Path "$out/resume-$stage-V*-a002.json") { throw "resume receipts exist; receipts are written once" }

function Invoke-Step {
    param([string[]]$Arguments)
    Write-Output ("STEP " + (Get-Date -Format s) + " python -B " + ($Arguments -join " "))
    & python -B @Arguments
    if ($LASTEXITCODE -ne 0) { throw "step failed with exit code $LASTEXITCODE" }
}

# 1. calibration of the local comparator and evaluator
Invoke-Step @("sidecar/tests/ad3_local_tests.py", $calibration, "$calibrationSeed")
# 2. paired injective renaming control
Invoke-Step @("sidecar/ad3/rename_control.py", $rename, $stage, "$renameSeeds")
# 3. interrupt/resume against uninterrupted replay, 5 seeds at each ambient vocabulary
$resume = @()
foreach ($v in 4, 10, 12) {
    $i = @{ 4 = 0; 10 = 1; 12 = 2 }[$v]
    foreach ($s in 1..5) {
        $seed = $profileBase + 10 * $i + $s - 1
        $receipt = "$out/resume-$stage-V$v-$seed-a002.json"
        Invoke-Step @("sidecar/ad3/profile3.py", "$v", "gaprich", "$seed", "480", $receipt, "--resume-test")
        $resume += $receipt
    }
}
# 4. developmental screen: ambient 4, 10, 12 x natural, gap-rich x independent histories, horizon 480
Invoke-Step @("sidecar/ad3/screen3.py", $stage, $screen, "--V", "4,10,12", "--kinds", "natural,gaprich", "--seeds", "$screenSeeds", "--horizon", "480")
# 5. history-exchange contrast on equal budgets
Invoke-Step @("sidecar/ad3/contrast3.py", $stage, $contrast, "--V", "4,10,12", "--seeds", "$contrastSeeds")
# 6. aggregation and frozen predictions
Invoke-Step @("analysis3/aggregate.py", $screen, $aggregate, $contrast)
Invoke-Step @("analysis3/check_predictions3.py", "--screen", $screen, "--contrast", $contrast, "--rename", $rename, "--resume", ($resume -join ","), "--calibration", $calibration, "--out", $check)
Write-Output ("DONE " + (Get-Date -Format s))
