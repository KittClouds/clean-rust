# MNEMOSYNE BC-01 a003 revision 02

**Disposition:** completed addendum to the sealed a003 gate; proposed / `HOLD`.

This append-only revision makes the Rat128 retraction operation literal: it retains the prefix before the retracted event, replays from that suffix boundary with the target observation omitted, and compares the result against a cold full-history replay.

- History: `[0, 1]`; retract index `1`.
- Selective suffix forecast: `15/32`; cold replay parity: `true`.
- Viability crosses `1/2` from `15/28` before retraction to `15/32` after it.
- Pinned a002 executable: 13/13 tests. Current source suite: 18/18 tests. The revision-02 functional output matched byte-for-byte across two runs.
- Frozen a001/a002/a007/a009 custody was verified before and after.

Revision-01 receipt SHA-256: 2ded0777b620211f2741865600987f0ecdfcdffa4d1627d95d3528e01fc4ad90
Revision-02 receipt SHA-256: b3f3ede857bbb0d842d2ce37a202e50576d6c2d013cc8419e4617cc745f1acf5
Revision-02 source manifest SHA-256: cc7ab79250c1b5fabe0ec9911e5a73e90eceb2158f608d1c783d8557d4c99b2e

This only closes the finite two-event control and does not establish general selective retraction complexity or a general continuation-space safety claim.
