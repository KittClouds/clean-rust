# Inspection and cleanup, toobgel-a001

Built and inspected by one AI (Claude Code, Opus 5.6). Nobody else has reviewed it.

## Looked at before building

The sources, readmes and studies of `tubulina`, `tubulina-v2`, `perfect-cell-a001` and `morphogenesis-relevance-a002`. No code was taken over. The parents are imported
only by `cli/instruments.odin` and one test, to stand beside them; the build first checks that their files are the sealed ones.

## Faults found and mended

1. **Three eyes were blind to three hits.** One triple in 500 was made *worse*. Reason: three places a third of the line apart add up to nothing in every eye whose
   exponent is not a multiple of 3 (the cube roots of one). Five places have the same trouble with 5. Now four eyes, 1, 19, 27, 15, chosen so that no set of up to five
   hits at one moment is invisible, and no set of up to three looks like a hit on the shadow itself. All sets were gone through, not a sample.
2. **A hurt word was copied before it was healed.** Found because prediction 4 of the first judging failed (300 wrong words). `ask` and `say` now look first. The whole
   judging was done again on new dice. The first one is kept in `receipts/first-judging/`.
3. **The choir always reached 100 %**, because I had pumped only the lowest mode. The parents pump all of them. So does it now, and it gives 57.3 % where v2 gives 57.6 %.
4. **The shadow of the wave used the mirror image where it needed the inverse.** The 13th roots of one are real numbers modulo this prime. Found by the unit tests.
5. **"Goo does not hear hunger" still let the odd crumb go to the hungry side**, which made the organ look far less important than it is. Now it is really off.
6. **The judge counted right words that came twice as "wrong".** Left as it is, because the judging was over, but taken apart in `trials/twice_or_changed.py`: 0 changed words,
   223 repeated ones for ToobGel. Words that come twice never count as right a second time.

## Tried and thrown away

Growing only from seeds, ways that go around scars, wishes that run ahead only without hunger. All made it worse or did nothing. Figures for the first two in PLAN.md.

## Predictions

First judging: 7 of 8 held; the fourth failed (fault 2). Second judging: **the first prediction failed by a little** (90.3 %, I had said 91 or more). The other seven held.
Patience, the habit that came in between, is worth 0.7 points on the judged dice and not the 1.1 of the practice.

## Trying to prove it wrong

- *Is the comparison with plain tubes fair?* They are my own picture. They have the scentless straight way, tubes that stay, and wishes, feeding and healing like ToobGel.
  They fail where goo is short, because straight ways cost more and nothing comes back. In the calm they are as good.
- *Do the ways of living meet the same world?* Yes: the weather and the talkers have their own dice and never hear what the tubes do.
- *Does the scent know something it should not?* No. A place reads its four neighbours only. A word knows its station's number and the mark on the ground where it stands.
- *Global knowledge:* the words of the whole sheet lie in one wall with one shadow. That is one organ for the whole body, not one for each place.
- *Is the shadow protected?* No, one of its four parts at a time may be hit; two at the same tick would be lost. In the judged worlds only the wall is hit, never the shadow.
- *Floats:* none in `src/`. The build looks for them.

## Open

- Two hits at different moments, up to 64 ticks back, are tested by lot only.
- How much could be done in famine at best is not known. The ideal way costs nothing and is no real bound.
- Scars do not pay in any judged world.
- One review, by the one who built it.
