# apate-a001

A tile that lies. `qst` and `qst-v3` look for a signal in wrong signs that fall at random. Apate gets the same number of
wrong signs and places them on purpose, knowing the tracker, its state and the keys to come. Named after the goddess of
deceit. It comes with the answer to its own question: a tracker that is as hard to fool as any tracker can be.

Status: `proposed` / `HOLD`. Checked by AI only. Integers only, nothing beyond Odin's `core` and the sealed trackers of
`qst-v3`, which are imported and not changed.

## The game

Sixteen signs a tick, 200 ticks, a hidden key from 1 to 15 that changes every 20, 50 or 200 ticks. The liar has a purse of
signs it may turn over the whole episode. It wins a tick when the tracker names a wrong key.

## What a lie costs

Wrong answers in 200 ticks, a new key every 50, first of two episodes. "Chance" is the same number of wrong signs in random
places.

| Signs turned (share of all) | V2 | V2 with sign | V3 | **Shield** | V3 by chance | Shield by chance |
|---|---|---|---|---|---|---|
| 16 (0.5 %) | 6 | 6 | **4** | 6.3 | 0.0 | 2.6 |
| 80 (2.5 %) | 23 | 23 | 21 | **18.5** | 0.0 | 2.4 |
| 160 (5 %) | 44 | 47 | 41 | **33.7** | 0.0 | 2.1 |
| 320 (10 %) | 88 | 94 | 82 | **64.3** | 0.3 | 1.8 |
| 800 (25 %) | 200 | 200 | 200 | **155.0** | 5.7 | 6.1 |

- **Every tracker without a die falls for three and a half to four signs a wrong answer**, and for all 200 answers at 25 %.
- Against V3 the attack is not a loud forgery. It turns four signs so that the truth and another key fit equally well, mostly
  right after a change of key, and keeps doing that. A tracker that waits for proof never gets any. At 25 % this is the main
  attack on every tracker without a die. At 10 % the attacks on the two V2 mix it with forgeries of up to eight signs, and
  against the shield with known sign forgeries are the main attack.
- A single wrong tick out of the calm costs 6 signs against V3 and 7 against V2, found by trying every mask.

## The limit

There is a mask four signs away from four keys at once, one of them with all signs turned. Shown on every tick it says
nothing about which one is the truth, so any answer is wrong for three of the four on average. Hence nobody, with whatever
memory or luck, can promise that a wrong answer costs more than **16/3 signs** (6 if the signal never arrives turned).
All 65,536 masks were gone through; none gives a lower limit.

## The shield

`SHIELD` is V3 behind a secret die with 192 sides. Each key gets 192 - 9 sides for every mismatch it had in the last four
ticks; all other sides follow V3. The shares always fit on the die, and that gives the promise on every tick, whatever the
liar does: *sides that are wrong ≤ 9 × mismatches of the truth*. Over time a wrong answer costs at least 16/3 signs, which
is the limit, apart from a toll of at most 2 1/4 answers for each change of key and a little at the start.

On ordinary noise it costs little. Right answers in percent, average over ten noise levels from 0 to 45 %:

| Ticks between changes | V2 | V3 | **Shield** | V3, sign known | **Shield, sign known** |
|---|---|---|---|---|---|
| 20 | 70.15 | 78.55 | 77.52 | 79.46 | 78.08 |
| 50 | 79.39 | 88.76 | 88.32 | 89.82 | 88.93 |
| 200 | 86.24 | 95.77 | 95.62 | 96.78 | 96.14 |

## Limits

- **The die must be secret.** The promise says nothing about a liar who knows the next throw; that game was
  not played.
- **Small lies hit the shield harder than V3**: up to 40 signs in 200 ticks V3 is as good or better, because the shield
  hesitates after every change of key. Without any noise that costs it 1.3 points at 50 ticks a key.
- **The shield does not stop a rich liar.** At 25 % it is still wrong on three of four ticks. Nobody can do much better.
- **The long attacks are the best ones found**, not proven best. A search with more states changed the figures for V3 and
  the shield by less than about 1 % (one small purse: 5 %), those for the two V2 by up to 10 %: they may be worse off than
  shown. What the shield promises does not depend on the search.
- Only games of 16 signs. Single targets were not attacked.

## Two ideas that failed

- **A floor and a ceiling on the threshold of V3**, my first plan: worse than V3 itself (44 wrong instead of 41 with 160
  signs), because it only helps the liar to hide a change.
- **The die without a memory** (one tick instead of four) reaches the limit exactly, 150.0 wrong answers for 800 signs, but
  is wrong on 5 % of the ticks at 10 % ordinary noise, where V3 is at 0.2 %. `trials/window.odin` compares window lengths.

## Use

```odin
s: apate.State
behind := apate.track(&s, .SHIELD, signs)                       // a one is a negative sign
key := apate.throw(.SHIELD, &s.count, behind, secret_side)      // 0..191, fresh and secret for every tick
```

To attack: `scheme` works out all purses at once, `way_there` reads one attack back, `suffer` plays it on the tracker, `seal`
gives it a receipt. `cold` stores attacks; loading plays them all again. There is no key: this catches damage, not somebody
who makes up other attacks.

## Checks

`INSPECTION-AND-CLEANUP.md` lists what was found wrong on the way and what is still open.

`build-apate.ps1` runs everything and seals the receipt and the manifest. It stops if `qst-v3` is not the sealed one.

- 7 gates. In 48 small games (2 to 4 ticks, up to 8 signs) the liar is compared with every attack there is, and is equal in
  all of them.
- `oracles/verify_apate.py` plays all 256 long attacks again on trackers written in Python and finds both limits again.
- `trials/mutants.py` breaks one line at a time, 39 of them, and expects a check to notice.
