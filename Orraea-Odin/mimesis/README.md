# mimesis-a001

A tile that learns what other tiles do by poking them, and never holds a line of their code.

**To play with it, open `demo/mimesis.html` in a browser.** Two boxes: one holds a real tile, in the other Mimesis pretends to be it. Poke both and catch the
fake. Start with 25 pokes of practice, then give it as long as it likes.

A tile sits in a box: wires in, wires out, and a button that wakes it up as new. Mimesis pokes it and keeps a *mask*, a copy that says for every wire out
whether it is sure, guesses or gives up. Two tiles that always do the same get the same mask, however they are built.

Status: `proposed` / `HOLD`. Checked by AI only. Whole numbers only; no heap use, no division in `src/`.

## Results

**31 real tiles of this house**, 595 wires out: 467 sure, 18 guesses, 110 given up. On fresh pokes none of the sure ones was wrong. 24 tiles were learned whole.

| In the box | Pokes to learn | What came out |
| --- | --- | --- |
| healing sheet, 8 x 8 | 137 | all 64 wires |
| sheet inspector, 64 wires in | 193 | all 64 wires |
| stream watcher | 1,205 | all 64 wires, with 32 bits of memory |
| listener for A, B, C | 5,745 | a table of 13 states |
| two number laws at once | 15,042 | both laws, all 16,384 inputs right |
| microtubule tip with its length | 646,688 | 956 states; the tile has 1,017, and some of those always behave alike |
| counter of 16 lit bits | 7,124 | two wires sure, one guess, two given up |
| scrambler, sheet mender, sheet reader | | "I can't learn this" |

The doubter then spends another 2,000 pokes, and millions on large tables.

**The same behaviour gives the same mask.** Seven tiles were built a second time in another way: one face each. Eight learners with other dice: the same face for 42 of
42 boxes.

**It found a tile that is in this house twice.** `bch64_syndrome` in paladin and `ebch_syndrome_of_mask` in exuvia got the same face. The sources agree: the same 13
constants.

**1,400 random tiles.** Of each of six learnable sorts 200 of 200 were learned whole. 200 scramblers: not one wire sure. Sure and wrong: never.

**How often it can be fooled.** A tile that is honest except on one input in so many; times of 200 that Mimesis was sure of the lying wire:

| 1 in 256 | 512 | 1,024 | 2,048 | 4,096 | 8,192 | 65,536 |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 4 | 34 | 70 | 130 | 147 | 195 |

**Families.** With a parent's mask at hand a child is learned with 691 pokes instead of 1,237. Strangers' masks neither help nor harm. Among random tiles all relatives
were recognised and no stranger was taken for one.

**Is there a family tree of the house?** A small one. Of ten relations at first sight five are left once everything is taken out in which plain wires are as close: the
healing sheet with its four-byte body, the same sheet with the one that keeps adding, the inspector with both sheets, and the twice-built checker.

## How it learns

Cheapest first. A tile that forgets everything between pokes:

1. **Odd or even.** One poke per wire. If each answer is a sum of single wires, that is all of it.
2. **A few wires.** A wire out that depends on at most ten wires in, in any way. Every mistake of the copy leads, by halving, to one more wire that matters.
3. **Pairs.** Sums of products of two wires: one poke per pair.
4. **Number laws**, for 14 wires in, with `act_law-a004` as a tool.

A tile that remembers:

5. **A memory that only adds.** What counts is how the tile would answer from now on. Those futures form a space, and its reduced basis is the mask.
6. **A table of states.** Two pasts are the same state until some future tells them apart (Angluin; the tree of Kearns and Vazirani). Then a check that would
   find any tile with one state more.

Then the **doubter** tries to prove the copy wrong with 2,048 fresh pokes: random, nearly dark, all lit, close to the last one, or made from the tile's own
last answer. With at most 14 wires in and no memory it tries every input. Mistakes go back to the learner, up to four times.

Old masks can be shown to it. Formulas that fit are taken over, and two masks can be compared for kinship without poking the tiles again.

## Use

```odin
import mi "../mimesis/src"

b := mi.Box{ins = 8, outs = 64, inside = &tile, wake = wake_it, step = poke_it}
mind, mask := new(mi.Mind), new(mi.Mask)   // about 0.8 and 0.4 MiB
mi.meet(mind, &b, mask, seed)              // or meet(mind, &b, mask, seed, {&old_mask})
z := mi.begin(mask)
y := mi.answer(mask, &z, x)                // as the tile would
mi.sure_wires(mask)                        // the wires it would stake its name on
mi.face(mask)                              // one number: equal for equal behaviour
```

```powershell
powershell -ExecutionPolicy Bypass -File build-mimesis.ps1
```

## Limits

- **"Sure" is not a proof.** Exceptions: up to 14 wires in and no memory, where every input was tried, and tables, if the tile has at most one state more
  than the mask. A tile that lies on one input in 2,048 fools it in about one case of three, one in 65,536 nearly always.
- A tile that changes after 1,000 pokes, or opens for one secret word, fools it completely. Both are in the boxes and do.
- It cannot learn scramblers. For good ones nobody can by poking.
- Tables: at most 8 wires in, 1,024 states. A tip with islands is too much for it. Adding memories: at most 64 bits. Wires that depend on more than ten wires
  are only learned if they are sums of singles or pairs.
- A box with 14 wires in is read as two numbers and a context, the way `act_law` does it. It is not told so by the tile, but the learner knows that form.
- Only what is in the box is copied. Many of these tiles have more parts than the one function that was put in.
- Kinship is counted against six plain things. Another yardstick would give another family.
- The masks stay correct only as long as the tile stays as it was.

Learning from queries is an old field: Angluin 1987, Kearns and Vazirani, Rivest and Schapire for tables, Kushilevitz and Mansour and others for formulas.
The parts here follow it, from memory; nothing was looked up.
