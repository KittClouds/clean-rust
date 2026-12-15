#!/bin/bash
TIMEFORMAT='%R %U %S'
ROOT="C:/code land/clean-rust/experiments/genesis-foundry-i-b-assayer-return-20261205-v01/receipts/economics"
cd "$ROOT"
for i in 1 2 3; do
  for label in pred succ; do
    out="runs/$label-$i"
    t=$( { time ./bin/$label-golden.exe verify "$ROOT/$out" --compiled-format v2 > "$out.json" 2> "$out.stderr.log"; code=$?; echo "$code" > "$out.exit"; } 2>&1 )
    code=$(cat "$out.exit")
    set -- $t
    checked=$(grep -o '"checked":[0-9]*' "$out.json" | cut -d: -f2)
    mism=$(grep -o '"mismatches":[0-9]*' "$out.json" | cut -d: -f2)
    echo "$label,$i,$1,$2,$3,$code,$checked,$mism" >> timings.csv
  done
done
echo done > run-economics.done
