# napkin-a001

The pencil predictions about tile combinations of 2026-12-24, tried out in one full factorial sweep of 180 seconds on the
graphics card, through the Hephaestus Vulkan runtime. 820 cells, 1,556,480 games each, 1,276,313,600 games in all.

The games are small models of the ideas. The GLASSWING, Kintsugi, Apate and time-echo tiles themselves do not run here.

That perfect coverage is the reason for the Fano result was already in the Discovery Atlas
(`fano-wiring-lets-small-tiles-see-every-pair`); new here are the random control, the wirings for three lanes, and the noise.

## What came out

Predictions were written first ([PREDICTIONS.md](PREDICTIONS.md), unchanged since; SHA-256 `0a21eb55…3aa03`).

| Prediction | Result |
|---|---|
| A1 wiring solves exactly the lane groups it covers | held, all 18 figures within 0.06 points |
| A2 the same for AND as for XOR | held, 0.11 points |
| A3 nothing uncovered is solved | held, 0 cases |
| A4 coverage and noise do not interact | **wrong** in 4 of 144 settings, up to 8.8 points |
| B1 a perfect ruler hears every echo in a closed cycle, half of them in open time | held, 0.07 points |
| C1 the Fano law heals any 3 of 7 lost, 80 % of 4 | held, 0.09 points |
| C2 one wrong cell always heals, also with one more lost | held |
| C3 two wrong cells heal in 1 - 1/(2^bits - 1) | held, 0.02 points: 0, 66.7, 93.3, 99.6 % |
| D1 the liar's third stays, however long the code | held, 0.07 points: 75 % and 66.7 % from 8 to 128 signs |
| D2 random errors fade with length | held: 3.8 % at 32 signs, 0.007 % at 64, none at 128 |

**Why A4 was wrong.** Covering more groups means more candidates to choose from, and with few samples or many wrong labels a false
candidate wins more often. In size 13 with pairs the perfect wiring looks at 78 different groups, the ring at 39; on the
targets both cover, the ring was up to 8.5 points better. Where both look at equally many groups (7 lanes, 3 needed) the gap
stays under 1.7 points. This explanation came after seeing the numbers and has not been tested on its own. In total the perfect
wiring still solved the most in 131 of 144 settings; in the other 13 it was behind by at most 0.13 points.

**What explains the differences** (share of the variance between cells, main effects and pairs):
wiring game: lanes needed 41.6 %, size 14.2 %, noise 11.5 %, wiring 6.6 %, samples 5.2 %. Echo game: closed or open time
45.9 %, shape of the unit 40.5 %. Healing: number of wrong cells 40.6 %, of lost cells 23.5 %, both together 23.9 %, the law
itself 2.1 %. Liar: placed or random 62.8 %. These shares depend on the levels chosen.

## Run

`build-napkin.ps1`, then `napkin.exe sweep 180 SPV_DIR OUT.tsv`; `replay 95` plays the same games again;
`parity 1024` compares with the processor. `python -I -B oracles/judge.py OUT.tsv JUDGE.json` judges.
Output: `C:\orraea-odin-target\napkin\a001`.
