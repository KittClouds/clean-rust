# Labyrinthia a002: the wave and the map

A quantum wave looks for a hidden door in a maze and races somebody with chalk and a perfect map. In small mazes the map wins. In big ones the wave needs fewer steps than anybody on foot possibly could.

**Play:** open [demo/labyrinthia2.html](demo/labyrinthia2.html). Race them, run a hundred races at once, or let the wave draw the way out while you put walls in front of it.

The first tile, [labyrinthia](../labyrinthia/README.md), stays as it was sealed.

## What is new

- **It feels its walls.** A cell shares the wave among its open doors only.
- **It comes in through a small mouth,** a third as wide as a door. Then part of the wave settles into the pattern of a current flowing from the mouth to the door, as if the maze were made of wire. That part never gets stuck.
- **A weak try is not thrown away.** An echo turns the signs at the door, lets everything run back home, turns the sign at the mouth and runs out again. Each echo costs twice the way and makes the find much likelier.
- **The rival is stronger too.** It always walks to the nearest cell it has not entered, by the shortest way it knows.

## What came out

Average steps until the door is found. The door can be in any cell. Seed 0x4C410200, 40 to 200 mazes of each kind; the wave's plan was chosen on other mazes. "Anybody on foot" is half the number of cells: no walker can do better on average, not even with the plan of the maze in hand.

| Maze | Wave | Map | Chalk | Anybody on foot | Mazes where the wave beats the map |
| --- | --- | --- | --- | --- | --- |
| 16 x 16, 60 % loops | 415 | 143 | 173 | 128 | 0 of 200 |
| 32 x 32, 60 % loops | 940 | 637 | 769 | 512 | 20 of 200 |
| 64 x 64, 60 % loops | 2,409 | 2,477 | 3,239 | 2,048 | 67 of 120 |
| 128 x 128, 60 % loops | **5,460** | 10,446 | 13,451 | 8,192 | 74 of 80 |
| 256 x 256, 60 % loops | **11,032** | 41,236 | 58,015 | 32,768 | 40 of 40 |
| 128 x 128, 35 % loops | **7,591** | 11,109 | 13,155 | 8,192 | 68 of 80 |
| 256 x 256, 35 % loops | **17,584** | 38,347 | 54,442 | 32,768 | 37 of 40 |
| 128 x 128, 20 % loops | 13,374 | 11,066 | 13,618 | 8,192 | 26 of 80 |
| 128 x 128, no walls | **3,836** | 8,991 | 13,308 | 8,192 | 77 of 80 |

- **Twice the side costs the wave a little more than twice the steps, and everybody on foot four times.** So the lead grows with the maze.
- **Against the first tile** the middle maze of 32 x 32 with 60 % loops went from 292,082 steps to 913 (medians).
- **With one way only, the wave loses badly.** At 32 x 32 half of those mazes cost it more than a million steps; the map needs 776.
- **It draws the way out.** Add the wave up over time and only the current stays. In mazes with one way only it was brighter on every cell of the way than anywhere else, in all 150 mazes tried.
- **Proved in Lean,** for every finite maze: nothing of the wave is lost in a tick, the current stands still, the share of the wave that is the current never changes, and no walker beats half the maze. See [proofs/current.lean](proofs/current.lean).
- **It is tender.** If one sign in ten thousand turns by chance in each cell and tick, it still finds the door in 53 % of the tries instead of 65 %. At one in a thousand 8 % are left.

## What it is not

- A simulation. This computer finds the door faster the ordinary way; steps count what a real wave would need.
- A race of one against one. A crowd of walkers spreading through all doors at once would be faster than both.
- The wave knows the size of the maze and how many loops it has, because its plan was chosen for such mazes. It is not told where the door is.
- At 128 x 128 with 35 % loops it is only just below the bound (7,591 against 8,192). In a pilot it was once just above.
- Numbers are whole, in units of 2^-60, but rounded, unlike in the first tile. The library says how large the error can be.
- That such waves can beat walkers this way is known in theory (search by electric flow, Belovs and others, from memory, not looked up). Nothing here is claimed to be new.
- Times on this computer were taken while it was busy (`QUIET_HOST_BLOCKED`): about 73 µs for a tick at 64 x 64.

## Use it

```odin
import old "labyrinthia/src"
import la "labyrinthia-a002/src"

N :: 64 * 64
x, y: [4 * N]i64; wire: [4 * N]u32; open, cells: [N]u8; path: [N]u32
dice := old.Dice{7}
old.dig(64, cells[:], path[:], 60, &dice)          // 60 % of the walls opened again
w := la.Wave{x = x[:], y = y[:], wire = wire[:], open = open[:]}
la.set_up(&w, 64, cells[:], 0, 1234, 3)            // from cell 0, the door in cell 1234, the mouth a third of a door
la.at_mouth(&w)
for _ in 0 ..< 204 {la.step(&w)}
for _ in 0 ..< 3 {la.echo(&w, 204)}                // la.price(204, 3) ticks in all
p := la.chance(&w, 1234)                           // over la.ONE
```

`src/` the wave and the walker · `cli/` the marks of [GATES.md](GATES.md) · `oracles/` independent checker · `trials/` planted faults, page against library · `proofs/` Lean · `build-labyrinthia2.ps1` does everything.

Status: proposed, HOLD. Reviewed by the AI that built it, by nobody else. See [INSPECTION-AND-CLEANUP.md](INSPECTION-AND-CLEANUP.md).
