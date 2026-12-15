# Predictions: PREDICTIONS-PA-4.md, committed (38363925) before these populations existed.
set -e
. receipts/cr-env.sh
SETS=b=populations/eval-b-7340101.jsonl,composed=populations/eval-b-composed-7340102.jsonl,familiar=7340103,compositions=7340104
mkdir -p receipts/pa-fresh-a001 receipts/pa-identify-a001
$F accept .. receipts/pa-fresh-a001 $SETS 2 $H receipts/cr-bodies-a002/libraries.jsonl
# Not timed as a mechanism; run after the timed pass so that nothing shares the machine with it.
$F identify .. receipts/pa-identify-a001 $SETS
