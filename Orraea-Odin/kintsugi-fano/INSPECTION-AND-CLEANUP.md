# Inspection and cleanup, kintsugi-fano-a001

One AI (Claude Opus 5.6) wrote and reviewed this. No human and no second reviewer.

## Inspected first

- `kintsugi-a001` (source, gates, faults, page): left untouched. Its rule needs a table made for one picture and could not be
  used; build script, timing and fault runner were taken over and shortened.
- `napkin-a001`: the law of one family and its figures. The vote is the same; the seats, the doubt and the sheet are new.

## Tried and dropped

- Mending without doubt: no drawn patch of 12 x 12 or more healed.
- Giving up by the number of broken against holding *lines*: 14 x 14, or 17 x 17 with some failures.
- One fixed bar (1, 3, 5 or 7): 14 x 14 to 17 x 17. With a last bar below 1, drawn patches of 21 x 21 stayed.
- Seats without the ten-cell distance: same hole, but no size at which any contents heal.
- The seats and bars were chosen by such trials on other random numbers than the gates use. The limits asked for in KF-G4 were set
  after those trials.

## Found and repaired

1. Two of 40 planted faults went unnoticed: a scribble that spares one number, and a file that is too long being refused only by
   its digest. Two tests were added.
2. Five of the 140 sheets for the checker were not damaged at all (a patch moved within one plain colour). They now lose a cell.

## Tried against the result

- The checker follows the rule from the README cell by cell, in Python, on 140 damaged sheets, and works out holes and lost
  families by linear algebra. The script of the page is run on the same sheets.
- `trials/attack.odin` looked for the smallest damage that stays: two numbers. It is in the README and has a test.
- Two drawn patches at once: 10 x 10 each healed in 300 of 300 cases, 12 x 12 in 136.
- The page was tried with real strokes: paint stays, scribbles go, a picture of one's own loads, a wrong file is refused.

## Not settled

- The patch figures beyond 10 x 10 are counts of drawn cases, not proofs.
- Better seats, or a bar that also works for patches moved within a plain picture, may exist. The search was short.
- The claim about the vote was tried in full with two bits per number, not proved for eight.
- Plain copies and the limit of 24 are arguments; no rival scheme was built. A Reed-Solomon code with the same storage would
  stand any four lost members of a family, where this law stands 28 of 35 fours.
- The beats need a common clock; healing in any order was not tried.
