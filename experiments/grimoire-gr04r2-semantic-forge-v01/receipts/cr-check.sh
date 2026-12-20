# Development check of the policies as they run, on tasks already seen.
set -e
. receipts/cr-env.sh
$F recruit .. receipts/cr-check-a001 compositions=7320104,familiar=7320103 2 $H receipts/cr-bodies-a002/libraries.jsonl receipts/cr-arms.txt
