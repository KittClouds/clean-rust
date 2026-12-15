# DL-00 · Clarification record V01, Dragonfly III

**Directive:** DRAGONFLY-III-DL-01-V01 · **Date:** 2026-12-06
**Amends:** nothing. The frozen contract (`DL-00-FROZEN-CONTRACT-V01.md`) is unchanged. These
clarifications record how the frozen text is implemented and tested. Section 13 thresholds are set by
amendment A1 and are not restated here.

## 1. Zero-based query indexing (DL-00 §4)

The recurrence in §4 writes `q[j - 1]` for column `j`, where `j` runs from 1 to `n`. The
implementation and the oracle use zero-based slices. The first scalar of the query is `q[0]`, and
column `j` compares the text scalar with `q[j - 1]`. The two readings are the same recurrence.

## 2. Accept index (DL-00 §4)

The accepting cell is `V_i[t]` with `t = n - i + k`, the cell for column `j = n`. The implementation
checks `0 <= t < 2k + 1` before reading, so an out-of-band index never reads a neighbour. A state
whose index falls outside the band has no accept verdict.

## 3. Legacy silent refusal replaced by explicit refusal (DL-00 §8.4)

The legacy `dl_within` returned `false` silently when either input exceeded 32 scalars. DL-00 §8.4
requires an explicit `Unsupported` verdict. The profile implements §8.4. The legacy silent refusal is
not reproduced, and this difference is disclosed in the production guide.

## 4. Work budget unit (DL-00 §10)

The work budget is counted in automaton `accept` calls. It is shared between clones of the automaton.
When it is exhausted, the automaton becomes nonviable, the traversal stops, and the answer is marked
`Incomplete(Work)`. Matches returned before exhaustion are genuine. The always-complete buffer scan
is not bounded by the budget in time (DL-00 §10, limitation 1).

## 5. Interpretation of "older readers" (DL-00 §14)

§14 names "older readers" in the logical dictionary model. The implementation covers this through
snapshot immutability: a snapshot taken at revision `r` keeps answering from revision `r` after later
inserts, removals and rebuilds, and its answers are compared with the logical model at `r`. No
separate on-disk format is involved, so no further reader version exists to test.

## 6. Verification extended after the screen

The verification batteries were extended after the authoritative screen ran. The extensions add
exhaustive domains (`{a,b}` to length 5, the composed and decomposed forms, exhaustive byte probes to
length 4), seeded long cases up to 32 scalars, the §2 discriminating fixtures, and bulk loads in the
logical model. The extensions change tests only. No file under `src/` changed after the screen
receipt was written, which was checked by modification time. The screen measured the same library
source.
