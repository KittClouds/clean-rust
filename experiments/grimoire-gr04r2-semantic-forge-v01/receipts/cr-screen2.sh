# Development only. Adds the plain body, and the first environment's and accumulated bodies on B tasks.
set -e
. receipts/cr-env.sh
$F bodies .. receipts/cr-bodies-a002 none 1 $H receipts/al-select-a004/libraries.jsonl $S4 $FAM $COMP
L2=receipts/cr-bodies-a002/libraries.jsonl
R2=preq,util,joint3,archive,plain
ALL=$SRC_B,$SRC_A
$F measure .. receipts/cr-screen-fit-a002 b=populations/score-b-7320001.jsonl,b2=populations/score-b-7320002.jsonl,b3=populations/score-b-7320003.jsonl,b4=populations/score-b-7320004.jsonl 2 $H $L2 $R2 $ALL
$F measure .. receipts/cr-screen-fit-a002 familiar=$FAM,compositions=$COMP 2 $H $L2 $R2 $SRC_A
$F measure .. receipts/cr-screen-dev-a002 b=populations/eval-b-7320101.jsonl,composed=populations/eval-b-composed-7320102.jsonl,composed2=populations/dev-b-composed-7310102.jsonl 2 $H $L2 $R2 $ALL
$F measure .. receipts/cr-screen-dev-a002 familiar=7320103,compositions=7320104 2 $H $L2 $R2 $SRC_A
