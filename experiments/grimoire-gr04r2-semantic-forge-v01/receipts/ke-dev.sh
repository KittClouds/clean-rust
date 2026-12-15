set -e
H=populations/history-b-7300001.jsonl,populations/history-b-7310001.jsonl,populations/history-b-7310002.jsonl,populations/history-b-7310003.jsonl,populations/history-b-7310004.jsonl
R=fixed,across,stable,prequential,smoothed
F=./workspace/target/release/grimoire-forge.exe
mkdir -p receipts/ke-dev-b-a001 receipts/ke-dev-composed-a001 receipts/ke-dev-held-a001
$F knowledge .. receipts/ke-dev-b-a001 b=populations/dev-b-7310101.jsonl 2 $H $R A,B0,B1,B2,B3,B4
$F knowledge .. receipts/ke-dev-held-a001 b=populations/dev-b-7310101.jsonl,familiar=7310103,compositions=7310104 2 $H $R A,AB0,AB1,AB2,AB3,AB4
$F knowledge .. receipts/ke-dev-composed-a001 b-composed=populations/dev-b-composed-7310102.jsonl 2 $H $R A,B0,B1,B2,B3,B4 3
