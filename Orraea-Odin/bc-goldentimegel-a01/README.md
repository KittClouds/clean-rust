# BC-GoldenTimeGel-a01, camp one: gels inside gels

One big gel. Each of its places is a whole small gel, with its own picture, its own past and its own healing. Tear out half of the small gels and the others remember them.

Play with it: [demo/gels-inside-gels.html](demo/gels-inside-gels.html). Pull out half of all gels, let it heal, dive into one.

Status: **proposed / HOLD**, built and reviewed by one AI. Whole numbers only. Mathematics on a sheet, no claim about biology or quantum hardware.

## The one idea

The law of the gel (*next + last = the four neighbours*, sums without carry) does not care what it adds. It can add numbers, and it can add whole gels. So let every place of a big gel hold a small one.

What makes it cheap: "now" and "one tick ago" are all that is free in a small gel, and *the same cells* are all that is free in the big gel. Every layer only adds what follows from them. 32 x 32 in 8 x 8 keeps 16 cells for a place; one flat gel of that size keeps 17.

- **Healing.** Every small gel first heals alone. Who cannot, raises a hand. Then the next layer has its turn, and what several others vouch for overrules a gel that talks nonsense.
- **Writing.** One changed cell makes the same echo everywhere, so the echo is worked out once.
- **Letters** have two maps: which gel comes next, and the way inside the gel they are in. After a wound only the gels it touched draw their map again; the map of gels is asked anew.

## What came out

Marks were written first, after pilots with seed 1 ([PLAN.md](PLAN.md)). Six were judged. Five passed, one failed. Nests: 32 in 8 (side 256), 32 in 16 (512), 32 in 32 (1024), 8 in 8 in 8 (512).

| Mark | Result |
|---|---|
| N1 one truth | after 200 writes the nest is, cell for cell, what settling anew gives. All four |
| **N2 price** | **failed on the largest nest.** A place takes 16, 18, 20 and 17 cells, always less than flat (17, 19, 21, 19). A write touches at most 1,819, 2,139, **3,451** and 280 cells. The mark was 2,500 |
| N3 healing | a hole 3/4 as wide as the picture, 60 % of all cells gone, 24 % wrong without being told which: always whole again on all four nests |
| N4 whole small gels | half of them gone; a block of 3/4 x 3/4 of them gone; one in seven full of nonsense, and nobody told: always whole again, on three layers too |
| N5 letters | 16,800 letters on six kinds of damaged sheets, 0 wrong. In the mean at most 1.24 times the shortest way (labyrinths) |
| N6 life | 86 of 86 closings whole with every write there. 3,849 letters: 2,972 home, 877 times "there is no way", and that was true every time |

A write in the flat gel touches 38,243 cells (now) or 114,174 (one tick ago) on side 256, 152,933 and 457,726 on side 512, 611,687 and 1,832,958 on side 1024. So even the failed 3,451 is 177 to 530 times less.

One hand on the wall, base camp's way, always arrives too, but on the same sheets of side 256 it needs 1.06 to 45 times the shortest way. The two maps need 1.00 to 1.23 times.

## What it cannot do, and who does it better

- **The flat gel heals a little more.** On side 256, 60 % of whole small gels gone: flat 5 of 5, nest 1 of 5. One gel in four full of nonsense: flat 5 of 5, nest 2 of 5. For single flipped bits the nest was a little better in these few tries (10 of 100 cells: 4 of 5 against 2 of 5), for equal mistakes the two are about even.
- Holes wider than 3/4 are lost in both. It then says that it is not whole. Never in the judging did it call itself whole when it was not.
- **The largest nests were tried seldom**: healing once for each damage on side 1024, twice on 512, five times on 256.
- Damage was by chance, squares or combs. Nobody aimed.
- The two maps are tables (a room number for every place, and a number for every room and goal). Maps of rooms for finding ways are an old and well-known idea. New here is only that they live in the same gels.
- **One idea did not pay.** While a gel is in doubt, the others treat it as a gap, because a gap is easier to heal than a lie. Taken out afterwards, all twenty kinds of damage on side 256 are healed exactly as often, with fewer rounds. It is still in the judged source.
- Healing is one procedure that walks over the sheet. It is not every cell acting alone.
- The law itself is the one proved in base camp ([every_leap.lean](../bc-goldentimegel-a00/proofs/every_leap.lean)). That the healing always finds what could be found is not proved.

## Running it

`powershell -File build-nest.ps1` does everything again and compares the judging, all but the times. By hand: `nest price | heal | flat | ways | life`, then the nest 0 to 3, a seed, and for `heal` and `flat` a part 0 to 3.

Next: [bc-goldentimegel-a02](../bc-goldentimegel-a02/README.md), where such a nest dreams.
