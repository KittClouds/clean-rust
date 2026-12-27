# BC-GoldenTimeGel-a03, camp three: mobile homes

Eight lanterns write letters to each other through living goo. Between them roll little homes that arrange the roads by themselves. Every lantern has a mind like Harmonia Why's: it decides whether a road is worth it, and says why. Roads that nobody wants decay. The letters come through all the same.

Play with it: [demo/mobile-homes.html](demo/mobile-homes.html).

Status: **proposed / HOLD**, built and reviewed by one AI. Whole numbers only. A model on a sheet of 64 x 64.

## Part one: homes that arrange themselves

A home knows only whose hands it holds and where they are. It has four habits:

1. **Born** where two roads leave on the same side, on the doorstep, holding both.
2. **Rolls** one place a turn towards the side where more than half of its hands are. The two roads close behind it like a zip.
3. **Marries** a home that it meets.
4. **Leaves** when it holds only two hands. Then it is no crossroads any more.

That a step to the majority makes the roads shorter, and that a home on the doorstep saves one, is proved in Lean 4 ([oracles/walking.lean](oracles/walking.lean)). So the rolling always comes to an end.

The idea to let connections earn their place, with nobody planning, comes from the owner's `auto-council-a002`.

## Part two: Why's mind, and roads that decay

A lantern weighs what a road costs against how late its letters come, and asks the others how far they are over the hands already held. Then it says one of Why's five reasons: *sure*, *nothing left to ask*, *not worth it*, *no words*, *I need a friend*. Unwanted roads fade away. In bare goo a letter still arrives, three times as slowly.

## Part three: what a blastema does in there

Set down as it is, the blastema of `blastema-a002` used only one of its two programs in practice: letters tell no lies, so it has nothing to taste. What it can do here is become **young again**. When a lantern feels that a friendship has really changed, its memory turns back into a stem cell and learns anew. The control also lets its roads and homes grow back from nothing.

## What came out

Marks were written first ([PLAN.md](PLAN.md)), then judged once: 30 fresh lives in each of 8 worlds for 11 ways of living, and 5,000 maps. **Five marks held, two failed.** All figures: [receipts/marks.txt](receipts/marks.txt).

| Mark | | |
|---|---|---|
| M1 Homes arrange themselves | held | roads of 182.5 on average; each road alone 334.0; homes that chance has put down 265.9; a planner who sees everything 182.9 |
| M2 Homes and rolling are worth it | held | 12.9 % cheaper than no homes, 21.9 % cheaper than homes that cannot roll |
| M3 Every letter comes through | **failed** | 3 of 5,385,622 were lost, see below. No matter was lost. Bare goo: 3.03 times the shortest way |
| M4 Why's mind is worth it | held | 27.6 % cheaper than always holding the favourite's hand. Where letters are rare it lets 93 % of the roads go |
| M5 A young mind is worth it | **failed** | 0.6 % cheaper than a patient mind where things change; the mark was 2 %. Better in 52 lives, worse in 38 |
| M6 A young body is not | held | keeping the roads is 9.8 % cheaper than growing them anew |
| M7 All together | held | cheaper than letters alone and fading roads in all 8 worlds, and than bare goo in 7 |

**The three letters.** All three were lost at the same place in the same life. A hole opened at the edge of the sheet and left a pocket one place big, with a letter in it. It was walled in on every side, and it said so, truthfully: no way out ([receipts/three-letters.txt](receipts/three-letters.txt)). The mark said none, so it failed.

**The blastema's lesson.** Forget in the head, not with the feet. A mind may become young, though here it gains next to nothing. A body that starts anew pays for it.

**Two surprises.** In the lives, homes that stand where chance put them are worse than no homes at all. And a patient mind remembers its present friend only 60 % of the time where friends change often, yet lives as cheaply as a young one that knows it 84 % of the time: the web that all share carries the letters anyway.

## Limits

- The planner is a good one, not a perfect one. The homes beat it on 1,448 maps, tie on 1,955 and lose on 1,597.
- A home that is born right where two roads part does as well as one that rolls there. Rolling is how it finds the place without seeing it.
- Hands are free. They are not made of goo, asking over them costs nothing, and roads are laid only when all homes have come to rest. Every lantern knows where the other seven stand.
- The price of lateness (64) is a choice. Another price gives other figures.
- Eight lanterns, one size of sheet.

## Run it

`powershell -File build-homes.ps1` checks everything, repeats the judging and writes the receipt. Library in `src` (`homes`, `why`, `blastema`, `ground`), worlds and the planner in `cli`.
