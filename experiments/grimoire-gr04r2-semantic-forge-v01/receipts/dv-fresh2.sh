# PREDICTIONS-PA-5.md amendment 1: the composed populations at the declared size, on new seeds.
set -e
. receipts/cr-env.sh
sha256sum -c receipts/dv-binary.sha256
python -I -B populations/compositions_b.py --seed 7350106 --per-source 96 --out populations/eval-b-composed-7350106.jsonl
python -I -B populations/compositions_b.py --seed 7350107 --per-source 96 --out populations/eval-b-composed-7350107.jsonl
SETS=composed=populations/eval-b-composed-7350106.jsonl,composed2=populations/eval-b-composed-7350107.jsonl
mkdir -p receipts/dv-fresh-a002 receipts/dv-identify-a002
$F developed .. receipts/dv-fresh-a002 $SETS 2 $H receipts/cr-bodies-a002/libraries.jsonl
$F identify .. receipts/dv-identify-a002 $SETS
