# holo-law-a001: what it does not do

## It saves no space

| Laws | This memory | Laws written down | Exact graph |
| --- | --- | --- | --- |
| 8 | 4,408 B | 64 B | 336 B |
| 64 | 5,552 B | 512 B | 2,112 B |
| 512 | 17,744 B | 4,096 B | 15,104 B |

The first column follows the specification's formula. It leaves out the table of relation numbers (32, 384 and 6,144 B), without
which a relation cannot be named as an origin, and at 64 and 512 laws it counts narrower masks than full ones would be (2,048 B
instead of 1,024, and 131,072 instead of 8,192). The table also shows which laws are related, without asking the memory.
The library itself stops at 64 laws; the row for 512 is arithmetic only.

## Mixing the relations buys no strength

Same 4,096 bytes, same flips, same sixteen relations; right answers of 16, none wrong anywhere:

| Flipped bits | 0 | 15 % | 25 % | 35 % | 45 % | 50 % |
| --- | --- | --- | --- | --- | --- | --- |
| this memory | 16 | 16 | 16 | 16 | 5 | 0 |
| one unmixed vector per relation | 16 | 16 | 16 | 16 | 15 | 0 |
| plain copies, majority | 16 | 16 | 16 | 11 | 0 | 0 |

The strength comes from the long random names, not from binding and mixing. Mixing pays only when there are more relations than
room for separate vectors, and then each one is weaker.

At 50 % the memory says nothing (`BELNAP_UNKNOWN`), which is right: nothing is left in it.

## Who can still fool it

- **Two liars in concert.** Both carry the same lie through true relations. Of 2,400 erased laws in small nets none came back right,
  218 wrong ones were believed, and 115 innocents were accused. No liar was caught. In deep nets: 1,087 of 6,000 right, 266 wrong,
  67 innocents, and 274 sound relations blamed (`blamed_edges` is a suspicion: nothing ever clears it).
  No vote inside the net can see this; an outside observation can, and gate G3 shows it.
- **One bad relation** gets an innocent accused in 16 of 1,200 nets, where nobody confirms that witness elsewhere. A single call of
  `resurrect_one_node_firewall` has no elsewhere to look: it accuses the witness and sets `FLAG_LAW_OR_EDGE`.
- **Two separate liars** fool nobody, but only 6,052 of 8,400 laws come back.
- **`DERIVED`** laws share origins. They never accuse the original witnesses, however many agree.
- **Relations that were never stored** were "found" 20 times in 145,200 asked. The firewall ignores them because of the relation
  table; without the table they would vote. The specified sweep shows 0 of 5,400, too few to see it.

## Laws nobody can tell apart

Laws that agree on every declared point get `ST_OBS_EQUIVALENT`, and stay contested. That depends on the points declared.

## It does not always settle

Of 3,000 runs on deep nets, 49 were still changing after the six waves. With 40 waves 44 of them settle; the other 5 do not.
`FLAG_UNSETTLED` says so.
