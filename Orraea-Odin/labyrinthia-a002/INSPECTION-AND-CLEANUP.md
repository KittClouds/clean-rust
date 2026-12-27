# Inspection and cleanup, labyrinthia-a002

2026-12-26. Reviewer: the AI that built it (Claude, Opus 5.6). No human and no independent reviewer has looked at it.

## Inspected before building

- The first tile, Labyrinthia a001: checked against its manifest, nothing changed, and left alone. Its dice and its way of digging mazes are used from where they are; its wave is measured again here for comparison.
- Its weak spots: a wave that treats closed doors like open ones, starts over after every look, and was compared with a simple walker with chalk.

## Tried and thrown away

- Feeling the open doors and using echoes, but without a mouth. Good from corner to corner in an open square. For a door anywhere it is hopeless in half the mazes: such a wave is only on every second cell at a time.
- Going on from the cell where the wave was found, instead of starting again. Three to ten times dearer than walking, in every maze tried.
- Both were tried in quick sketches with rounded numbers, not kept as evidence. The first is still measured in the run ("feels").

## Defects found and repaired

1. The mean over mazes was ruined by single hopeless mazes, where the door is farther away than the wave runs: it said 13 million million ticks. A hopeless maze now counts as 1,000 million ticks, and the median stands beside the mean. With 0 % and 20 % loops the mean is still a poor number.
2. My first mark asked the wave to beat everybody on foot at 128x128 with 35 % loops. It does so only by a hair or not at all, so the mark was taken back to 60 % before freezing. The result is reported as it is.
3. Two planted faults were missed at first: a walker who does not choose fairly among equally near cells, and a plan that never uses echoes. A test with an exact figure and a check of the plan were added; both faults are caught.
4. A figure in my own test, 9 moves for the longest way through a small ring, was wrong. By hand it is 10, and that is what the program said.
5. The page let the bright first cell drown everything else, and said its scale doubles where it goes up fourfold. Both repaired.

## Second look, trying to prove it wrong

- *Does the wave get a hint?* The door does one thing: it turns the sign of what is in its own cell, as a walker sees the door only when standing in it. The wave knows the size of the maze and how many loops it has, because its plan was chosen on such mazes. The walker with the map does not use that. The bound for everybody on foot holds even for one who has the plan of the maze.
- *Is every tick paid?* The page runs whole tries tick by tick and compares their number and their result with the price and the formula. The library runs 360 echoes in full.
- *Was the plan fitted to the mazes that count?* No. The checker finds the plan's price again on the mazes for practice. Choosing it on the wrong mazes is one of the planted faults, and it is caught.
- *Is the walker weak on purpose?* It goes to the nearest cell it has not entered. It needs 7 to 51 % more moves than the bound nobody can beat, so no other walker could save more than a third of them.
- *Is one against one fair?* A wave is everywhere at once. A crowd that spreads through all doors together would be at the door after as many ticks as it is far away, sooner than the wave. The comparison is with one walker.
- *Is it exact?* No, and that is a step back from the first tile. Its numbers grow by a bit or two with every tick, and here there are up to twenty thousand. These numbers are rounded at 2^-60. The library says how far off it can be, the checker repeats small mazes with fractions, and running back shows the error to be far below the bound.
- *Was the proof there before the run?* No. The run was sealed first, because the computer had too little memory left to load the library for proofs. The proof was then written again without that library, in a form nearer to the program: five doors for each cell, one of them the mouth. It changed nothing in the program.
- *Does the proof talk about this program?* It is about the rule, for all finite mazes with doors of any width, not about the Odin code and not about rounding.

## Run again after the repairs

Pilots 2 and 3 after 1 and 2; the planted faults after 3; a fourth pilot through the whole build script; then the run that counts, with a seed used for the first time.

## Cleaned up

Pilots, test programs and copies with planted faults lived in `C:\orraea-odin-target\labyrinthia2` and were removed after sealing. Two earlier versions of the proof were thrown away. While adding the tile to the shared catalogue the line endings of `tiles.json` were changed by mistake and put back at once. Nothing was committed.

## Not solved

- With one way only, or few loops, the walker keeps winning, and nothing here changes that.
- The largest mazes have 65,536 cells. That the lead goes on growing is what theory leads one to expect; it is not proved here.
- The mouth is a third as wide as a door in every maze. Other widths were only sketched.
- Noise is worse for this wave than for the first, because a try is much longer.
- Known results are named from memory; nothing was looked up.
