# AD-DF-03 fresh stage: NOT RUN at freeze. Each command is executed once, in this order, single process at a time.
# Receipts are written once; a capped or failed run is kept and registered as censored/failed, never replaced.
$ErrorActionPreference = "Stop"
Set-Location "C:\code land\clean-rust\experiments\grimoire-gr05-autodidact-v01"
# 1. calibration of the local comparator and evaluator on fresh draws (stage seed 5000)
python -B sidecar/tests/ad3_local_tests.py receipts3/local-comparator-validation-fresh-a001.json 5000
# 2. paired injective renaming control, 10 seeds
python -B sidecar/ad3/rename_control.py receipts3/rename-control-fresh-a001.json fresh 10
# 3. interrupt/resume against uninterrupted replay, 5 seeds at each ambient vocabulary
foreach ($v in 4,10,12) { $i = @{4=0;10=1;12=2}[$v]; foreach ($s in 1..5) { $seed = 5901 + 10*$i + $s - 1
  python -B sidecar/ad3/profile3.py $v gaprich $seed 480 "receipts3/resume-fresh-V$v-$seed-a001.json" --resume-test } }
# 4. developmental screen: ambient 4, 10, 12 x natural, gap-rich x 20 independent histories, horizon 480
python -B sidecar/ad3/screen3.py fresh receipts3/screen-fresh-a001.json --V 4,10,12 --kinds natural,gaprich --seeds 20 --horizon 480
# 5. history-exchange contrast on equal budgets, 20 seeds at each vocabulary
python -B sidecar/ad3/contrast3.py fresh receipts3/contrast-fresh-a001.json --V 4,10,12 --seeds 20
# 6. aggregation and frozen predictions
python -B analysis3/aggregate.py receipts3/screen-fresh-a001.json receipts3/aggregate-fresh-a001.json receipts3/contrast-fresh-a001.json
$resume = (Get-ChildItem receipts3/resume-fresh-V*-a001.json | ForEach-Object { $_.FullName }) -join ","
python -B analysis3/check_predictions3.py --screen receipts3/screen-fresh-a001.json --contrast receipts3/contrast-fresh-a001.json --rename receipts3/rename-control-fresh-a001.json --resume $resume --calibration receipts3/local-comparator-validation-fresh-a001.json --out receipts3/prediction-check-fresh-a001.json
