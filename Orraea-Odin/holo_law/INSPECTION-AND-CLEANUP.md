# holo-law-a001: inspection and cleanup

Review: the author's own (AI). No human and no second agent has looked. The checker has the same author as the library.

## Inspected before building

- The specification and the Pass III script, line by line. The script was run, except its first part: that needs the Pass II
  script, which is not on this machine. The first part only checks the relations, and gates G0 and the checker cover them.
- The seven places in `README.md` where the script lets something through. `trials/versus_crucible.py` shows six; the seventh
  (rebuilt laws are never judged again) shows in the nets it compares and in the test `an_honest_node_is_acquitted`.

## Rebuilt from the description, because the script does not contain it

The triple catastrophe (18 relations; 0, 1, 2 to 3..7 and 0, 2, 3 to 1; 717 flips), the two kinds of two-of-three lie, the hundred
analogies on worthless probes, the axiom masks, and the 200 other sets of flips. The owner's versions may have differed.

## Found and repaired while building

- Ranking accusers by the size of their lead let two unopposed liars beat three honest witnesses. Now the number of separate
  supporters counts, and equal strength voids both.
- Rebuilt laws were never judged again. Late honest evidence changed nothing, and an honest node stayed accused. Now they are judged
  in every wave, without witnesses that rest on them.
- Taking back an accusation was written in two places, and blaming a relation did not do it. Both now use `drop_accusation`.
- A cascade that ran out of waves did not say so in its receipt. It does now (`FLAG_UNSETTLED`).
- The reference adds 1 to a reflection's size to break ties. The two sizes always differ by an even number, so it never decided
  anything. A planted fault showed this; the term is gone.
- The first rival for the memory was only plain copies, which lose. The fairer rival, one unmixed vector per relation, wins at 45 %.

## Attempts to break it

- 1,200 fresh nets with five kinds of fault, under both sets of rules. Results in `README.md` and `NEGATIVE-RESULTS.md`.
  The rule changes were made while looking at the small nets. The deep nets were first run
  with the final voting rules, and no rule was changed after seeing their results.
- Planted faults, in `trials/mutants.py`. In the first full run four of 73 were missed and six did not build. One missed fault was
  the useless term above. The others led to two new tests and one longer one, and the six were rewritten. The sealed
  count is in the receipt.
- Every byte of the sealed file changed in turn, and every shorter length: none missed.

## Unresolved

- Everything in `NEGATIVE-RESULTS.md`, above all liars in concert.
- Five deep runs never settle. The cause was not looked into.
- With one bad relation this version answers slightly less often than the reference (8,197 against 8,249 laws).
- Budget: what the specification asks for took 58.1 CPU seconds and 152 s of wall time. With the comparison and the
  planted faults the whole script took 732.4 CPU seconds, over the 300 allowed, and 429 s of wall time, under 600.
- Timing: other work kept the machine full in all three tries, so the figures are marked `QUIET_HOST_BLOCKED` and prove nothing.
- After the sealing run only these two points were written, and the manifest was made again.

Removed: trial copies, the output of exploration, and the helper that only encoded nets with a bad relation.
