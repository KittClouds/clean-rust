# synodia-a001

Two exact, whole-number Odin libraries in one package.

- `stab/` holds states of up to 1,024 entangled qubits as plain bits, in 512 KiB.
- `src/` is the surface code: a sheet of d x d cells that stores one qubit in none of its cells but in all of them together, and heals.

**To see it, open `demo/synodia.html` in a browser.** Damage cells, watch the lights find each other, and try to change the
hidden bit with as few hits as you can.

This is ordinary computing that follows the quantum rules exactly. It uses no quantum hardware and claims no speedup.
Status: `proposed` / `HOLD`. Checked by AI only. No heap use, no floating point, no division in `stab/` and `src/`.

## How the sheet heals

Between the cells sit d*d - 1 checks. Each asks its two or four neighbours one question, "odd or even?", and learns nothing about the
stored qubit. A chain of damage shows only at its two ends. These lights, or particles, are all the healer sees. It has to guess
which belong together. A wrong guess usually does no harm: damage and repair then form a closed loop, which changes nothing. Only a
chain from edge to edge changes what is stored.

| Healer | Idea |
| --- | --- |
| union | every light grows a patch until patches meet, then each patch heals inside itself |
| match | finds a repair with the fewest steps, exactly |

## Results

Share of sheets whose stored value was changed, 20,000 tries each:

| Cells flipped | bare cell | 5 x 5 | 9 x 9 | 13 x 13 |
| --- | --- | --- | --- | --- |
| 4 %, union | 4 % | 1.7 % | 0.6 % | 0.2 % |
| 4 %, match | 4 % | 1.4 % | 0.4 % | 0.1 % |
| 8 %, match | 8 % | 7.7 % | 6.5 % | 5.2 % |
| 12 %, match | 12 % | 17.9 % | 21.0 % | 23.0 % |

So size helps below a limit and hurts above it. Where 9 x 9 and 13 x 13 cross:

| Damage | union | match | published, for endless sheets |
| --- | --- | --- | --- |
| flips, checks never wrong | 9.5 % | 9.8 % | 9.9 % and 10.3 % |
| flips and misread checks (7 against 9) | 2.3 % | 2.8 % | 2.6 % and 2.9 % |
| X, Y and Z, two healers apart | 14.3 % | 14.8 % | about 15 % |
| the same, healers whispering | 15.5 % | 16.9 % | |

- **Whispering:** a Y is a flip and a phase at once. When one healer flips a cell, the other treats that cell as lost. At 15 % damage on
  13 x 13 this lowers the failures from 29.5 to 21.0 % (union) and from 23.6 to 17.3 % (match).
- **Lost cells** whose places are known: up to 50 %. A lost square of 8 x 8 in a 9 x 9 sheet still heals, wherever it is.
- **Every** way to hit up to (d-1)/2 cells heals, tried one by one for d = 3, 5 and 7.
- **Teleporting a protected qubit** from one 13 x 13 sheet to another, 507 cells, with 3 % of all cells hit: it arrived 1,191 of
  1,200 times. A bare qubit arrived 22,644 of 24,000 times (94.4 %).
- **Loops:** measuring only along a closed loop tells whether an odd number of particles is inside. 300 of 300 were right.
- **1,024 qubits:** 30,000 random gates and back again gives exactly the starting state. A qubit teleported 511 times in a row
  arrives, for all six axis states.

At d = 5 the checker worked out the exact rates from all 2^25 ways to flip cells. At 8 %: union 8.783 %, match 7.684 %, the best
healer there can be 7.673 %. Timings are in `receipts/timing.json`.

## Use

```odin
s := new(st.State)
st.init(s, 1024, seed)
st.h(s, 0); st.cx(s, 0, 1)
minus, tossed := st.measure(s, &pauli)

p := new(sy.Pair_Healer)
sy.pair_init(p, 13)
sy.heal_sheet(s, p, 0, .UNION)      // cells 0..168 of the engine become a sheet, or are healed
```

Without the engine: `graph_init`, `particles`, then `heal_union` or `heal_match`, then `judge`.

```powershell
powershell -ExecutionPolicy Bypass -File build-synodia.ps1
```

## Limits

- **Only Clifford gates:** H, quarter turns, CNOT, CZ, Paulis and their measurements. Nothing here can hold a T gate, and that is what
  makes 1,024 qubits possible at all.
- Preparing the sheets is free of damage in the teleport test, and the checks of the arriving sheet are read without error. The checks are
  measured directly; a real machine needs extra qubits and gates for them, and its limit is then well below 1 %.
- Damage hits each cell on its own. Damage in clumps, or damage chosen by an enemy, is worse: (d+1)/2 cells are enough.
- One stored qubit costs d*d cells. For ordinary information, plain copies are far cheaper and survive almost 50 % flips.
- `heal_match` refuses more than 255 particles. d is odd and at most 17.
- `heal_union` looks at every edge in every round. The published version is faster on very large sheets.
- The crossings come from two sizes and straight lines between few points; they are rough.

Based on published work: Kitaev; Dennis and others; Aaronson and Gottesman; Edmonds; Delfosse and Nickerson. Healers that share what they
know are also known. The published numbers are quoted from memory, not looked up.
