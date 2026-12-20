set -e
. receipts/al-env.sh
R=preq,across,fan4,joint3,util,safe
L=load:receipts/al-select-a004/libraries.jsonl
mkdir -p receipts/al-b-a001 receipts/al-held-a001 receipts/al-composed-a001
$F aligned .. receipts/al-b-a001 b=populations/eval-b-7320101.jsonl 2 $H $R A,B0,B1,B2,B3,B4 1 $L
$F aligned .. receipts/al-held-a001 b=populations/eval-b-7320101.jsonl,familiar=7320103,compositions=7320104 2 $H $R A,AB0,AB1,AB2,AB3,AB4 1 $L
$F aligned .. receipts/al-composed-a001 b-composed=populations/eval-b-composed-7320102.jsonl 2 $H $R A,B0,B1,B2,B3,B4 3 $L
