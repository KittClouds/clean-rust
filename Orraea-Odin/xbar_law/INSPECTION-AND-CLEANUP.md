# xbar-law-a001: inspection and cleanup

Review: the author's own (AI). No human and no second agent has looked.

## Inspected before building

- Read `bnd_law`, `act_law-a004` and the type layout of `attn-law-a001`: law and boundary forms, receipts, snapshot, timing,
  noise. Nothing is imported from them. The snapshot layout, load measurement and build script follow `act_law-a004`.
- The crucible files named in the request are not on this machine. The world and bank printed in the request were rebuilt
  in Python first and gave the printed noise-free figures (636 over 32 points, 2635, 979, coverage 35 and 11).
- Selection rules were compared on seeds from 910000 and 930000 before the gate seeds (31000 and up) were used. Nothing
  was changed after the gate seeds had been seen.

## Defects found and repaired

1. **A refused law acted as a rival.** The first design made every composition beat the best single law by four sigma even
   when that law had failed its own gate. The true modulation under `BELL` noise was found in 26 of 60 draws although it
   verified in 59. A composition must now only leave less than a refused law; with that, 59 of 60, and no new false
   compositions in 3,200 noise draws.
2. **The upgrade gate chose and judged on the same half.** Now half A chooses and half B judges. Counts stayed about equal.
3. **Conservation was true by construction.** The residual came from the same table as the prediction. Now the composition
   is worked out again from its description, and a disagreement with the shared table is refused. A test damages the table.
4. **`GROWS` was half as strong as described** (±4 instead of ±8 on this world). Corrected before the gate runs.
5. The checker crashed where no band exists. Corrected.
6. Seven planted faults were not caught at first, three because they did not compile. Tests were added for the region
   recheck, the second axis, ties parted by half B, each end of each input range, and damage to the digest alone.
7. One sealing run stopped with 49 of 52 faults caught: three copies did not link because the machine was short of memory.
   The fault script now builds three at a time instead of six, and once more when no source line is named.
8. After attempt a001 was registered, its README still said that no quiet timing was sealed. Attempt a002 corrects the two
   documents and the manifest. Program, results and receipt are those of a001.

## Departures from the specification

- An extra status `OK_WITH_RESIDUAL`: an accepted composition with something left over is not called `OK_EXACT`.
- `residual_has_shape_a004` does not block compilation. It says "no shape" for the gate chain and the gate modulation, so
  blocking on it would lose both. It sets a receipt flag.
- A pipeline whose first law can only give 0 is also refused as a dead wire.
- `COMP_SWITCH` is tried for every pair, not only for pairs that cancel. Only those that cancel are marked as downgraded.
- Budget: the work the specification asks for fits (about 40 CPU seconds; no program above 512 MiB resident). The
  planted faults, which it does not ask for, bring the whole script to about 300 CPU seconds. The Odin compiler commits
  more than 800 MiB while staying near 300 MiB resident. Figures are in the receipt.

## Checked after building

- Every number and receipt field again in Python; interval rules against trying every input on 3,000 random laws; admitted
  pipelines against their ranges on 4,000 random triples; bands against every possible band on 300 random cases.
- 52 planted faults, all caught: 49 by the tests, 2 by the gates, 1 by the checker.
- 12,000 noise draws and 9,000 noise-free targets with fresh observations and banks (`receipts/attacks.txt`).
- 114 files of `act_law`, its three successors and `bnd_law` still match their own manifests. `crossbar` and
  `attn-law-a001` were not touched, but are not checked by the build.

## Unresolved

- The limits in `README.md`, above all: the six-observation rule leaves 394 of 9,000 noise-free targets with a residual,
  and the shape test is blind to most laws.
- Only laws that read `x0` in the gate bank. Laws that read `x1` are covered by the tests and the random attack.
- The timing was sealed on the second try of the last run; several earlier tries were refused because another program kept
  the host busy. The 95th percentiles are up to 1.8 times the middle values, so the host was not still.
- Only one size (128) is gated and timed; 256 observations with 8 laws has one test.

Removed: the Python prototype (kept outside the package while building) and the copies made for planted faults.
