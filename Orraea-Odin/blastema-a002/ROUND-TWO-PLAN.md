# Round two: the plan

Written on 2026-12-26 after round one was judged and before any cell of round two was grown.

**What round one said.** On fresh worlds the cell with the third feeling MOVED did worse than the cell without it (-0.38
points), although it had done better on the lives that chose the champions. A separate probe (not on the final lives) showed
why: keys moved on an exact beat, training knew only five paces, and the cell had learned the beat of ten. It scores 99.8% at
pace 10 without noise, and no better than its rival at paces 9 and 11.

**What changes.**
- Keys stay for irregular times: 1 to 2 x pace - 1 ticks, all equally likely. The mean is the pace.
- 512 training worlds drawn at random: noise 0 to 40%, pace 8 to 200, in place of 90 on a grid.
- New lives everywhere (seeds 50 to 58). Round one's final lives are not used again.
- The feelings themselves do not change.

**Who grows.** plain, moody, moodymoved, moodyfake, stem, stemnews, stemmoved, stemfake, stemtold. All stem cells start from
round one's `stem`, all moody ones from round one's `moody`, plain from round one's `plain`; a new feeling begins without a say.
Each gets four climbs (seeds 1 to 4) and then two more (5 and 6) from its own best, 800 tries a round each. The best on the
choosing lives is the champion.

**What counts.** The champions are judged once on 4,096 fresh lives. The third feeling has earned its place if `stemmoved`
beats both `stem` and `stemfake` by more than three standard errors. `stemtold` shows how much there was to win. Whatever
comes out is reported, and there is no round three in this package.
