# Predictions: PREDICTIONS-KE-3.md, committed before these populations existed.
set -e
. receipts/cr-env.sh
L=receipts/cr-bodies-a002/libraries.jsonl
mkdir -p receipts/cr-fresh-a001
$F recruit .. receipts/cr-fresh-a001 b=populations/eval-b-7330101.jsonl,composed=populations/eval-b-composed-7330102.jsonl,familiar=7330103,compositions=7330104 2 $H $L receipts/cr-arms.txt
