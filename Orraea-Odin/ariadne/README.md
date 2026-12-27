# ariadne-a001

Synodia and Theseus brought together: a sheet of cells that stores one qubit, kept by small healers of which none is in charge and none is safe.

**To play with it, open `demo/ariadne.html` in a browser.** Hurt squares, break healers, set a corner on fire. Then take the tick off
"Healers mend each other" and watch the sheet die.

In Synodia one healer sees every light on the sheet, and it never breaks. Here there are d*d - 1 healers, one at each check. Each sees whether its own
two to four cells are odd, and the memory of the eight healers around it. Its rule is a program of 95 instructions in that same memory,
where it breaks like everything else. A broken healer cannot repair its own rule; the neighbours vote on the odd word and write theirs over it.
There is no clock: the healers wake one by one in random order.

This is ordinary computing that follows the damage on a surface code. No quantum hardware. Status: `proposed` / `HOLD`. Checked by AI only. No heap use,
no floating point, no division in `src/`.

## Results

**Everything breaks at once**: at each waking, with a chance of 0.03 % each, a cell is hit, a look at the cells is wrong, the whole memory of the healer is
replaced, a wire lies. After 3,000 moments, about 0.9 hits for each cell, the healers finish in peace. Values lost:

| The memory becomes | d = 5 | 9 | 13 | 17 |
| --- | --- | --- | --- | --- |
| blank | 29.3 % | 2.7 % | 0 of 200 | 0 of 200 |
| junk | 26.0 % | 3.0 % | 0 of 200 | 0 of 200 |
| mad: harms a cell at every waking | 60.0 % | 9.7 % | 1.0 % | 1.0 % |
| cancer: the same, and copies itself over neighbours | 67.3 % | 26.3 % | 7.5 % | 3.0 % |

**Every part is needed.** The same trial at d = 9 with blank healers: if nobody mends a neighbour, all rules are gone and 32 of 32 values lost. If the
healers go to a light at once, without patience, 75 % are lost. If they work only at the end, 71.5 %.

**Breakable rules cost little here.** With rules that never break 1.7 % are lost, instead of 2.7 %; that is within chance.

**The rules are very robust.** With 5 % of all wakings striking a healer, about 1 % of the healers are broken at the end, 3 % with cancer. A wiped square of
10 by 10 healers always came back. But a last good healer alone among blank ones believes the majority and wipes itself, in 10 of 10
trials. The same trust in the majority is what stops the cancer.

**Size stops helping.** Over 300 moments, all four at the same rate, lost at d = 9, 13, 17:

| 0.1 % | 0.2 % | 0.3 % |
| --- | --- | --- |
| 3.9, 1.6, 0.7 % | 17.4, 12.9, 11.9 % | 36.6, 34.5, 40.2 % |

**Having nobody in charge has a price.** Flips once at 4 %, then peace, d = 13: 2.8 % lost here. Synodia's healer that sees everything lost 0.1 % at the same
size and rate. Bigger is better below about 6 to 8 % here, below about 9.8 % there. Of all pairs of damaged cells at d = 7, all of which could be healed,
the healers lose 45 of 2,352.

## How a healer works

It keeps four numbers: how far the nearest light is to the right, below, to the left and above. Each is one more than the smaller of two neighbours'
numbers. So the news of a light spreads by one step at a waking. A light waits more than twice as long as the nearest other one is far away, then turns the cell on
the way to it. Lights walk towards each other or to a rim, and close pairs meet first. The whole rule, with comments, is `rules/healer.rule`.

## Use

```odin
healer, _ := rules.assemble(rules.HEALER)
cancer, _ := rules.assemble(rules.CANCER)
w := new(ar.World)
ar.create(w, 13, &healer, seed)
w.fast = true                           // the same outcome, sooner
w.enemy = cancer
w.rates = {cell = 300, look = 300, tile = 300, wire = 300} // of a million
for _ in 0 ..< 3000 {ar.moment(w)}
end := ar.finish(w)                     // KEPT, LOST or RESTLESS
```

```powershell
powershell -ExecutionPolicy Bypass -File build-ariadne.ps1
```

## Limits

- What cannot break: the machine that carries out the instructions, its registers during a waking, the random order of waking, and the sheet's shape.
- At most d = 17. Whether the gain from size goes on for ever at some low rate is not shown. For simple rules like this one in two dimensions it
  probably does not; those with a proof use a hierarchy.
- Only four enemies were tried, with one mixture of rates. A cancer that writes to more than one neighbour at a waking, or that imitates the
  rule, was not tried.
- The damage is X, Y and Z on cells and wrong looks. Reading the checks does not spread damage here, as it does in real devices.
- The rule is the best of about ten that were tried, not the best there is.

Healing by neighbours only is a known field: Toom, Gacs, Harrington, Herold and others, and recent work with message passing. Those rules are, as
far as I remember, fixed hardware. Whether anyone has let the rule itself break was not looked up; nothing here was.
