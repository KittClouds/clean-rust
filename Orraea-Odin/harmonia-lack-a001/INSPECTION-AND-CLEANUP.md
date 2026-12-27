# Inspection and cleanup: harmonia-lack-a001

One author, an AI, inspected its own work.

## Inspected

- `src/` imports only `harmonia/src`. No truth goes in: `dream_plain` can hand out the words of her own dream, and only the judge asks for them.
- The neighbour she lives with is used by the judge alone; she asks the spare copy.
- The part of a life that is counted (ticks 2,048 to 3,071) is neither listened to nor used for the check.
- The three held-back kinds of damage were not in the practice list (`DEV` ends at world 17) and never run before the judgement.

## Found and repaired before the judgement

1. Too many false alarms in rain (22 %): dreams are a little neater than the world. A margin of three quarters was added, on toys.
2. The talked-into guess had no drum beat and hung the program. It now keeps her own shape.
3. **Glasses that show the world late were approved.** Understanding was compared inside the glasses' own time. It is now counted in the world's time; false inventions almost vanished.
4. A unit test used a toy whose reversed words were again proper words. The toy is now chosen with words by lot.

## After the judgement

5. `cli/walls.odin` and the command `walls` were added to count how many words become other proper words, and explain prediction 3. So `cli/main.odin` differs from
   `receipts/before-the-meeting.sha256` by that command. Nothing in `src/` changed, and nothing was tuned.

## Tried against the result

- Worlds in which inventing is a mistake (11 of them), a talked-into cure, guesses worn without the check and without the verdict.
- Two identical runs, 5 unit tests, planted faults (`receipts/faults.json`).
- Not done: a second implementation of the rules in another language.

## Open

- Gusts give 34 % false alarms.
- 31 of 352 inventions at tiles other than the lane tiles made things worse although fresh ticks agreed.
- Growing two organs at once does harm in swapped and reversed worlds.
- Every third tick turned over: inventions help trackers and hurt the lane tiles; on average they cost 3 points.
- The verdict costs more than it protects. Whether it saves enough searching to be worth it was not measured.
