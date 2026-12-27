# harmonia-a002

[Harmonia](../harmonia/README.md) is the tile that wants to get along: it sits beside a tile it has never met, feels what the other one is missing, and becomes that. This is the same
Harmonia with the same six organs and a better head. She feels sooner, notices when the world has become another one, and **dreams up remedies, but only the real world may approve them**.

**To play with it, open `demo/harmonia-2.html` in a browser.** Give her bad dreams, then switch the world's vote off and see what happens.

Status: `proposed` / `HOLD`. Checked by AI only. Whole numbers only, no heap use in `src/`.

## Results

22 tiles of this house, 12 kinds of weather and 3 stories, 8 lives each: 2,640 lives of 2,048 ticks. Her habits were set on made-up toys only. Plan and predictions were written before
([PLAN.md](PLAN.md)). Right answers in percent, on the same lives:

| | alone | first Harmonia | **this one** | led by the truth |
| --- | --- | --- | --- | --- |
| **all lives** | 47.5 | 58.0 | **64.4** | 72.8 |
| 15 tiles the first one had met | 52.3 | 61.5 | **66.7** | 75.8 |
| **7 tiles neither had met** | 37.1 | 50.4 | **59.4** | 66.2 |
| all wires plugged in wrong | 17.3 | 48.8 | **61.2** | 93.6 |
| rain | 45.4 | 66.3 | **72.7** | 76.5 |
| rain, then a wrong plug, then rain | 42.7 | 44.8 | **66.9** | 74.8 |
| a wrong plug that is put right half-way | 51.0 | 51.5 | **70.4** | 85.8 |
| broken wires | 34.3 | **41.0** | 38.3 | 43.6 |

164 of 330 pairs of tile and weather became clearly better than alone, one clearly worse.

### Which part of the better head does it?

Every step was judged by itself, on the same lives.

| Step | Points |
| --- | --- |
| **feel sooner, and ask whether this is still the same world** | **+6.24** |
| remember who she was before | -0.58 |
| try one unproven pair of organs | +0.48 |
| dreams, worn at once | +0.27 |
| dreams, approved by the world | +0.20 |

Nearly everything comes from feeling sooner. She used to wait a quarter of these lives before she did anything.

### Dreams propose, the world decides

In a dream the neighbour says words that Harmonia picks herself, through the same damage as in the world. So she knows what is right and can practise. That says nothing about the world.

To test it, **every dream was given a disease the world does not have**:

| | against no dreams |
| --- | --- |
| ill dreams, worn at once | **-5.33** |
| ill dreams, approved by the world | +0.23 |

The court has eight seats. What she felt and what she dreamt take a seat, and both are heard only on ticks that came *after* they sat down. An idea is worn if those ticks clearly like
it better. Each time a dream wanted something else than she felt, a judge compared both on the next 128 real ticks (she is not told):

| | how often | gain in the dream | gain in the world | helped / hurt |
| --- | --- | --- | --- | --- |
| honest dreams, all | 790 | +10.9 | +4.7 | 57 % / 19 % |
| honest dreams the court approved | 82 | +6.7 | **+10.2** | 77 % / 7 % |
| ill dreams, all | 3,430 | +13.2 | **-15.1** | 10 % / 70 % |
| ill dreams the court approved | 11 | +12.5 | +10.7 | 73 % / 9 % |

The ill dreams promise *more* than the honest ones. From inside a dream you cannot tell. The court is careful and lets most honest dreams go too, which is why it gains a little less than
trusting them all when they happen to be honest.

### Joined with a partner's idea, afterwards

The judging showed one real weakness: when every tick brings another word there is nothing to feel, but she sometimes hears a pattern by luck. The small sheet fell from 100 % to 76 %.
`harmonia-lack-a001`, made at the same time by a partner, asks first: *is somebody speaking at all?* Now she asks that too. This step was chosen after the results had been seen, so it counts for less.
It was measured once, with new dice, on the same tiles and weathers:

| | alone | first | this one | **and asks who speaks** | and one hunch more |
| --- | --- | --- | --- | --- | --- |
| all lives | 47.5 | 58.2 | 64.7 | **64.8** | 65.4 |
| the small sheet when every word is new | 100.0 | 100.0 | 74.4 | 89.0 | 85.4 |

The weakness is halved, not gone, and what is left has a reason: the small sheet knows only four words. If every word must differ from the last one, each comes back two ticks later a third of
the time instead of a quarter. That is a true pattern. She follows it, and it helps nobody. On toys with eight words or more the question stops every such mistake (3 in 187 short lives before, 0 after).

The lead over the first Harmonia came out again, with other dice: +6.6 points, with a hunch +7.2. The page plays the version that asks who speaks.

## What was predicted

Held: 1 (at least 2 points over the first one, on known and unmet tiles), 2 (most of it from feeling sooner), 3 (dreams with the court less than 1 point), 4 (ill dreams), 6 (the wall),
8 (clearly worse in fewer than 1 of 20 pairs) and 9 (more to gain when the world changes). In the second step: (a) a gain below half a point, and (c) nothing clearly worse.

**Did not hold:** 5, the album changes more than expected, and for the worse. 7, chatter: 1.3 points under the neighbour alone instead of less than 1, nearly all of it from the small sheet.
In the second step: (b) the small sheet within 2 points (it is 11), and (d) a hunch for more than 700,000 questions (it is 694,000, and it gains 0.54).

## A fault found after the judging

The page lives judged lives again by its own rules. In one life it asked fewer questions than the library, and **the page was right**: if the neighbour was silent at first and its first word had an all-dark
voice, the library forgot what is usual for that word. The first Harmonia has the same line. It was repaired here and everything was judged again with the same dice: no line of the first table moved by
more than 0.01 points, and a repaired copy of the first Harmonia gave the same answers in all 2,640 lives. All figures here are from after the repair; the earlier ones are in `receipts/before-the-repair/`.
On the made-up toys the fault mattered more (she gains about 0.7 points there without it), and her habits were set with it. The climb was not repeated.

## What she still cannot do

- **The wall.** If a turned word is again a proper word, it sounds right. There she gains 7 % of what the truth would give. In front of the wall it is 76 %.
- **Broken wires.** The patient first Harmonia is better there (41.0 against 38.3).
- She asks her spare copy about 650,000 questions in a life, four times as many as the first one. Without dreams and court it is 338,000 for nearly the same result.
- In 132 of 2,640 lives she cost more than one point. The first one did in 144.
- The two lane tiles (Two Strikes and QST-V3 for lanes) gain next to nothing.
- Weather and stories were made by the same author. No comparison with literature.

## Where it goes next

`../harmonia-lack-a001`, made by a partner at the same time, asks the next question: *when are her six organs not enough, and can she build a new one?* It found the same rule on its own:
fresh ticks decide.

## Use

```odin
h: mi.Harmonia
mi.start(&h, habits)             // see WHOLE in cli/climb.odin and joined_ways in cli/judge.odin
word := mi.live(&h, &neighbour, &spare, wires)
```

`build-harmonia-a002.ps1` builds, judges and checks everything again. `-VerifyManifest` checks the files. All figures come from `oracles/tables.py`, see `receipts/tables.txt`.
