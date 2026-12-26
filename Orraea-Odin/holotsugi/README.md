# holotsugi-a001

The child of HOLO and Kintsugi, in 8 bytes. 64 cells of one bit on a square whose edges meet. They hold one byte, any byte,
spread over the whole square, and mend themselves.

Status: `proposed` / `HOLD`. Checked by AI only. Integers only, nothing beyond Odin's `core`.

**To see it, open `demo/holotsugi.html` and drag across the cells.**

## The law

*The four cells of every T add up to an even number.*

    # # #
      #

That is all there is. It leaves 8 bits free. Every row is the sum of the three cells above it (rule 150), so any one row
brings back the other seven.

- **From HOLO**: any data, not one fixed picture. Every bit lies in at least 24 cells. Records are added on top of each other
  and taken out again, also while the sheet is damaged. A sheet is read by what it resembles.
- **From Kintsugi**: a cell knows only its neighbours, all follow the same rule, and what is broken grows back.

## What it can take

| Damage | Result |
|---|---|
| Up to 23 lost cells, any of them | always grows back, from the neighbours alone |
| Any rectangular hole that leaves one row or two columns | always, in at most 7 beats |
| Up to 2 wrong cells | always, found by the neighbours alone |
| Up to 11 wrong cells | always, by resemblance |
| Wrong and lost together, 2 x wrong + lost up to 23 | always, by resemblance |

The first line is the best there is for this sheet: with 24 lost cells the byte itself can be gone. That the neighbours reach
that limit without ever getting stuck earlier was not to be expected; an exhaustive search shows it, and a second method in
Python confirms it.

Beyond the promises, cells picked at random, 10,000 times each. The rival is the byte written eight times with a majority vote:

| Lost | Neighbours | Possible at all | Eight copies |
|---|---|---|---|
| 32 | 10,000 | 10,000 | 9,814 |
| 40 | 9,954 | 10,000 | 8,642 |
| 44 | 8,847 | 9,996 | 7,052 |
| 48 | 3,946 | 9,938 | 4,355 |
| 52 | 489 | 9,076 | 1,451 |

| Wrong | Neighbours | Resemblance | Eight copies |
|---|---|---|---|
| 3 | 9,901 | 10,000 | 10,000 |
| 6 | 8,184 | 10,000 | 9,863 |
| 11 | 2,721 | 10,000 | 8,092 |
| 16 | 188 | 9,744 | 3,533 |

## How the law was found

`trials/laws` tries every law that fits into a 3 x 3 window, alone and together, on the plain square and on squares closed
with a twist: 288 different codes without a twist. Among those with at least 8 free bits, none has sheets that differ
in more cells than this one: 24. With a twist of 4 there is one with 12 free bits that also differs in 24 cells. It holds more,
but its neighbours mend less: with 40 lost cells about 1 in 6 comes back, here 995 in 1,000. So this is the better mender, not
the best store.

## Limits

- **It holds 1 byte in 8.** The other 7 pay for the mending.
- **Neighbours alone are poor at finding wrong cells.** From three on they sometimes fail, and with many wrong cells they
  settle on another byte now and then (2 of 10,000 at 11 wrong, 55 at 18). Eight copies do better there. Use `recognise`, which
  looks at all 64 cells at once.
- **From 24 changed cells on, damage can look like another byte.** Nothing inside 8 bytes can notice that.
- **Which cells are lost must be known** to `regrow`, as with Kintsugi. That list is another 8 bytes while mending, none at rest.
- From 48 lost cells on, copies regrow more often than the neighbours do. `recognise` with the list of lost cells beats both.
- The lower half repeats the upper half. The law makes it so.
- HOLO finds a value by its key; this has no keys, only one pile. It does not replace HOLO.
- Random damage was drawn evenly. Every loss up to 23 cells is covered whatever its shape.

## Eight bytes of content

`Eight` lays eight sheets over the same 64 cells, so that a cell holds a byte and the whole holds eight, in 64 bytes, with the
same promises.

## Use

```odin
import ht "../holotsugi/src"

s := ht.sow('K')                               // 8 bytes
s  = ht.add(s, 5)                              // another record on top
s, left, beats := ht.regrow(s, lost)           // lost cells, by their neighbours
s, sound := ht.doubt(s)                        // wrong cells, by their neighbours
value, wrong, clear := ht.recognise(s, lost)   // the whole at a glance; clear is false when two bytes fit equally
```

`build-holotsugi.ps1` runs everything and seals receipt and manifest. `INSPECTION-AND-CLEANUP.md` says what went wrong.

Known relatives: rule 150, linear codes on a torus, codes that are decoded by filling gaps one at a time (peeling). Nobody
has searched whether this particular square is known.
