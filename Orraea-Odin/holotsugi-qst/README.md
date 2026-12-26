# holotsugi-qst: four living bytes

A body of 32 one-bit cells, 8 wide and 4 high, that holds one byte, follows it while it changes, and mends itself. The 4 bytes are its entire memory between two sightings. It joins three earlier tiles:

- **Holo**: the byte is spread over the whole sheet and read back by resemblance. Records can lie on top of each other and be taken away again.
- **Kintsugi**: all cells follow one rule and see only a few others. The sheet repairs itself.
- **QST**: noisy sightings arrive, the true value sometimes changes, and the body has to hold on through noise and still follow a real change.

Odin core only, whole numbers only, no division, no allocations in any step. Status: proposed / HOLD. Reviewed only by the AI that wrote it.

**See it live:** open `demo/holotsugi-qst.html`.

## The law

The four cells of every T add up to an even number: `(x-1,y) + (x,y) + (x+1,y) + (x,y+1)`. All edges are closed.

- 1 byte is free, 3 bytes are its echo: 256 legal sheets, any two at least **12 of 32** cells apart. Of all local laws in a 3 x 3 window with 8 free bits (`trials/laws`, every twist of the edges), none does better; one other ties.
- From the T follow **280 laws of four cells**, 35 for every cell. The body listens to 13 per cell, in four shapes. That was the discovery that made it work: with the four T alone a cell knows too little (last column of the table below).
- The sum of two legal sheets is legal, and the rule does not notice a legal sheet on top.

## The rule

Every cell counts broken laws: `p` in the body around it, `q` in what it sees.

- **It sees the value it has:** stay.
- **It sees something else:** follow if `q <= max(p, 4 - p)`. That is: if what I see is no more broken than I am; and if all is well around me, I am curious enough to forgive four.
- **Eyes closed:** turn over if more than half of my 13 laws are broken.
- **Cells known to be lost:** come back from any law whose other three cells are there.

## Healing (exhaustive, all 4,294,967,296 sheets by symmetry)

| damage | result |
|---|---|
| any 1, 2 or 3 wrong cells | always heals with closed eyes |
| 4 wrong cells | 35,600 of 35,960 heal (99.0 %) |
| 5 wrong cells | 169,536 of 201,376 heal (84.2 %) |
| 6 wrong cells | 390,240 of 884,112 heal (44.1 %) |
| any 5 wrong cells | always read correctly by resemblance, which looks at the whole sheet |
| any 11 lost cells | always grow back, all 75,973,189 sets with a given cell tried |
| 12 lost cells | all but the 48 sets that are exactly a legal sheet, which nothing could bring back |
| 24 lost cells, one row left | always grow back, whichever row |

Eleven is the most that any body with this distance can promise, and the local rule reaches it. The four T alone promise eleven lost cells too, but leave more sets of twelve open (30 instead of 18 with a given cell), and with closed eyes they heal only one wrong cell for sure. Wrong cells are harder: the best possible promise is five, and healing alone promises three. Badly damaged sheets may settle in a wrong legal sheet, stop in a broken one, or never come to rest; the counts are in `receipts/`.

## Following a changing byte

200 sightings per episode, 100 episodes, every sighting has each of its 32 signs wrong with the given chance. A new byte every 20, 50 or 200 sightings. Everybody gets the same bytes and the same wrong signs. No rule and no constant was chosen on these streams. Right answers in percent, average over the three speeds:

