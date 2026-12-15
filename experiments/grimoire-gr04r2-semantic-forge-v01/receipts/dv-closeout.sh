# PREDICTIONS-PA-6.md: committed at d34e2821 before these populations were generated.
set -e
. receipts/cr-env.sh
python -I independent/generate.py --seed 7360101 --out populations/eval-b-7360101.jsonl
python -I -B populations/compositions_b.py --seed 7360201 --per-source 96 --out populations/eval-b-composed-7360201.jsonl
python -I -B populations/compositions_b.py --seed 7360202 --per-source 96 --out populations/eval-b-composed-7360202.jsonl
SPEC=b=populations/eval-b-7360101.jsonl,composed=populations/eval-b-composed-7360201.jsonl,composed2=populations/eval-b-composed-7360202.jsonl,compositions=7360104
mkdir -p receipts/dv-invocation-fresh-a001
$F invocation-fresh . receipts/dv-invocation-fresh-a001 "$SPEC"
SETS=b=populations/eval-b-7360101.jsonl,composed=populations/eval-b-composed-7360201.jsonl,composed2=populations/eval-b-composed-7360202.jsonl,familiar=7360103,compositions=7360104
mkdir -p receipts/dv-closeout-a001 receipts/dv-identify-closeout-a001
$F developed .. receipts/dv-closeout-a001 $SETS 2 $H receipts/cr-bodies-a002/libraries.jsonl
$F identify .. receipts/dv-identify-closeout-a001 $SETS
mkdir -p receipts/dv-closeout-grow-a001
$F grow .. receipts/dv-closeout-grow-a001 $H "$SPEC" curves,episodes,taught
