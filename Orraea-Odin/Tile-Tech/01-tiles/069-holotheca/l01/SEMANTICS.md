# What a bank means

This page decides. The Odin engine (`l01/tidemark`) and the Python check (`l01/oracles/check_tidemark.py`) both follow it.

## A bank

A bank is a fixed number of bytes that stands for a set of links. It is made by a **maker**, which says

- `bytes`: how large a bank is. An empty bank is all zeros.
- `takes(link)`: whether this bank holds that link. Decided from the three IDs only. Without it, every link is taken.
- `write(bank, link, by)`: puts a link in (`by = +1`) or takes it out (`by = -1`). Uses the three IDs only.
- `most`: how many links a bank may hold and still answer.

A maker must be **exact**: the bytes depend only on which links are in the bank. Not on their order, not on links that
came and went, not on a clock. `audition` tries a maker for this. Whole-number adding and subtracting that may wrap around is
exact. Counters that stop at a largest value, and banks that fade, are not.

No maker for HOLO is in this folder. `l01/standin` is a plain table of counters for tests; it takes nothing from HOLO.

## A mark

A mark is a revision and the journal digest of that revision. Two marks are the same state only if both are equal.
Revision numbers alone are not enough: after damage at the end of a journal is dropped, the same number is given out again.

Every bank carries two marks:

- `at`: the state its bytes stand for.
- `checked`: the last state at which a second bank, built from nothing, had exactly the same bytes and count.

## The cycle

| Phase | What happens | Pin held | Commits made meanwhile |
| --- | --- | --- | --- |
| Waiting | nothing; its turn has not come | no | ignored |
| Building | the links of a pinned revision R are written into an empty bank | yes | collected |
| Catching_Up | collected commits are applied, whole commits only | no | collected |
| Checking | a copy of the bank as it was at V is kept; a second bank is built from V and compared with the copy | yes | applied at once |
| Live | published | no | applied at once |
| Given_Up | it failed too often, or the check found a difference | no | ignored |

Collecting starts in the same call that takes the pin. The first check comes before the bank is published. `recheck` runs
another one later, and the bank goes on answering during it.

- **One at a time.** One bank is built or checked at a time, so all banks together never hold more than one pin. The others
  take turns.
- **What ends an attempt.** The collected commits pass `feed_bytes`; the pin is more than `max_held` commits old; the pin is
  gone; a commit was made that this layer did not see. The bank is emptied, the pin is released, and the bank waits for
  another turn. After `max_tries` failed attempts in a row it is Given_Up, and says why. `retry` forgets the count
  and starts it again.
- **A later check that cannot finish** leaves the published bank as it was. `checked` does not move.
- **A difference is final.** It means the maker or this layer is wrong, so trying again would prove nothing.
- **A missed commit** empties every bank. For a published bank that is not a failed attempt. The next `commit` or `pump` notices it by the mark.
- **No free pin** is not a failed attempt. `pump` says Blocked, and nothing changes.
- **A bank never makes a commit fail.** The commit is already on disk when banks hear of it.

## Reading

Both forms hand out the bytes, the link count and both marks.

- **read_current**: only if the bank stands for the committed state at this moment. Otherwise `Behind`. While a transaction is
  open the answer is `Transaction_Open`, because its changes are in no bank.
- **read_stated**: any published bank. The answer is about `at`, and the caller has to say so.

Before a bank is published, and after it was emptied, both say `Not_Ready`. A bank with more than `most` links says
`Overfull` until it holds fewer again.

A bank proposes; WITNESS decides. WITNESS can remove a wrong answer. It cannot know that a bank is missing a link, unless it
walks the exact list. That is why `read_current` refuses a bank that is one commit behind.
