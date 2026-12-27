# harmonia-why-a001: why does she stop?

[Harmonia](../harmonia-invents-a001/README.md) sits between damaged wires and a neighbour who only hears clean words, and she may ask the speaker "what did you say just then?". In [harmonia-sure-a001](../harmonia-sure-a001/README.md) she simply
went on asking, and it hardly helped. The owner's idea: she should know **why** she stops, and tell five reasons apart.

**She can tell them apart, and it pays where she lacks something:** 58.6 → 76.0 % right in the worlds she practised for. **It costs where her own words would have done:** 80.0 → 71.4 % in the others, because she calls for help too early and does
not find the way back. Over all 70.3 → 73.5 %, with 7.4 questions a life instead of 9.8.

Standing: proposed, HOLD. Checked by the AI that wrote it, by nobody else.

**To play:** open `demo/harmonia-why.html`. Try a foreign tongue, and send her friends home.

## The five reasons

| She says | The sign she sees | What follows | Reason true, lives |
|---|---|---|---|
| I am sure | an idea foresaw words nobody had told her, worth 8 bits, and sounds right | wear it | 96 % of 874 |
| Nothing left to ask | all ideas left say the same | act | 100 % of 23 |
| Not worth another question | too little hangs on it, or the 16 questions are used up | act | 100 % of 43 |
| I have no words for this | her ideas keep failing, and there is no trace of order | stop | 85 % of 340 |
| I need somebody | her ideas keep failing, but she sees who could help | call | 62 % of 480 |

The last column is for ALONE, who may say it but call nobody. A reason counts as true if another way of living bears it out in the same life; `PLAN.md` says how. No sign uses the truth.

**Two friends.** *Tick-Tock* comes when neighbouring ticks differ much more than ticks two apart. Without knowing a word he brings the odd ticks to the even ones; Ferryman then sorts with leave to turn wires over. *Snapshot* comes when the same strange
pictures keep returning. He keeps a clean picture of each and asks what the most frequent one is called.

## Results (percent of words right, 1,760 lives, 22 tiles, 20 worlds)

| | asks until sure, 8 | the same, 16 | reasons, nobody may come | **reasons and friends** | the wrong friend comes | harm taken away |
|---|---|---|---|---|---|---|
| all | 69.0 | 70.3 | 63.4 | **73.5** | 60.1 | 92.3 |
| questions a life | 6.1 | 9.8 | 5.3 | **7.4** | 6.1 | |
| the nine practised worlds | 57.7 | 58.6 | 54.8 | **76.0** | 50.3 | 91.6 |
| the other eleven | 78.2 | 80.0 | 70.5 | **71.4** | 68.1 | 92.9 |
| by lot, then checkered | 20.0 | 23.7 | 5.3 | **84.7** | 5.3 | 96.1 |
| mirrored every other tick | 64.3 | 64.7 | 64.7 | **85.3** | 64.7 | 94.3 |
| a foreign tongue | 6.6 | 6.9 | 5.5 | **52.6** | 4.4 | 93.1 |
| leaking, then by lot | 12.7 | 11.4 | 7.9 | **43.3** | 4.6 | 96.2 |
| by lot, then adding up in time | 56.0 | 60.6 | 12.2 | **6.5** | 12.2 | 95.2 |

+3.1 ± 1.5 points against 16 questions; 274 lives better by ten points, 167 worse. With only 8 questions it is no gain (68.5 against 69.0). If each question costs ten words, reasons and friends are worth 678 words a life, asking until
sure 645 with 8 questions and 623 with 16. If one costs forty, the plain 8 are best (463, 456, 330).

**Predictions** (`PLAN.md`): 5 of 10 held. Failed: 4 to 11 points over all (3.1); 4 points with 8 questions (−0.5); within 1 where nothing is wrong (+1.2); NEEDS_A_FRIEND true in 70 of 100 (62) and NO_WORDS in 90 (85); the unpractised worlds
at most 1 point worse (6.7 worse than with 8 questions).

## Where she loses (looked at after the judging)

167 lives, 5.9 points (`receipts/after.txt`):

- **2.5 points: Tick-Tock could not help, and she did not go back.** When a word is added to itself in time, the wires also go to and fro at every tick. The sign is right, the friend is the wrong one, and her own idea, which was good, is gone.
- **1.8 points: she gave up after five questions.** Ferryman's sorting gets better with every answer. A run of misses can mean "no words" or "nearly there", and she cannot tell yet.
- **1.3 points: Snapshot was called for a world she could have learned.** Naming pictures reaches 46 % there, her own way 89 %.

A judge who always picked the better of the two ways would reach 79.5 %. So what is missing is a way back: keep her own ideas while a friend tries, and compare.

## Files

`src/why.odin` the reasons · `src/beat.odin`, `src/pictures.odin` the friends · `src/race.odin` the race of ideas, taken over from harmonia-sure-a001 · `cli/judge.odin` the judging · `oracles/tables.py`, `oracles/after.py` every figure here ·
`oracles/page_replay.js` the page against the library · `INSPECTION-AND-CLEANUP.md` faults found and what stays open.

`build-harmonia-why-a001.ps1` builds, judges again, checks and seals; `-VerifyManifest` only compares files.
