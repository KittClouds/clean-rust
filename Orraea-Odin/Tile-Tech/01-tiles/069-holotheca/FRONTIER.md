# Frontier

Open questions and what the next layers can rely on. Nothing here is approved work.

## What L01 can rely on

- (triple, born) names one association for all time, so a contribution to a bank can be named and taken out exactly.
- A pinned revision can be read while a transaction runs, so a bank can be built from one consistent state.
- The journal is an ordered list of every change by revision. A bank that knows its revision can catch up from it.
- `verify_answer` says how many answers a proposal missed, at the cost of one lookup per candidate plus one list walk.

## Questions for L01

1. **What does a bank have to beat?** A short exact forward list costs about half a microsecond at 1,000,000 associations (RESULTS.md). A holographic
   proposal that is then verified costs more than the list itself. The case for HOLO has to come from questions the
   indexes cannot answer: noisy or partial keys, several constraints at once, similarity.
2. **Changes carry new values only.** An update frame has the new payload, not the old one. A bank that has to subtract the old
   contribution needs the old value from a pinned revision, or a wider frame.

## Open in L00

- No index by relation alone. "All triples with relation r" is a full walk.
- High-degree lists repeat the same 64-bit prefix in every entry. Storing it once per page would save up to 8 bytes per
  entry in each direction. Not built: it adds a second page form, and memory is not the limit now.
- Membership takes two to five times as long as in a hash map. An extra hash set for membership would close
  that and cost memory; it only pays if L01 verifies candidates in bulk.
- An unused revision's pages are found only at commit or when a pin is released. One very old pin holds everything after it.