| noise | **body, 4 B** | latest sighting, 0 B | four copies, own rule, 4 B | ordinary program, 4 B | body that knows how sure it is, 8 B | two QST-V3, 176 B | QST-V3's rule for 256 guesses, 520 B | only the T, 4 B |
|---|---|---|---|---|---|---|---|---|
| 0 % | **100.0** | 100.0 | 100.0 | 100.0 | 100.0 | 100.0 | 100.0 | 100.0 |
| 5 % | **99.9** | 99.9 | 98.8 | 100.0 | 99.2 | 100.0 | 100.0 | 98.9 |
| 10 % | **99.3** | 98.2 | 97.9 | 99.9 | 98.1 | 99.7 | 100.0 | 97.3 |
| 15 % | **97.9** | 88.7 | 96.4 | 99.6 | 96.8 | 98.7 | 99.7 | 95.0 |
| 20 % | **94.8** | 68.5 | 92.9 | 98.2 | 94.8 | 97.1 | 98.8 | 91.5 |
| 25 % | **89.7** | 43.3 | 85.6 | 93.1 | 91.8 | 94.9 | 97.4 | 86.2 |
| 30 % | **79.8** | 22.3 | 71.5 | 76.4 | 86.5 | 90.1 | 94.5 | 73.3 |
| 35 % | **60.0** | 9.0 | 48.0 | 50.8 | 74.7 | 78.9 | 86.4 | 40.1 |
| 40 % | **22.1** | 3.0 | 21.0 | 25.3 | 41.8 | 63.1 | 71.6 | 9.6 |
| 45 % | **2.9** | 0.7 | 4.7 | 5.5 | 5.6 | 30.8 | 38.7 | 1.5 |
| **all** | **74.6** | 53.4 | 71.7 | 74.9 | 78.9 | 85.3 | 88.7 | 69.3 |
| noise that jumps (5↔35, 10↔30 %) | **84.5** | 57.3 | 78.9 | 84.8 | 89.6 | 91.8 | 94.8 | 77.0 |

Of a sighting read alone there is a second version, the four copies by majority: 32.7 % right overall.

**Where it wins.** Clearly (more than three standard errors over paired episodes) better than the latest sighting at every speed from 15 to 35 % noise and whenever the noise changes on the way; clearly better overall than four copies of the byte with a trained cell rule of their own. Overall it is level with an ordinary program that spends its 4 bytes on answer, challenger, evidence and noise estimate: the difference is not clear in either direction.

**Where it loses.**

- With little noise and fast changes the latest sighting alone is better (5 %, change every 20: 19,940 against 19,986 of 20,000).
- With changes every 20 sightings the four copies are better from 20 % noise up (at 30 %: 13,021 against 11,655 of 20,000), and at 45 % at every speed. The body wins overall because it is much better when changes are rarer and when noise is low.
- The ordinary 4-byte program is better up to 25 % noise with changes every 20 or 50, and from 30 % with changes every 200 (at 40 %: 11,183 against 6,501), because it can count evidence over time. In between, at 30 and 35 % with changes every 20 or 50, the body is better.
- More memory helps. One more bit per cell (8 bytes): 78.9 % instead of 74.6 %, though not at low noise. QST-V3 as sealed and its rule on all 256 guesses are clearly better at most noise levels; that is what 176 and 520 bytes buy.

## What state it really uses

Four bytes, nothing else. There is no hidden flag for "nothing seen yet": the caller says whether a sighting is the first one (`START`), otherwise an empty body simply holds the byte 0. Reading needs no memory afterwards. Receipts and the snapshot chain are bookkeeping around it, and `REGROW` needs to be told which cells are lost; that mask comes from outside.

## Use

```odin
body := hq.Body(first_sighting)
body = hq.see(body, sighting)          // one sighting
body = hq.rest(body)                   // one beat with closed eyes
byte, misses := hq.read(u32(body))     // 256 on a tie
body, still, _ = hq.regrow(body, lost) // lost: mask of missing cells
body = hq.add(body, other)             // lay a byte on top; again to take it away
```

`act` does the same with a sealed 64-byte receipt; `cold/` stores the chain of receipts and replays it on loading.

## Limits

- One byte. The body holds the sum of all records laid on it, not each of them; telling them apart needs to know all but one.
- "Local" means 13 laws in four shapes. They reach four cells to the side and two rows up or down, which on so small a sheet is everywhere. Only the T is a law of near neighbours.
- The search for the 13 laws and the rule was larger than the search for the rivals' constants (all 4,095 choices of shapes against a climb over all 50-entry tables for the copies and a grid for the others). It was done on other streams than the ones reported.
- Noise hits every sign independently. Noise aimed at the body was not tried.
- It is a small error-correcting code with a cell rule. "Living" describes how it looks and heals, nothing more.

## Files

`src/` the body and its rivals, `cold/` snapshots, `cli/` gates and timing, `tests/` cell-by-cell definitions, `oracles/` an independent Python checker with other methods and a check of the rule in the page, `trials/` the searches and the deliberate faults, `demo/` the page. `build-holotsugi-qst.ps1` builds and checks everything and seals the receipt and the manifest; it needs Odin, Python with numpy, and Node.
