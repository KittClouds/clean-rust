# Theseus mends with every hand (theseus-a004)

[theseus-a003](../theseus-a003/README.md) was a computer whose healing rule is data: every cell carries it, it breaks, and the neighbours
mend it. It had one weak spot. If a cell could write to two neighbours each time it woke instead of one, a greedy **cancer**, a program
that copies itself over its neighbours, used both hands, the healer used one, and the cancer won.

This is a new healing rule that uses every hand. It was to be a *clean* rule: nothing in it knows about cancers, hands or special cases.
It has 92 instructions, the old one had 95.

- **With four hands it does what it was made for.** At 1% the old rule is lost within a hundred moments. The new one is still right after
  3,000 at 2%.
- **It is not better everywhere.** With one hand the old rule is the better one, and it lives longer with one hand than the new one does with four.
- **It is not the best answer to cancer.** [AEGIS](../theseus-aegis-a001/RESULTS.md), made by another agent at the same time, beats all of
  my cancers at rates where this rule loses. See below.

Try it: open [demo/theseus.html](demo/theseus.html), wait for the answer, then choose the old healing rule.

## The rule

> For every word of the body: ask 32 cells. If more than half agree, believe them, and hand your body to each that does not.
> If not, leave the word as it is. Then compute.

That is all of [healer.rule](rules/healer.rule). Its own instructions are words like the others.

Two things changed against a003:

- **Mend everyone who is wrong, there and then.** The old rule remembered the *last* neighbour that disagreed and mended that one. Finding
  five broken cells, it left four.
- **Be sure first, then act.** Only a cell that has counted more than half on its side hands anything over. My first version acted while
  it was still counting. Then every cell that was fooled spread the lie with all its hands, and cells with a good rule but
  lying values won at 5%. Being sure first cured that.

One special treatment of a003 is gone as well: it wiped what it had heard about other places when it was unsure. Leaving the word alone
does as well.

## Old rule, new rule, the same enemy

How long a small machine (four places, 2,304 cells) stays right with the worst cancer I have, five seeds each, watched for 3,000 moments:

| Rule | 1% | 1.5% | 2% | 2.5% |
|---|---|---|---|---|
| new, four hands | **5 of 5** | **5 of 5** | **5 of 5** | **3 of 5**, lost at 620, 820 |
| old, four hands | **0 of 5**, lost at 50, 50, 50, 90, 100 | **0 of 5**, lost at 30, 30, 30, 40, 40 | **0 of 5**, lost at 20, 30, 30, 30, 30 | **0 of 5**, lost at 20, 20, 20, 20, 20 |
| new, one hand | **5 of 5** | **2 of 5**, lost at 100, 500, 650 | **0 of 5**, lost at 40, 70, 90, 90, 90 | **0 of 5**, lost at 30, 30, 30, 30, 30 |
| old, one hand | **5 of 5** | **5 of 5** | **5 of 5** | **5 of 5** |

The same with the number of hands, over 40 moments after the answer, three seeds each:

| Hands | new, 0.5% | new, 1% | new, 2% | new, 3% | old, 0.5% | old, 2% |
|---|---|---|---|---|---|---|
| 1 | 3 of 3 | 3 of 3 | 2 of 3 | 0 of 3 | 3 of 3 | 3 of 3 |
| 2 | 3 of 3 | 3 of 3 | 3 of 3 | 0 of 3 | 3 of 3 | 3 of 3 |
| 4 | 3 of 3 | 3 of 3 | 3 of 3 | 2 of 3 | 3 of 3 | 0 of 3 |
| 8 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 0 of 3 | 0 of 3 |
| 16 | 1 of 3 | 0 of 3 | 0 of 3 | 0 of 3 | not tried | not tried |

**Four hands save the new rule and kill the old one.** With sixteen the cancer wins. A cell is asked by 32 others. My reading is that a cancer
is lost while many more cells watch it than it can strike before one of them wakes, so eight hands still hold and sixteen do not. That
is an explanation, not a proof. With two hands the old rule holds against this cancer. It was the greedy one that beat it there (see a003).

**Why is the new rule worse with one hand?** It always gives its hand to the first cell that disagrees. If that one is dead or behind a bad wire, it
does so every time, and the others wait. In a lab check with one hand at 2%, five of five machines were lost. Without dead cells none was, and
with good wires one was. So this is likely the cause. Beginning to ask at another cell each time should help. I have not tried it.

## The enemy was bred, not only written

My own cancers were a weak test, so [trials/breed](trials/breed/main.odin) breeds them: it changes a cancer at random and keeps what does
more harm. It did two things I had not expected.

