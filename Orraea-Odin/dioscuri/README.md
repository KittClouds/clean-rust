# dioscuri-a001

Goes through all the tiles of this house, gives every function in them the same pokes, and shows which ones are secretly the same.

**To look around, open `demo/dioscuri.html` in a browser.** Every constellation is one function, every star a tile that has its own copy. Below it: a riddle
(which of three is the twin?), the almost-twins with what became of them, and the names that mean several different things.

Status: `proposed` / `HOLD`. Checked by AI only. No file of any tile was changed.

## Results

| | |
| --- | --- |
| Functions in boxes | 1,942, from 392 folders; 19 of them planted by me as a test |
| of these poked, and poked with everything their types can hold | 1,899, 1,788 |
| Groups of twins | 205, with 1,199 functions |
| Groups across tiles, copied word for word or not | 126 |
| **of these with texts that differ, all read by eye** | **90** |
| of those, written again in quite other words | 62 |
| Groups in which every input was tried | 24 |
| Almost twins | 33 |

- The most common one lights a single one of 64 lamps for a pair of numbers. 80 tiles have it.
- Counting the lit bits of a 64-bit number is in 37 tiles, written in 12 different ways. All agree.
- Paladin's and Exuvia's checking code, found by Mimesis before, came out again.
- `mix64` is **two different functions**: some tiles add a constant first, others do not. `mix` with two numbers is six. Copy those by content, never by name.

**What is worth knowing:**

- `developmental-memory-observatory-v01`: `isqrt_u64` answers 0 for the very largest 64-bit number (right: 4,294,967,295). Nothing calls it.
- `ophidian-articulus-v-a002`: `exact_floor_div_u64` guesses first and then walks to the answer one step at a time. 2^40 / 3 takes 2.8 million steps, 2^62 / 3
  nearly twelve trillion, and at the very top of 64 bits it never stops. Its remainder helper gives it 32-bit numbers. There it is right, and slow: 16 to 41 steps on
  average for divisors around 50 to 1,000, thousands for a divisor like 3. `trials/slow_division.py` shows it.
- The dice in `aeon` and `orraea-eyes/chiasma_core` stay at 0 for ever if started at 0. Two newer ones have a guard.
- The other almost-twins are meant that way, or two conventions for the same case, such as dividing by 0.

## How it works

1. `tools/scan.py` finds every function that takes and gives only whole numbers and touches nothing else.
2. `tools/box.py` copies the packages to a work folder and puts each function in a box of the same shape.
3. `tools/survey.py` finds out how large the numbers may get before a function crashes or does not come back within three seconds.
4. `cli/` gives all of them the same pokes. First 4,096, in every order of the arguments. Then 16,384 fresh ones, and every large number written anywhere in the
   tiles, one less and one more, in every argument. With at most 16 input bits the second round is every input there is.
5. Same types and same answers to all of it: twins. At least three quarters the same: almost twins.
6. Mimesis learns every box with at most 64 wires. Where it knows all wires (226 functions), its masks must agree with the pokes. They do.

A function that hardly ever says anything but one plain thing (always 0, or its own argument back) is left out: it would be a twin of everything quiet.

```powershell
powershell -ExecutionPolicy Bypass -File build-dioscuri.ps1
```

## Limits

- **Only whole-number functions.** The house has about 21,600 functions; some 19,200 work with lists, structures, floats or text, and those were not looked at.
- **Alike to all pokes is not a proof**, except in the 24 groups where every input was tried. A function that differs on one odd input, whose number stands in no source,
  would be taken for a twin. That is why the 90 groups were read.
- Word-for-word copies across tiles were not read one by one. Their texts are the same, though a helper they call might not be; the pokes say it is.
- `blastema-a002` was still being built and is left out.
- 23 functions could not be built as a copy, and 43 never came back or crashed on the smallest numbers.
- 16 more groups agree as far as they could be tried, and are not called twins.
- What lets a slow function through is a time limit, so a slower or busier computer may compare a few less. The survey that counts is kept in
  `receipts/survey.json`; the build uses it as long as the tiles are the same.
- "Written in quite other words" means: different after names, spacing, comments and the spelling of numbers are taken away.
- Being twins does not say who copied from whom, or that one of them should go. The tiles are frozen evidence.

Comparing programs by their answers is an old idea (random testing for equivalence, superoptimizers, clone detection). It was done here from memory; nothing was looked up.
