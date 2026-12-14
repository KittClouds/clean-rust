# Development only: every set here was already scored in rung II or earlier.
set -e
. receipts/cr-env.sh
$F bodies .. receipts/cr-bodies-a001 none 1 $H receipts/al-select-a004/libraries.jsonl $S4 $FAM $COMP
$F measure .. receipts/cr-screen-fit-a001 b=populations/score-b-7320001.jsonl,b2=populations/score-b-7320002.jsonl,b3=populations/score-b-7320003.jsonl,b4=populations/score-b-7320004.jsonl 2 $H $LIBS $RULES $SRC_B
$F measure .. receipts/cr-screen-fit-a001 familiar=$FAM,compositions=$COMP 2 $H $LIBS $RULES $SRC_A
$F measure .. receipts/cr-screen-dev-a001 b=populations/eval-b-7320101.jsonl,composed=populations/eval-b-composed-7320102.jsonl,composed2=populations/dev-b-composed-7310102.jsonl 2 $H $LIBS $RULES $SRC_B
$F measure .. receipts/cr-screen-dev-a001 familiar=7320103,compositions=7320104 2 $H $LIBS $RULES $SRC_A
