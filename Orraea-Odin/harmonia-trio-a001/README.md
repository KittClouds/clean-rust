# harmonia-trio-a001: no organ is perfect alone

[Harmonia](../harmonia-invents-a001/README.md) sits between damaged wires and a tile she has never met, and finds rules that undo the damage. Three things lie outside her scope: a rule too long to say, a mix-up without any
rule, and a wrong word that is as proper as the right one. Here two other tiles of the house, imported unchanged, help where she ends:

- **[Ferryman](../ferryman/README.md)** brings things to places at the least cost, with proof. Here: every wire to the place where it fits best.
- **[Prismatic](../prismatic/README.md)** picks the test that parts the possible worlds best. Here: the moment about which to ask the speaker "what did you say just then?"

Standing: proposed, HOLD. Checked by the AI that wrote it, by nobody else.

**To play:** open `demo/harmonia-trio.html`. Mix up the wires, and send a friend to rest.

## What is new, and what it costs

She may ask, at most 8 times in a life. **She never had that before.** So the gain has two sources, new organs and new information, and the controls keep them apart.

Neither friend can work without her. Ferryman needs to know what the words are, and a leak spoils every wire he sorts. What makes the chain possible: *in how many lamps two moments differ does not depend on which plug is where.*
So she can hear that a leak is gone while the plugs are still a muddle. Then he sorts. Then many orders sound equally proper, and Prismatic's questions choose. Ferryman sorts again with each answer.
An answer speaks only for ideas that were there before it, because he makes his orders fit the answers he knows.

## Results (percent of words right, 22 tiles, 20 worlds, 1,760 lives)

| worlds | her organs only | Harmonia alone | + Ferryman | + Prismatic | the two without her rules | **all three** | harm taken away | questions |
|---|---|---|---|---|---|---|---|---|
| nothing she could mend | 79.0 | 78.7 | 78.5 | 78.7 | 79.6 | **79.1** | 79.0 | 4.5 |
| short rules | 20.6 | 66.3 | 59.6 | 84.3 | 46.4 | **85.9** | 94.7 | 4.5 |
| long rules | 20.3 | 26.0 | 27.1 | 35.1 | 79.6 | **80.8** | 94.4 | 5.8 |
| no rule, plugged in by lot | 42.6 | 42.2 | 35.4 | 43.6 | 82.3 | **83.6** | 94.3 | 5.4 |
| **by lot, and a rule on top** | 5.8 | 6.2 | 7.6 | 6.7 | 11.4 | **59.5** | 96.2 | 7.4 |
| meant to be beyond them | 23.6 | 25.2 | 23.9 | 25.6 | 24.6 | **29.0** | 94.9 | 6.7 |
| all | 28.3 | 38.5 | 36.8 | 43.8 | 47.9 | **68.7** | 92.7 | 5.8 |

The fifth line is the lab law in one row. No pair gets past 12 %, all three reach 59.5 %. In the other lines a pair is nearly enough: the third adds 1 to 2 points.

**Controls**

| | all worlds | by lot, and a rule on top |
|---|---|---|
| all three | 68.7 | 59.5 |
| the moments to ask about drawn by lot | 66.4, and 6.5 questions instead of 5.8 | 57.2 |
| the same answers, but no listening | 36.4 | 16.5 |
| one answer in eight is wrong | 61.6 | 50.1 |

So Prismatic's choice is worth 2.3 ± 1.0 points and 0.7 questions. *That she asks* matters much more than *what about*. For plain plugs by lot the bare answers alone already give 65 %, more than she had with all her listening.

**Each question** (four worlds, other dice): none 41 %, two 58 %, four 78 %, eight 86 %, sixteen 88 %.

**Predictions**, written before (`PLAN.md`): 7 of 10 held. Failed: without a question Ferryman gave 35.4 % for plugs by lot, not below 35. Where nothing is wrong she asked 4.5 questions, not fewer than 4. And the worlds "beyond them"
were not quite beyond them: +5.4 points.

## Whom I asked first

The owner named three tiles and said: do not go with my picks, check.

- **Quantum Mind Eye** takes no input. There is no socket for her wires.
- **Jester V2** wants all 64 answers of a box with six switches before it says anything. She may ask eight. Its spirit, asking instead of guessing, is exactly what was missing.
- **Glasswing (Phoenix, wing V3)** fits and was really tried, on toys (`receipts/audition.txt`). It learns from answers alone and needs no idea of what went wrong. Plugs by lot: 58 % after 8 answers, 89 % after 64, 92 % after 256; the trio had
  93 % with 4 questions. Behind a leak it stays near 50 %. Between 256 and 512 answers it falls to about 20 %. I do not know why, and it may be how I used it.

## Their scope, together

- **One wire for each word** (two strikes, lanes): any muddle gives proper words, and eight answers cannot place sixteen wires. 13 % for plugs by lot, against 88 % for the other twenty tiles.
- **By lot, then checkered**: only 20 %. It was never practised. The weakest of the five double harms.
- **Many words on few wires**: with 64 words on 15 wires nearly every muddle keeps distances like theirs, and she does not hear a rule through it.
- **The harm in the other order** (leak first, then the lot) is hers to solve only by chance: 14 %.
- **Nearly right ideas**: four right answers are few. In 28 of 1,760 lives she ended worse than alone by a point or more, in 8 by ten or more. In the page, "plugged in backwards" sometimes shows it.
- **She stops asking too early** when a half-sorted order is two answers ahead: 84 lives ended with a turned-down idea and questions left. Found after the judging, left as it is.
- She may ask about the past and is told the truth. A world that does not answer is Harmonia's old world.
- Time: Ferryman is called 687 times in a life. Fine for a repair, too much for every tick.

## Files

`src/friends.odin` ideas and how the world decides · `src/sorter.odin` Ferryman's part · `src/blind.odin` hearing a rule through a muddle · `src/together.odin` the table for three · `cli/worlds.odin` the worlds, fingerprinted before the rest was
written · `cli/audition.odin` Glasswing's try · `cli/judge.odin` the judging · `oracles/tables.py` every figure here, printed in `receipts/tables.txt` · `oracles/page_replay.js` the page against the library · `INSPECTION-AND-CLEANUP.md` faults
found and what stays open.

`build-harmonia-trio-a001.ps1` builds, judges again, checks and seals; `-VerifyManifest` only compares files.

## A sister with the same idea

[`harmonia-friends-a001`](../harmonia-friends-a001/README.md) began as my draft of this package. While I was still practising, another agent of the house continued in that folder, judged it with other dice, sealed and registered it. I left
it untouched and finished here. It has the same four source files in an earlier state (3 instead of 4 answers make her sure). Its 1,760 lives gave 68.9 % for all three, 59.6 % for the double harms and 10.6 % for the best pair there. So the
result was found twice with different dice, but not by independent code.