- **Rewarded for damage, it bred an illness that does not kill.** The *scribbler* spoiled more cells while it was bred, but never won. In
  the table below it does not even spoil more than the others.
- **Rewarded for winning, it found a trick.** The *bred* one hands over only the first twelve words of its rule, where its instructions
  are, and leaves the rest of the victim alone. Written out cleanly, with six words, this is the *thrifty* cancer. It is the worst I have,
  so **all other tables use it**.

Ten seeds each (scribbler three), four hands, over 40 moments after the answer:

| Came through (broken rules at the end) | 2% | 3% | 4% | 5% |
|---|---|---|---|---|
| [greedy](rules/greedy.rule), strikes everyone it asks | 10 of 10 (5%) | 10 of 10 (7%) | 10 of 10 (9%) | 9 of 10 (14%) |
| [quiet](rules/quiet.rule), strikes only those who are not its kind | 10 of 10 (5%) | 10 of 10 (8%) | 0 of 10 (80%) | 0 of 10 (100%) |
| [thrifty](rules/thrifty.rule), and only with six words | 10 of 10 (5%) | 8 of 10 (13%) | 0 of 10 (85%) | 0 of 10 (100%) |
| [bred](rules/bred.rule), as it came out of the breeding | 10 of 10 (5%) | 8 of 10 (13%) | 0 of 10 (86%) | 0 of 10 (100%) |
| [scribbler](rules/scribbler.rule), bred for damage | 3 of 3 (4%) | 3 of 3 (7%) | 3 of 3 (8%) | 3 of 3 (11%) |

The breeding was short (243 tries for the best one) and always started from a cancer of mine. A worse one may well exist.

## A better rule against cancer

While this was being built, another agent (Antigravity, Gemini) published [AEGIS](../theseus-aegis-a001/RESULTS.md), 94 instructions for the
same physics. It never votes on its own rule, counts only voices that carry the same first word, tests every wire with one word
before handing over a body, and patrols further away than it votes. Its author had not tried it against an enemy made for the purpose.

I put its rule into this world, with the greedy, the thrifty and the bred cancer, one hand and four, at 2%, 3% and 4%: **54 of 54** machines
held for 200 moments. At 4% mine is lost to the thrifty and the bred one every time. This was a lab check on small machines, run
once from a changed copy, and is not part of the sealed results. My cancers were bred against my rule, not against that one.

What speaks for the rule here is that it is plain: ask, count, and mend everyone who is wrong. It votes on its own instructions too, so a
running machine can be given another law by majority. According to its author, AEGIS gave that up.

## Results

The physics is the one of a003: sixteen ordinary instructions that know nothing about healing. Two numbers differ from a003: a cell has **four
hands**, and it falls asleep after 200,000 instructions instead of 40,000, because handing bodies over again and again to cells
that cannot be reached takes time.

"At 2%" means: a cell is struck with chance 2% each time its turn comes, a waking ends in damage with chance 2%, each wire between two
cells brings only lies for a whole waking with chance 2% (also what is handed over), and 2% of the cells are dead for good. In
addition one cell in ten is damaged at the start and an 8 x 8 meteor goes through everything every 50 moments.

### Big sums at 2% with everything above

| Sum | Damage | Cells | Cells struck | Moments | Answer |
|---|---|---|---|---|---|
| 2^200 | thrifty cancer | 151,488 | 4,821,514 | 911 | right |
| 3^120 | liars that all agree, rule reversed bit by bit | 103,680 | 2,213,845 | 578 | right |
| 2^150 | good rule, lying values | 114,048 | 2,729,793 | 660 | right |
| 3^100 | blank | 86,400 | 1,727,322 | 537 | right |
| 2^150 | random junk | 114,048 | 3,019,616 | 743 | right |

All held their answer for 100 moments more. Machines that had to hold 4096 for 4,000 moments at 2% did so with junk, blank cells, liars and good rules with
lying values (liars ahead or behind: 400 moments, they take long to run). **With the cancer the answer was lost**: the machine finished at moment
58 and a place was mostly wrong from moment 1,130. At 1% it held for all 4,000. One seed each.

### How much it takes

The highest rate, in steps of half a percent, at which three seeds came through for 60 moments after the answer (2^6). Each row keeps the damage of the rows above.

|  | Junk | Blank | Liars | Good rule, lying values | Cancer |
|---|---|---|---|---|---|
| Only cells fail | 32% | 32% | 35.5% | 37% | 32% |
| and wires lie | 18% | 13% | 13% | 13.5% | 4% |
| and cells are dead | 12.5% | 8% | 9.5% | 9.5% | 2.5% |
| and the start is a tenth wrong | 13% | 8.5% | 10% | 10% | 2% |
| and meteors | 12.5% | 7% | 9% | 9% | 2% |

