# Discoveries

What building L00 taught, in the order it came up. Failures are kept.

## 1. A stale lower bound broke the index, and only the audit saw it

Each inner page keeps a lower bound for every child. The first build never updated the first one ("it is never compared").
Keys smaller than that bound still went to the first child. When that child split, the new second bound could be smaller
than the stale first one, the page was no longer sorted, and binary search went wrong.

It had already passed 13 native tests, 156,070 random operations against Python and 36,556 damage cases. Those either had small trees or
inserted a low key early, which hides it. `witness.audit` reported `Tree_Order` in the first benchmark at 100,000 associations.

Fixed by lowering the bound on the way down. The audit now treats every bound as a real one, `falling_keys` tests it at three levels,
and `fixtures/falling-keys.trace` (582 operations) shows it: the first build answers one FORWARD with 0 objects instead of 14.

**Lesson:** random keys are a weak test of an ordered index. Keys in falling order belong in every such test.

## 2. Rollback must not give IDs back

Restoring the ID counter on rollback looks clean, but a program that kept an ID from the abandoned transaction could then reach
somebody else's record through it, with a matching revision number. So the counter only goes up while the database is
open, and the next commit saves it.

## 3. Torn and damaged are different answers

An append that was cut short leaves the beginning of a good frame. Everything else is damage. Looking Glass refuses both; many
engines drop both. Dropping damage silently can lose a commit that was reported as finished, so L00 drops only the first
kind and refuses the second. What cannot be told apart: a file that somebody shortened inside its last frame looks torn.

## 4. Copy-on-write pages keep up with hash maps on inserts

The expected price of ordered, copied pages was slow inserts. At 1,000,000 associations an insert with ID checks, journal
and commit takes about as long as filling three plain hash maps, in about a fifth of the memory. Lookups are where it
pays: two to five times as long as a hash map for membership, and long neighbour lists are slower as well (RESULTS.md).

## 5. Negative: reading fewer cache lines did not help

Each search step reads the high and low part of a key from two places. Reading the low part only when the high parts are equal looked
like a 2x gain at 1,000,000 in one run. Five alternating runs at 100,000 showed it 10% slower, and two at 1,000,000 showed no
clear difference. Reverted. The first result was noise.

## 6. The harness was wrong once, too

The kill test reused a file name and quietly ran 11 of its 12 rounds on a two-line trace. It showed because an unrelated check
(a second program must be refused) failed. A round now counts only if the kill lands between the first and the last commit.

## 7. Planted bugs found one missing check

The first round caught 41 of 43. One miss was real: nothing noticed when replay forgot IDs burned after the last insert of a
journal frame. `rolled-back-ids.trace` covers it now. The other planted bug had no effect, because Windows refuses to rename an open file;
it was replaced by one that does.
