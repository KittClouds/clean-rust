# Predictions: PREDICTIONS-PA-5.md, committed before these populations existed.
set -e
. receipts/cr-env.sh
python -I independent/generate.py --seed 7350101 --out populations/eval-b-7350101.jsonl
python -I -B populations/compositions_b.py --seed 7350102 --out populations/eval-b-composed-7350102.jsonl
python -I -B populations/compositions_b.py --seed 7350105 --out populations/eval-b-composed-7350105.jsonl
SETS=b=populations/eval-b-7350101.jsonl,composed=populations/eval-b-composed-7350102.jsonl,composed2=populations/eval-b-composed-7350105.jsonl,familiar=7350103,compositions=7350104
mkdir -p receipts/dv-fresh-a001 receipts/dv-identify-a001 receipts/dv-fresh-grow-a001
$F developed .. receipts/dv-fresh-a001 $SETS 2 $H receipts/cr-bodies-a002/libraries.jsonl
# Not timed as mechanisms; run after the timed pass so that nothing shares the machine with it.
$F identify .. receipts/dv-identify-a001 $SETS
$F grow .. receipts/dv-fresh-grow-a001 $H "b=populations/eval-b-7350101.jsonl,composed=populations/eval-b-composed-7350102.jsonl,composed2=populations/eval-b-composed-7350105.jsonl,compositions=7350104" curves,episodes,taught
