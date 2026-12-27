# harmonia-a001

The tile that wants to get along. It sits down beside a tile it has never met, feels from outside what the other one is missing, and becomes that. It copies
nobody, beats nobody and has no score of its own.

**To play with it, open `demo/harmonia.html` in a browser.** Pick a tile and a weather, watch what Harmonia grows, and break some lights. Then let the
yes-sayer try.

Status: `proposed` / `HOLD`. Checked by AI only. Whole numbers only, no heap use in `src/`.

## Results

15 tiles of this house, 12 kinds of weather, 24 lives each: 4,320 lives of 2,048 ticks. Harmonia had practised on made-up toys only and met these tiles once,
with rules and predictions written down before ([PLAN.md](PLAN.md)). Right answers in percent, on the same lives:

| | alone | with Harmonia | with somebody who knows the truth |
| --- | --- | --- | --- |
| **all lives** | 50.3 | **62.1** | 68.6 |
| calm | 98.7 | 98.7 | 98.7 |
| a new word every tick | 51.5 | 51.5 | 52.1 |
| rain: 30 % of the wires lie | 57.2 | **71.8** | 74.3 |
| gusts of pure noise | 69.4 | 72.9 | 78.9 |
| broken wires | 38.8 | **46.5** | 49.8 |
| all wires plugged in wrong | 21.2 | **52.8** | 77.6 |
| three voices taking turns | 51.9 | **62.4** | 63.1 |

- A helper picked by lot: 13.1. The helper that suited the practice toys best: 51.2.
- **Without the three weathers with turned wires**, where turning the ears does most of the work: 60.6 alone, 66.7 with her, 68.4 with the truth.
- **There is room above her.** Picking the best of 192 fixed helpers for every pair of tile and weather afterwards (no turned ears, first eight lives, no turned wires)
  gives 73.8 against her 66.7. Such a helper is there from the first tick, while she only listens for the first quarter of these lives, and she often stays
  at rest because a gain is not clear to her yet, most of all in gusts and with broken wires. The best single one for everybody gives 62.9.
- 79 of 180 pairs became clearly better, **one clearly worse**: the twin cell with broken wires (-5.2 points). In 46 of 4,320 lives she cost more than one point.
- **She knows when to stay out of it.** In calm weather, and when every tick brings a new word, she always rested.

**What she becomes** at the end of a life, in percent: turned ears for wrongly plugged wires (71), a drum with a memory for three voices (69 and 55), a memory for rain
(41), bandages for broken wires (28), patience for gusts (16).

**The yes-sayer.** Grown the same way, but led by what feels good, it always ends as an echo. The neighbour then hears itself to 98.6 % and is right 8.0 % of the
time; with Harmonia it hears itself to 61 % and is right 66 % (720 other growths). In a few lives Harmonia grew a *little* echo, a quarter of
the wires or so, because that works like a memory. The dose is the difference.

**Special encounters**

| | |
| --- | --- |
| Weather that changes unannounced | 49.5 alone, 54.5 with Harmonia, 58.8 with the truth. Healing sheet and QST-V3 for lanes lose a little |
| A second Harmonia beside the pair | rests in 578 of 720 cases. If it does not, it tends to be too much: 65.8 with one, 64.7 with two |
| A neighbour that hears nothing | rests in all 96 cases, no gain: she does not do her neighbour's work |
| Apate, who lies on purpose | 320 lies: V3 59.0 alone and 59.0 with her. QST-V2 55.2 and 75.5. She is not used against her neighbour, but hardly a shield either |

## What was predicted

Held: better than alone, random and the one-for-all helpers; mostly rest in calm weather and among new words; the yes-sayer feels best and is worse than alone;
tiles without a memory gain more (13.5 against 10.4 points); a second one mostly rests; and she fails with turned wires where a turned word is a proper word again.

**Did not hold:** "three quarters of what the told one gains" (it is 65 %), and "no pair clearly worse" (one is).

## How she feels it

A neighbour is a box with an ear, a voice and a button. The question is: *say your answer in your own voice; does the world sound like that the next
four times, more than it usually does?* The next wires were not there when the answer was given, so agreeing with everything gains nothing.

Every 512 ticks she replays what came in to a second copy of the neighbour, tries every shape that differs in one organ, keeps the clearest gain (three standard errors),
and goes on until nothing clearly helps. Often that is at once: then she rests. She never touches the neighbour she lives with.

| Organ | What it does |
| --- | --- |
| ears | turn all wires back by some places |
| bandage | turns wires over that keep contradicting the voice |
| memory | every wire remembers 2 to 32 ticks, the neighbour hears the vote |
| drum | up to four speakers in turn, each with its own memory |
| patience | a new answer must come one to three times more |
| echo | some or all wires repeat what the neighbour said |

## Use

```odin
import ha "../harmonia/src"

n := ha.Neighbour{wires = 16, words = 15, inside = &tile, wake = wake_it, hear = hear_it, say = say_it}
spare := ... // a second copy, for rehearsals
h := new(ha.Harmonia)          // about 6 KiB
ha.harmonia_start(h)
word := ha.live(h, &n, &spare, wires) // once a tick
```

```powershell
powershell -ExecutionPolicy Bypass -File build-harmonia.ps1
```

`-VerifyManifest` only compares the files with the manifest.

## Limits

- **Some mistakes sound right.** A healing sheet turned by whole rows is a proper sheet with another word, and a turned lane is another lane. She reaches 25 of 77 points
  on the sheet and none on the lanes. Nobody could tell from outside.
- She needs a neighbour that can say its answers as wires, and a world in which a word stays for a while. If every tick is new, she can only rest.
- She needs a second copy to rehearse with and asks it about 138,500 questions in a life of 2,048 ticks. That is a lot of thinking for one friend.
- The weathers are mine. The practice toys had weathers of the same kinds with other numbers. Real trouble may come in kinds for which she has no organ.
- With few wires (the twin cell has six) broken ones can fool her into turning her ears.
- Apate planned the lies against the tracker alone. A liar that knows Harmonia was not tried.
- Predicting the next input to learn without a teacher is an old idea; nothing was looked up, and no claim of novelty is made.
