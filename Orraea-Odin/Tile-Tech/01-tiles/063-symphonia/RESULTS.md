# Results, SYMPHONIA a001

Final run: code frozen first (`receipts/FREEZE.json`), then evaluated on seed block 900001, which had never been
drawn. Two runs gave the same bytes. Exact figures are in `GATE-RECEIPT.json`.

## Gates

27 PASS, 6 PARTIAL, 0 FAIL, out of G00 to G31 plus one for RENT (S8).

| PARTIAL gate | What misses |
|---|---|
| G03 synchronization | rings 5 of 16 and chains 0 of 16 synchronize within 4096 ticks, sparse graphs 15 of 16. Star, complete, dense, weighted and hub graphs: all |
| G05 maximum cut | no advantage over greedy search at equal work: 18 wins, 21 losses, 1 tie |
| G07 feature binding | reading the learned scores directly is right; reading them from phases binds 898 wrong pairs with 8 groups |
| G14 phase-coded messages | 14 line reads per symbol; an explicit message needs 1 |
| G22 conservative exchange | totals are exact, but plain per-node gain synchronizes tighter in 5 of 6 graph families |
| G31 sealing, registration | sealed; registration follows and is recorded in `WORKBENCH-RECEIPT.json` |

## The whole pipeline (G26)

16 hidden worlds of 48,000 ticks each. Half way through, every phase moves and the periods change.

- 34,160 runs were due by the hidden schedule and 3 were not. Those 3 came within 3000 ticks after the change, before
  the old schedule could be known to be wrong.
- Once settled, 5876 of 5967 coincidences (98.5%) were served in time.
- It never ran the ambiguous task, the silent one or the one without authority (16,059 refusals of the last kind).
- Pure noise caused no run. When the order line was cut, no work continued past the lease.
- Learning takes time: the median first coincidence run came at tick 2010, and 1654 ticks after the change.
- Reopened states continue exactly after 0, 1, 32 and 4096 ticks (6 of 6), and full replays match. None of 37,360
  single-bit flips in the state image and none of 903 damaged files were accepted.

## Coordination without a conductor (G19 to G21)

No collision in 4.3 million run ticks under loss, duplicates, delay, reordering, drift, clock offsets, partitions
and churn. Leaving out the clock check would have caused 1779. Every node ran, but service can be uneven: with loss,
duplicates and delay together, the worst node got 16% of its fair share. A central planner gives about twice the
running time for a thousandth of the messages.

## Rhythm finding (G16 to G18), F1 in thousandths, forecasts fixed before each tick is seen

| Stream | This | Inherited weights | Autocorrelation | Last interval |
|---|---|---|---|---|
| one rhythm | 1000 | 1000 | 974 | 706 |
| two, coprime | 985 | 1000 | 784 | 248 |
| two, shared factor | 977 | 979 | 923 | 102 |
| two, locked 2:3 or 3:4 | 998 | 745 | 835 | 404 |
| slow drift | 922 | 605 | 845 | 611 |
| 60-tick blackouts | 961 | 1000 | 908 | 541 |
| sudden shift | 864 | 747 | 905 | 636 |
| sudden new period | 793 | 758 | 814 | 648 |
| false alarms on noise, of 16,384 ticks | 118 | 2252 | 1247 | 534 |

On some earlier seed blocks blackouts or drift fell just below the gate's 900 mark, so these passes are narrow.

## Native time and size (one desktop, 9 to 23% other load, fastest batch)

| Item | Time |
|---|---|
| whole coprocessor, one tick | 462 ns |
| rhythm bank asleep, awake | 12 ns, 102 ns |
| relationships, 32 features: compact, full tables | 697 ns, 180 ns |
| compiled obligation per tick; polling with hardware remainders | 3.0 ns; 1.9 ns |
| jump straight to the next of a 1260-tick obligation | 2.9 ns |
| multiply; the same by shifts and adds | 0.12 ns; 0.72 ns |
| save or load a state image, without the disk | 45 µs |

Whole state 37,320 bytes, of which coordination is 32,944, rhythm evidence 2216 and relationships 1560. A context of
relationships takes 512 bytes against 8192 for full tables, at about four times the time.

## How far to trust this

- 13 of 13 planted faults are caught. The first try caught 11: one gate had tested a copy of its rule and another
  had no test for false common rhythms. Fixing the second exposed a real endless loop, now repaired.
- A separate Python version of the rules agrees with every native output it was given.
- Four earlier attempts drew on seed block 10001 and led to repairs. That block is not evidence. After attempt 4
  passed, spare blocks showed the pass was partly luck; see `receipts/SPARE-BLOCK-CHECKS.json`.
- The first run of the frozen code failed G30 because of an ordering mistake in the seal script. The rerun has the
  same gate output byte for byte.
- No earlier SYMPHONIA files exist on this machine, only the two pasted Python crucibles. Comparisons that the order
  asked for and that were not made are listed in `LIMITS.json`.
