# theseus-a001: a computer with no protected part

Healing tiles usually cheat in one place: the damage hits the picture, while the healer that repairs it never fails. Here
nothing is spared. Every cell can fail at every tick, while it votes, repairs, computes or stores, and the machine must
still finish a real calculation. Like Theseus' ship, every plank is replaced many times over while it sails.

Integers only. Review: AI only, by the agent that built it. Decision: HOLD. The construction is known mathematics (Toom 1980;
Gacs and Reif 1988 build reliable computers this way). What is measured here is how far different votes carry it.

## 1. How it works

- Every place of the number is held by a square sheet of cells instead of one cell. All cells of a sheet should agree.
- At each tick a cell asks a few cells of its own sheet and takes the majority, bit by bit. It does the same at its spot in
  the sheet of the place it depends on. From the votes it computes its answer.
- Then cells fail at random and write something else. Three kinds: **noise** (random bits), **dark** (always 0) and **liar**
  (the true answer with every bit wrong, so all failed cells agree on the same lie; the hardest).
- Two programs: doubling a decimal number (so tick n should hold 2^n) and rule 110, which can carry out any computation.

## 2. Long computations

Liars at every tick; read every 100 ticks, no digit was ever wrong:

| Vote | Computed | Cells per digit | Fail per tick | Failures in all | Times each cell broke | Below its healing limit? |
|---|---|---:|---:|---:|---:|---|
| Classic | 2^5000 (1,506 digits) | 256 | 1 % | 19,314,661 | 50 | yes |
| Small T | 2^10000 (3,011 digits) | 576 | 2 % | 346,799,334 | 200 | yes |
| Big T | 2^3000 (904 digits) | 1,024 | 10 % | 278,029,563 | 300 | yes |
| Big T | 2^1000 (302 digits) | 2,304 | 25 % | 174,514,505 | 250 | **no**, it lives on size and luck |

Python compared every number with its own 2^n. Without votes the machine is wrong
within 50 to 120 ticks even at 0.1 % failures, whatever the size of the sheets.

## 3. Lasting is not healing

Two numbers, both for the worst case (every wrong vote gives a wrong answer), with two votes per answer:

- **Lasts:** the most failure at which sheets of 64 x 64 stay mostly right for 1,500 ticks, three times out of three.
- **Heals:** the most failure at which a hole of 24 x 24, struck through all sheets at once, closes within 300 ticks, six
  times out of six.

| Vote | Cells asked | Lasts | Heals |
|---|---:|---:|---:|
| Cross: itself and four neighbours | 5 | 1.1 % | **never** |
| Block: all of its 3 x 3 window | 9 | 7.0 % | **never** |
| Classic: itself, right, below (Toom) | 3 | 2.0 % | 1.20 % |
| Small T: `###/.#./.#.` | 5 | 4.2 % | 2.30 % |
| Big T: 31 cells of a 9 x 9 window | 31 | 24.8 % | **12.15 %** |

The fair block lasts well and looks excellent until something large happens. Then it cannot recover: a hole stays for ever
without failures and grows with them. On a machine running rule 110 at 0.8 % failures for 3,000 ticks, a hole struck
at tick 1,000, 32 x 32 (a quarter of the sheet) ended the fair block's computation at tick 2,790 and one of 40 x 40 at 1,180, and the cross's at
2,740 (40 x 40). The three lopsided votes survived every hole tried, up to 40 x 40.

Between the two numbers a machine lives on borrowed time: it works until one hole happens to grow large enough. Larger sheets
do not help there: just above what the fair block lasts (7.5 %), half of the sheets of 32 x 32 were dead by tick 704, while
half of those of 16 x 16 outlived 4,000 ticks (16 tries each).

## 4. Which votes heal

**A vote heals exactly when none of the cells it asks lies in the middle of the others**, that is, when for every cell
asked there is a line through it with a majority strictly on one side. This is Toom's criterion (the hulls of all majorities
share no point) made simpler for an odd number of cells: any point that is not a cell asked is missed by some hull, since a
line through it leaves a majority on one side. A fair vote around a cell can therefore never heal.

There are 40 votes of 3, 5, 7 or 9 cells in a 3 x 3 window, up to turning, mirroring and shifting. 32 heal and 8 do not; the
criterion, a second one in Python and simulated holes agree on all 40. Under fire the best of them is the small **T**.

Hunting wider votes by moving one cell at a time (trials/wide, `receipts/hunt_dev.txt`), the good ones grew into three
clusters at the corners of a triangle. The 31-cell hunts from two different starts both ended in a large T:

```
###.....#
##.....##
###...###
..#######
....#....
...#.....
..#.#....
...##....
#.###....
```

Asking more cells helps only while the window leaves room for the triangle: in 5 x 5, 21 cells do worse (3.4 %) than 13
(6.6 %). Windows of 11 x 11 and 13 x 13 gave the 31 cells a little more (about 12.9 and 13.2 %).

## 5. Cells that are dead for good

Some cells fail at every tick, always the same ones, on top of 1 % ordinary failures (doubling, sheets of 32 x 32, 1,000
ticks). The most tried that still gave 2^1000: Classic none (0.5 % kills it at tick 130), Cross none, Small T 0.5 %, fair
Block 2 %, Big T **12 %**, the most tried. Small lopsided votes are poor at this, worse than the fair block.

## Limits

- The clock, the wiring and the program are not hit: all cells tick together, know whom to ask and what to compute.
- The start is perfect, and an outside reader takes the final majority. The reader does not fail.
- A cell counts as one thing that fails, however many cells it asks. A cell asking 31 others would in practice break more
  often than one asking three. Per cell asked, the three lopsided votes heal about equally much (0.39 to 0.46 %).
- It is expensive: hundreds of cells hold one digit.
- Failures strike cells independently. An attacker who picks cells does far better: for the Classic and the small T, a line
  one cell thick right round a sheet (32 cells of 1,024) never closes on its own; for the big T it takes six lines.
- "Lasts" and "heals" are measured on these sheets and times. A larger hole or a longer run may lower both. Nothing here
  proves survival for ever.
- The big T is the best found by a short hunt, not the best there is.

## How it was checked

- Two full runs give byte-identical results. Unit tests, and planted faults (one line broken at a time, all must be caught).
- `oracles/check_theseus.py` works separately: hulls clipped in exact fractions, every small machine replayed cell by cell in
  whole numbers with wrong cells compared at every tick, holes and bands closed on arrays, both limits probed with failures
  from another generator, and the long numbers against 2^n.
- In 36 small runs every wrong cell is checked to lie inside the worst case that the limits are measured on.
- The demo page is a third, separate version in JavaScript.

## Files

`demo/theseus.html` the live machine (open it in a browser), `src/` the library, `cli/` the study, `tests/`, `oracles/`,
`trials/planted_faults.py`, `trials/wide/` the hunt, `receipts/` the results. Run `build-theseus.ps1` to build, run, check and
seal (about 6 minutes).
