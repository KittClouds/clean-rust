# kintsugi-fano-a001

A picture of 32 x 32 cells that mends itself, whatever it shows. Kintsugi-a001 knows one picture by heart. Here no cell knows
anything about the picture; every cell follows the same law with partners far away.

Status: `proposed` / `HOLD`. Checked by AI only. Integers only, nothing beyond Odin's `core`.

**To see it, open `demo/kintsugi-fano.html` in a browser.** Break it, scribble on it, paint, or use a picture of your own.

## The law

A cell holds seven numbers of eight bits: red, green, blue and four notes. Each number belongs to another family. A family has
seven numbers in seven cells, and they lie on the points of the Fano plane: seven lines of three points, any two points on
exactly one line. The three numbers on a line add up to nothing (XOR). Three members are free, the colours of three different
cells; the notes follow: r+g, g+b, r+g+b, r+b.

Seen from the corner of its family, a member sits at (26,22) red, (14,30) green, (3,12) blue, (25,10) r+g, (24,0) g+b,
(15,20) r+g+b, (4,2) r+b; the sheet closes at the edges. Any two are at least ten cells apart, across or down.

Healing goes in beats, all cells at the same time:

1. **Doubt**, four beats with a bar of 7, 5, 3, 1. A number is *denied* if some of its lines can be checked and none adds up, and
   *confirmed* if one does. When more numbers are denied than confirmed, by at least the bar, the cell gives up all its numbers.
   The worst go first and stop spoiling the lines of the honest ones.
2. **Mend**, one beat. Every number becomes what most of its lines and itself say; if that is not clear, it stays.

## What it can take

| Damage | Always heals | Beyond that |
|---|---|---|
| Lost square, any picture, any place | up to **21 x 21** (43 % of the picture) | 22 x 22 leaves 22 of 1024 families open |
| Lost band across the whole picture | 12 rows | |
| Wrong contents of **any** kind | up to **10 x 10** | see below |

Wrong patches, healed out of 1,000 (places and contents drawn; picture: drawn noise / a scene with plain areas):

| Contents of the patch | 14 x 14 | 18 x 18 | 19 x 19 | 20 x 20 | 21 x 21 |
|---|---|---|---|---|---|
| Drawn anew | 1000 / 1000 | 1000 / 1000 | 1000 / 1000 | 1000 / 1000 | 995 / 990 |
| All cells the same | 1000 / 1000 | 1000 / 1000 | 1000 / 1000 | 1000 / 999 | 984 / 941 |
| Cut from another picture | 1000 / 1000 | 1000 / 1000 | 997 / 997 | 983 / 986 | 0 / 0 |
| All zero | 1000 / 998 | 1000 / 766 | 993 / 315 | 979 / 169 | 0 / 0 |
| Moved within the picture | 1000 / **2** | 999 / 0 | 994 / 0 | 984 / 0 | 0 / 0 |
| Colours painted over, notes left | 888 / 983 | 544 / 974 | 407 / 967 | 335 / 958 | 0 / 5 |

One size left out above was not perfect either: patches of 16 x 16 drawn anew healed in 999 of 1,000 scenes.

Without the doubt beats no drawn patch of 12 x 12 or more healed.

**Why 10 x 10 is certain.** In such a square no family has two members. An honest number then has at most one broken line of three,
so it is never denied and no honest cell gives up. In every family at most one member is wrong or lost, and all such cases were
tried: 7 places, 255 errors, with none or any one other member lost.

**Why 21 is close to the end.** A cell keeps seven bytes and shows three. After a hole of k x k the rest must still hold the whole
picture: 7 (1024 - k²) >= 3 · 1024, so k is at most **24** for any scheme with this storage. Plain copies fit twice and reach
16 x 16, since two places are never more than 16 apart on this sheet.

**The vote is as good as any for one family.** Of all 78,125 states of a family with two bits per number, each possibly lost, 35,456
have one lawful picture that agrees with more of what is left than every other. The vote reaches it in all 35,456.

## What beats it

- **Two partners, one number each, the same change.** Never healed (0 of 4,200); different changes always (4,200 of 4,200).
- **A change of four numbers that fits the law** cannot be seen at all. That is what painting does. In a file the digest tells.
- **Single cells lost all over.** 50 of 1024: 965 of 1,000 sheets heal; 100: 547; 200: none. Kintsugi-a001 stands far more of
  that, but only for the one picture it was made for.
- **WHOLE means lawful, not old.** 9 of 1,000 moved patches of 12 x 12 in the scene ended as another lawful picture.
- The partners are far apart; this is not a picture whose cells see only their neighbours. All cells need a common beat.

## Files

A stored sheet has 7,232 bytes. When its SHA-256 does not fit, it is healed and checked again. Every one of the 57,344 single wrong
bits in the cells was mended back to the same file; runs of 2,000 bytes overwritten with drawn ones mended in 200 of 200 cases,
2,500 in 26. There is no key: this is against damage, not against forgery.

## Use

`draw` a picture, `heal` a sheet, `paint` a cell with its notes (without them the new colour counts as damage), `encode` and
`decode`. `build-kintsugi-fano.ps1` builds and checks everything.
