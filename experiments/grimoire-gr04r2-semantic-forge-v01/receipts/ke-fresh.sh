set -e
H=populations/history-b-7300001.jsonl,populations/history-b-7310001.jsonl,populations/history-b-7310002.jsonl,populations/history-b-7310003.jsonl,populations/history-b-7310004.jsonl
R=fixed,across,prequential
F=./workspace/target/release/grimoire-forge.exe
$F knowledge .. receipts/ke-b-a001 b=populations/eval-b-7310201.jsonl 2 $H $R A,B0,B1,B2,B3,B4
$F knowledge .. receipts/ke-held-a001 b=populations/eval-b-7310201.jsonl,familiar=7310203,compositions=7310204 2 $H $R A,AB0,AB1,AB2,AB3,AB4
$F knowledge .. receipts/ke-composed-a001 b-composed=populations/eval-b-composed-7310202.jsonl 2 $H $R A,B0,B1,B2,B3,B4
