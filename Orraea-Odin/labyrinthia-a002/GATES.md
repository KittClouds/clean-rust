# Pass marks of labyrinthia-a002

Frozen 2026-12-26 after three pilots with seeds 1, 2 and 3 and before the run that counts (seed 0x4C410200, never run before). A fourth pilot with seed 4 went through the whole build script and passed. Nothing below was moved afterwards.

**The rules of the race.** The door can be in any cell but the first, each as likely. Nobody is told where. One tick is one step of the wave or one move on foot. A try of the wave costs every tick it runs, there and back, one tick for each turning of signs and one for looking; if the look fails it starts again from the mouth, and nothing is taken over. The wave's plan (three tries: how long, how many echoes) is chosen on 24 to 100 other mazes of the same kind and size and then used unchanged on the mazes that count. "Ticks" are means over mazes, for the wave worked out exactly from its chances, on foot from four walks in each maze.

**The one nobody beats.** Whoever walks, by whatever rule and even with the whole plan of the maze in hand, needs at least half as many moves as there are cells, on average over the places of the door.

| Gate | What must hold |
| --- | --- |
| LB-G1 true to itself | 60 waves of three kinds in mazes 16x16 for 1,000 ticks: after every tick all chances together are 1, and undone tick by tick each is back at its start, both within the bound for rounding that the library states. No heap is used. |
| LB-G2 echoes | 360 echoes run in full, 8x8 to 32x32: the chance is what the formula says, within a stated bound. |
| LB-G3 current | With one way only, the wave added up over time is brighter on every cell of the way out than on any other cell: in at least 48 of 50 mazes 8x8 after 400 ticks and 45 of 50 mazes 16x16 after 2,000. |
| LB-G4 sizes | 8x8 to 256x256. Up to 32x32 the median of the wave is below that of the first tile's wave. From 128x128 on with 35 % loops or more its mean is below the means of chalk and of the map. At 128x128 with 60 % loops or more, and at 256x256, its mean is below the one nobody on foot beats. Up to 16x16 the map wins, and that is a mark too. |
| LB-G5 noise | Signs that turn by chance during a whole try at 32x32: the more, the fewer finds; at one in a hundred per cell and tick less than a tenth is left. |
| Build | The first tile is byte for byte as it was sealed. All tests pass; two runs byte-identical; no float, no `do`, no division in `src`; the independent checker finds no difference; every planted fault is caught and the copy without a fault passes; the rules of the page agree with the library; the package's own programs stay below 512 MiB. |
