# BC-GoldenTimeGel-a00, base camp

A gel that remembers its own past and heals from it, with letters running over it that find a way round every wound. One sheet, six sizes, from 32 x 32 to 1024 x 1024 places.

Play with it: [demo/goldentimegel.html](demo/goldentimegel.html). Tear it, look under the wound, let it heal.

Status: **proposed / HOLD**, built and reviewed by one AI. Whole numbers only. Mathematics on a sheet, no claim about biology or quantum hardware.

## The one idea

ToobGel lives by one rule: *next = the four neighbours + what I was before* (sums without carry). The same rule holds in leaps: 2, 4, 8, 16 ... ticks at once, with neighbours 2, 4, 8, 16 ... places away. Lean has checked this for every such leap ([proofs/every_leap.lean](proofs/every_leap.lean)).

So the gel keeps a few moments of its own past: 0, 1, 2, 3, 4, 6, 8, 12, 16 ... ticks ago. Any six cells that belong together through a leap add up to nothing. If one of them is missing, the other five know it. Short leaps mend small things and long leaps bring news from far away. Those are the many tiers.

## Who gave what

| From | Taken | Where |
|---|---|---|
| ToobGel a001 | the rule, the goo and its hunger, thirteen crumbs for a tube, the calling stations, the shadow with two clocks | `line` `body` `shadow` |
| Holotsugi dyadic, Aegis | the same law at doubled strides, many sizes | `book` |
| Palindromia a002 | going back in time, taking back one hit where and when it happened | `line` `shadow` |
| Anamnesis Kodi | reading what is lost by asking as few others as possible | `book` (`fares`, `questions`) |
| Chiralia a001 | the edge of a wound is a wire: one hand on the wall | `ways` |
| Holonomia a001 | what adds up on a way round: turns say who is shut in, names say which wounds lie between two ways | `ways` `body` |
| TwinTsugi Beam a001 | the byte that heals one hit and sees two, for letters and signposts; twins that go both ways | `armour` `body` |

"The large one with many tiers" was taken to be Holotsugi's dyadic sheets and Aegis. The donors are untouched. Only the TwinTsugi byte is compared bit by bit with its donor in the tests; the other ideas were written anew.

## What came out

Marks and seeds were written down first ([PLAN.md](PLAN.md)). Seven were judged. Six passed, one failed.

| Mark | Result |
|---|---|
| J1 every sheet of 4 x 4, every start and goal, both hands | 8,912,896 walks, 0 wrong. A letter arrives, or says rightly that there is no way |
| J2 large sheets, side 32 to 1024 | 50,400 letters with three kinds of hands each, 0 wrong |
| J3 healing, side 32 to 512 | full book: a hole three quarters as wide as the sheet, or 60 % of all cells gone, or 24 % wrong without being told which. Always whole again. It never said "whole" when it was not |
| **J4 reading in an open wound half as wide as the sheet** | **failed at side 128** (7,166 of 8,190 cells could be told, see below); passed at 32 and 64. No answer was wrong |
| J5 shadow, side 32 to 1024 | 138 of 138 hits named with place, moment and change, and taken back. 138 of 138 double hits not taken for one |
| J6 life with everything at once | 7,603 of 7,603 letters home and right, 342 of 342 wounds closed with the book whole, 846 of 846 questions answered rightly from inside open wounds, no crumb lost |
| J7 against ToobGel, same sheet, same holes, all tubes for nothing | in time of 5,952: 5,945 against 5,899 when a hole opens every 16 ticks; 5,934 / 5,870 (32); 5,943 / 5,877 (64); 5,947 / 5,936 (256) |

In all lives together 3,808 letters came to the answer "there is no way". A flood of the whole sheet was asked each time. All 3,808 were right.

**Why J4 failed.** Measured afterwards: what is there *now* can always be told by at most 15 questions, at every size from 32 to 256. The moment *one tick ago* cannot, in the middle of a wide wound: even and odd ticks are joined only by the shortest leaps, so the question has to creep in from the rim. Put what you may need during an emergency into the present.

**What pays** (ticks per letter, divided by the shortest way; a tube takes one tick a step, goo three):

| Golden | with twins | nobody calls | twins instead of calls | hits are seen but not healed | no tubes |
|---|---|---|---|---|---|
| 1.98 | 2.01 | 2.15 | 2.11 | 2.89 | 3.62 |

Tubes, healing bytes and calls pay. Twins and signposts help only where nobody calls, so they are asleep unless somebody wakes them.

## What it cannot do, and who does it better

- **One single hole** is survived just as well by plain copies in the same memory, sometimes a larger one. The gel wins when many cells are lost or wrong everywhere: at 50 % lost the copies failed in every try.
- **Single flipped bits**: about even with copies, and on 128 x 128 copies are better above one cell in ten.
- **The same mistake everywhere**: when many cells are wrong in exactly the same way, two of them hide each other. On 128 x 128 one try in five failed at one such cell in 200, and four in five at one in 100. Copies do better here on the larger sheets. The gel then says that it is not whole.
- **Writing is dear.** One changed cell touches 567 others on the smallest sheet and about 150,000 on 512 x 512. Large sheets are for what stays, small ones for what changes.
- **Memory**: the free part is 2 moments of 9 to 21. A full book on 1024 x 1024 takes 168 MB and was not tried with the final cure; the healing was judged up to 512, the ways and the shadow up to 1024.
- Letters that follow a call need one mark per place for each of up to 16 goals. Without calls they need no table at all, and still always arrive, but in crowded sheets the way can be 30 times as long as the shortest.
- That a letter always arrives when there is a way rests on an argument (in `src/ways.odin`) and on all 4 x 4 sheets. It is not proved in Lean.
- Letters in J7 step out of a new hole, as in ToobGel. If they die in it instead, ToobGel is better at every pace.

## Running it

`powershell -File build-goldentimegel.ps1` does everything again and compares the judging byte by byte. By hand: `golden every | ways | learn | thin | full | read | shadow | parent | life | price`, then the size 5 to 10 and a seed.

## Next camp

Small gels inside a big one, so that writing gets cheap. Big tubes through which letters leap. Then the looking glass.
