# kintsugi-a001

A tile that grows. A picture made of small cells that are all alike. No cell knows where it is or sees the picture; each sees
its eight neighbours and follows the same rule. From one cell the whole picture grows, and when it is broken it grows back.
Named after the Japanese art of mending bowls with gold.

Status: `proposed` / `HOLD`. Checked by AI only. Integers only, nothing beyond Odin's `core`.

**To see it, open `demo/kintsugi.html` in a browser and drag across the bowl.**

## The cells

A cell is empty or in one of a few states. A state has a colour; several states may share one, and that is all the cells
have to remember with. The rule has the picture in it, much as DNA has the body in it, but not the place of the cell.

The rule (`FIT`): *become what agrees with most of your neighbours; your own state only decides between equals; if it is not
clear, be empty.* Empty neighbours say nothing. As long as cells are only missing, this means: an empty cell fills in when
what it sees can mean one thing only.

`hunt` finds states for the cells of a coloured picture so that a promise is kept.

## What was found

| Design | Cells | States | From one cell | Every square hole up to | One wrong cell |
|---|---|---|---|---|---|
| Cup, no frame | 23 | 4 | 9 steps | 4 x 4 | no promise (28 of 115 cases stay broken) |
| Cup in a frame | 23 + 26 | 5 | 8 steps | 5 x 5 | always heals |
| Cup in a frame | 23 + 26 | 7 | 8 steps | 6 x 6 | always, and every wrong 2 x 2 patch |
| **Bowl in a frame** | 120 + 58 | **6** | 59 steps | **9 x 9** | **always heals** |

A hole that heals stays healable when it is smaller, so every hole of any shape inside such a square heals too.

**Every hole there is** was tried, one by one, on two pictures:

- the cup with 4 states: 8,381,369 of 8,388,606 holes heal (99.91 %), and any 13 of its 23 cells may be lost
- a 5 x 5 square with 25 states: all 33,554,430

Cells lost at random, healed out of 2,000:

| Lost | 50 % | 60 % | 70 % | 80 % | 90 % |
|---|---|---|---|---|---|
| Bowl, 6 states | 2000 | 2000 | 1997 | 1813 | 533 |
| Cup, 4 states | 2000 | 1978 | 1896 | 1489 | 688 |

## The smallest rule that heals every hole

**States: exactly as many as the picture has cells.** Every hole includes the one that leaves a single cell. Suppose two cells
have the same state. Alone on the empty plane they look the same, so whatever the rule is, the same thing grows around both,
once here and once there. A picture is not the same as itself moved, so one of the two is wrong. With one state per cell it
works, so fewer is impossible and more is not needed. This holds for any rule, not only for this one.

**Lines: as many as cells.** The simplest line of a rule is "next to state s, in this direction, become t". Every state must
be made by some line, so there are at least as many lines as cells; a round trip through all cells is enough. The 5 x 5 square
has one: 25 states and 25 lines heal all 33,554,430 holes, in at most 24 steps. With four neighbours instead of eight a
square with an odd number of cells has no round trip (the cells alternate like a chess board) and needs one line more. For
3 x 3 all 1,307,504 choices of nine lines fail, and 60 choices of ten work. This count is for rules that only fill in.

**Asking for less is far cheaper.** If at least one 2 x 2 piece survives, these numbers of states were enough:

| Square | 3 x 3 | 4 x 4 | 5 x 5 | 6 x 6 | 7 x 7 | 8 x 8 |
|---|---|---|---|---|---|---|
| Any one cell survives | 9 | 16 | 25 | 36 | 49 | 64 |
| Any 2 x 2 survives | 2 | 3 | 4 | 4 | 5 | 6 |

For 3 x 3 and 4 x 4 one state less fails for this rule (all ways tried). The others are the best found.

## Wrong cells

A missing cell is easy to notice, a wrong one is not. A wrong cell at the edge talks the empty places next to it into growing,
and they back each other up. Even 25 states for 25 cells do not prevent that (60 of 650 cases stay broken). A frame does: a
ring of blank but living cells, so that no cell of the picture borders on nothing.

It cannot be perfect. A lone cell far outside in the state of the seed *is* a seed, and a second picture grows there. No rule
that grows from a seed can tell the difference.

A hole of 4 x 4 and wrong cells at the same time, healed out of 2,000 (no promise):

| Wrong cells | 1 | 2 | 4 | 6 |
|---|---|---|---|---|
| Bowl, 6 states | 1969 | 1938 | 1871 | 1798 |
| Cup, 7 states | 1946 | 1866 | 1744 | 1586 |

## Limits

- **If everything is lost, nothing comes back.** The smallest hole that the cup with 4 states never heals has 14 cells.
- **The promises are for the picture, not for its frame.** Wrong cells in the frame or right outside stay in more than half of
  the cases for the bowl (627 of 1,120), often as the beginning of a second picture.
- Cells know the directions: north is north for all of them.
- For missing cells the order in which they wake does not matter. The promise for wrong cells is for all cells at once; one at
  a time, 1 of 3,360 cases in the bowl stayed broken.
- The six states of the bowl are the fewest found, not proven. No search with five succeeded.
- Pictures up to 20 x 20 cells and 255 states.

## Two ideas that failed

- **Doubt**: a cell that sees something impossible empties itself. A small wrong patch often looks possible, and spreads.
- **Counting the own state as a vote**: cells that have just grown wrongly keep themselves alive.

## Use

```odin
d: kintsugi.Design
kintsugi.draw(&d, rows, {3, 2, 1}, 7)                       // '#' clay, '*' gold, '=' frame; states for each
found, _ := kintsugi.hunt(&d, {hole = 4, seed = true}, 1, 300_000)
end, steps := kintsugi.heal(&d.atlas, &d.picture, &world, .FIT, 300)
```

The designs in `src/found.odin` come from `trials/hunt.odin` with these arguments:

| Design | Arguments |
|---|---|
| cup4 | `cup 3 1 0 3 0 1 0 100000 1` |
| cup5 | `cup+ 3 1 1 3 0 1 1 100000 1` |
| cup7 | `cup+ 3 2 2 4 0 1 2 5000 1` |
| bowl6 | `bowl+ 3 2 1 4 0 1 1 300000 7` |

For the bowl, 4 of 10 starting numbers found a design within 300,000 looks.

`seal` lets a design grow and heal before it gets a receipt, `cold` stores designs, and loading lets them all grow and heal
again. There is no key: this catches damage, not somebody who makes up another picture that keeps its promise.

## Checks

`build-kintsugi.ps1` runs everything and seals the receipt and the manifest. `INSPECTION-AND-CLEANUP.md` lists what was found
wrong on the way and what is still open.

- 7 gates, run twice with the same result.
- `oracles/verify_kintsugi.py` has the rules written again in Python and finds 32 of 49 results again, among them every hole.
- `trials/mutants.py` breaks one line at a time, 43 of them, and expects a check to notice.
