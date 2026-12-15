set -e
. receipts/al-env.sh
R=preq,across,fan1,fan4,fan16,joint3,joint30,util,safe,util192
L=load:receipts/al-select-a003/libraries.jsonl
mkdir -p receipts/al-dev-b-a001 receipts/al-dev-held-a001 receipts/al-dev-composed-a001
$F aligned .. receipts/al-dev-b-a001 b=populations/dev-b-7310101.jsonl 2 $H $R A,B0,B1,B2 1 $L
$F aligned .. receipts/al-dev-held-a001 b=populations/dev-b-7310101.jsonl,familiar=7310103,compositions=7310104 2 $H $R A,AB0,AB1,AB2 1 $L
$F aligned .. receipts/al-dev-composed-a001 b-composed=populations/dev-b-composed-7310102.jsonl 2 $H $R A,B0,B1,B2 3 $L
