# The expedition: GoldenTimeGel

Base camp is `BC-GoldenTimeGel-a00`. The way up is played by ear, so only the first camp is fixed here.

| Camp | What for |
|---|---|
| **Base camp (this one)** | One gel in many sizes that heals what it holds and finds a way round every wound. Learn what the donors have in common and what each is worth. |
| Camp 1 | Small gels inside big ones, so that small changes stay cheap. Big tubes that leap. Words that change what is kept. |
| Camp 2 | Several threads, real loads, long lives, an enemy who knows the law. |
| Camp 3 | Where it slots into the looking-glass database. The owner decides that; nothing there is touched before. |

## The one idea

ToobGel's wall lives by "next + last = the four neighbours". Over bits, squaring a sum squares every part of it. So the same law holds at strides 2, 4, 8 and so on:

    in s ticks + s ticks ago = the four neighbours s places away      for s = 1, 2, 4, 8, ...

Time is a direction like left and up. That joins three donors in one law: ToobGel (it lives and runs backwards), Holotsugi dyadic and Aegis (every doubled stride
heals) and Palindromia (time can be mended). A gel that keeps its own past at the ticks 0, 1, 2, 4, 8, ... can grow back what a wound takes from all of them.

## What each donor gives

| Donor | What is taken (the idea, written new; donors stay untouched) |
|---|---|
| toobgel-a001 | the sheet as one long line, the law that runs backwards, the shadow that knows who and when, goo with 13 crumbs a tube, hunger |
| holotsugi-dyadic, holotsugi-aegis | the law at every doubled stride, healing by the one missing cell, the vote on wrong ones. (The owner could not recall the name of the "large one with many tiers"; these two fit best) |
| palindromia-a002 | going back, and leaping through time |
| anamnesis_kodi | what was here before? Read a cell from what is left of the others, with the fewest questions |
| chiralia-a001 | ways along the edge of a wound, one for each hand, without any table |
| holonomia-a001 | what a way round adds up to: whole turns, and the names of the wounds in between |
| twintsugi-beam-a001 | one byte that heals one hit and sees two: armour for words, and signposts that change their mind slowly |

## Marks for base camp, written before the code

1. The law holds at all strides and in all six sizes, 32 x 32 to 1024 x 1024.
2. The gel heals a square wound of a quarter of the sheet and half of all places lost by chance, exactly, in all sizes.
3. A cell inside a wound can be read while the wound is open.
4. A word arrives **whenever there is a way at all**, and when there is none it says so rightly. Every maze of 4 x 4 is gone through.
5. No table: any place may write to any other.
6. Everything stands beside something simpler (plain copies, one hand only, the shortest way, the parent), and what is worse is said.

## The judging (written down before it, after three pilots with the seeds 1 and 2)

Seeds 701 to 704. Nothing in `src` or `cli` is changed between the judging and the sealing; if it is, the judging is done again and both are kept.

| Mark | Gate | Passed when |
|---|---|---|
| J1 ways, all small sheets | `every` | 0 wrong of all walks on all sheets of 4 x 4 |
| J2 ways, large sheets | `ways` side 32, 64, 128, 256, 1024 | 0 wrong, in all six kinds of damage |
| J3 book | `thin`, `full` side 32 to 512 | thin: hole half the side, 60 % of cells gone, 24 % wrong. Full: hole three quarters of the side, the same losses. Whole in every try. Never called whole when it is not, for any damage |
| J4 reading | `read` side 32, 64, 128 | hole half the side: every cell can be told, no answer wrong |
| J5 shadow | `shadow` side 32 to 1024 | every hit named with place, moment and change, and taken back. Two hits never taken for one |
| J6 life | `life` side 32, 64, 128 | at least 99 % of letters in time, none wrong, no false "no way", no crumb lost, at least 95 % of wounds closed with the book whole, the shadow never mistaken, no wrong answer |
| J7 parent | `parent` | with the same rule for letters in a hole: not fewer in time than ToobGel at every pace |
| J8 what pays | `life`, `learn` | reported, not judged: armour, tubes, scent, twins and signposts, each taken away |

What the pilots already showed and what is therefore not claimed: twins and signposts do not pay in the living body, only where nobody calls. A single hole is
survived by plain copies as well. Many cells wrong in exactly the same way (more than about one in a hundred) are beyond the book.