Liars who claim to be ahead or behind were tried in the last row only: 7% and 7%. Compared with a003 (one hand, its own cancer, another sum) the other kinds of damage may now
be 1.1 to 2.3 times as frequent (last row), but the cancer only about half. The trials are not the same, so this is only a guide.

Fresh seeds, everything above at once, 60 moments after the answer:

|  | 2% | 3% | 4% | 5% | 6% | 7% |
|---|---|---|---|---|---|---|
| Random junk | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 |
| Blank | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 9 of 10 |
| Liars that all agree, rule reversed bit by bit | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 |
| Good rule, lying values | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 | 10 of 10 |
| Thrifty cancer | 10 of 10 | 7 of 10 | 0 of 10 | 0 of 10 | 0 of 10 | 0 of 10 |
| Liars, ahead | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |
| Liars, behind | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |

### One meteor

A single square hole through every sheet, everything else failing at 2%, one seed:

| Hole | Share of the machine |  |
|---|---|---|
| 8 x 8 | 11% | heals, all kinds |
| 10 x 10 | 17% | heals, all kinds |
| 12 x 12 | 25% | heals, except thrifty cancer |
| 14 x 14 | 34% | heals, except thrifty cancer |
| 16 x 16 | 44% | heals, except thrifty cancer |
| 18 x 18 | 56% | heals, except good rule with lying values and thrifty cancer |
| 20 x 20 | 69% | heals only: random junk |

More than half of the copies of the rule can go at once, as in a003. The cancer uses a hole much better than anything else does.

### Every possible slip

Each of the 2,304 bits of the rule, the list and the table was flipped in turn, the same slip in every cell that failed, at 3% of everything. **2,304 of 2,304 healed.** The sheets here are 12 x 12.

### Changing the law while it runs

The same rule, written in other words, is put into a share of the cells at the start. Nothing else fails.

| Share with the new wording | Places that carry it in the end | The sum |
|---|---|---|
| 10% | 0 of 7 | right |
| 30% | 0 of 7 | right |
| 40% | 0 of 7 | right |
| 45% | 1 of 7 | right |
| 50% | 4 of 7 | right |
| 55% | 7 of 7 | right |
| 60% | 7 of 7 | right |
| 70% | 7 of 7 | right |
| 90% | 7 of 7 | right |

As in a003: beyond half, the running machine takes the new law and keeps its sum. Well below, the new wording is cured like an illness. Near half each
place decides for itself: at 45% one of seven went over.

### Without mending others

The same machine with one word changed, so that cells write their body only over themselves:

| Damage | Broken rules at the end, nothing fails after the start | without mending others | At 1% of everything | without |
|---|---|---|---|---|
| random junk | 0 | 451 | right | lost |
| blank | 0 | 271 | right | lost |
| liars that all agree, rule reversed bit by bit | 0 | 271 | right | lost |
| thrifty cancer | 0 | 2880 | right | lost |
| good rule, lying values | 0 | 0 | right | right |

Out of 2,880 cells. Cells with a good rule and lying values need no hands: each of them mends its values by itself.

## What still is a limit

- **Nothing lasts for ever with this cancer at 2%.** A machine can be fine for a thousand moments, and then a colony gets a foothold and wins. Trials of
  60 moments near the limit do not show this. Read every "came through" with its time.
- **Hands.** The number of hands is a law of this world, and with sixteen the rule fails. A cancer that could reach
  everything at once cannot be beaten by cells that ask 32 others.
- **There is always a bottom.** Something has to carry out the instructions. Here it knows nothing about healing.
- An instruction is never carried out wrongly half way: a waking that goes wrong ends in a wholly damaged cell instead.
- Exploratory, AI-only review, nobody else has checked it. Healing is measured, not proved.
- Sheets of 24 x 24 with joined edges. Cells differ in speed by at most three times.
- Healthy cells are worked out by a shortcut, and endless loops of broken cells are not carried out to the end. Both give the same result
  as running everything: tests compare them, and the Python replay runs every single instruction.
- I did not search for published work. Voting on a sheet is Toom's idea, machines that keep themselves alive in noise are Gács's,
  programs that fight over a memory are known from Core War, and breeding such programs from Tierra.

## Running it

`build-theseus-a004.ps1` builds, runs the tests and the study twice, replays small machines in Python and plants 32 faults.
`-VerifyManifest` checks the files. The table of long
lives comes from one run of 44 minutes ([receipts/life.json](receipts/life.json)); the build repeats 32 of its 80 trials and compares. The study alone: `theseus.exe outdir [full|quick|replay] [threads] [part]`. Breeding:
`odin run trials/breed -o:speed -- out.rule 0 243`.
