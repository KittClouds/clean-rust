# Architecture

What the engine is, and why. What operations mean is in `fixtures/SEMANTICS.md`; nothing here changes that.

## Packages

```text
src/crystal     records, triples, indexes, transactions in memory, canonical state     imports nothing of ours
src/witness     exact verification of one pinned revision, full audit                  imports crystal
src/chronicle   journal, snapshot, recovery, file handling                             imports crystal
cli             trace runner, damage sweep
benchmarks      timings, and the two baselines
oracles         reference.py (the second engine), disk.py (reads our files), verify_l00.py, mutants.py, hygiene.py
```

## CRYSTAL

**Copy-on-write pages.** All state lives in 4 KiB pages. A transaction never writes a page that a committed revision can reach:
it writes a copy. A revision is then a small struct (`State`) with the page numbers of its roots, so

- commit is copying that struct, and rollback is forgetting it;
- a snapshot is a copy of it, and stays readable while later transactions run;
- a page that a commit replaced is reused once no snapshot is older than that commit.

**The graph is two sorted sets.** `forward` holds (s, r, o) with the revision each triple was born in; `reverse` holds (o, r, s).
Each is a tree of pages with 96-bit keys. A neighbour list is a run of consecutive keys, so it comes out sorted, and one
layout serves a subject with one edge and a subject with 30,000. `forward` is authoritative. `reverse` can be rebuilt from it.

**Records are rows found by position.** IDs are issued in order and never reused, so an ID is an address: 32 roots, two
tables, then a page of 128 rows of 32 bytes. No hash and no tombstones: an ID that was issued and has no row is retired.
Keys and payloads sit in one append-only heap; `compact` rewrites it, and a checkpoint calls `compact`.

**Keys** are found through a third sorted set of (64-bit hash, ID). Every record with the same hash is compared byte for byte.

**An operation cannot stop half way.** It checks everything, then asks for the most pages, heap and log it could need, and only
then changes anything. Running out is a status (`CAPACITY`), and the transaction carries on.

**Memory** is reserved as address ranges and backed step by step. Nothing moves when it grows. The engine calls no allocator
except while loading, rebuilding indexes, auditing, and writing or reading files.

## WITNESS

Works on a pinned revision and says `Unresolved` if the pin is gone. Point checks look in both directions and never see
a score. `verify_answer` gives two separate results: which candidates are right, and whether the list is whole.

`audit` checks the shape of every page, recomputes order-free sums over all rows and triples, rebuilds the reverse and key
sets by sorting, compares them entry by entry, and accounts for every page. It names 14 different faults.
`chronicle.verify_disk` adds a second root of trust: it rebuilds the state from the files and compares digests.

## CHRONICLE

A folder holds `snapshot.holo`, `journal.holo` and `lock.holo`.

**Commit:** one frame with all operations of the transaction is written and flushed, and only then does the new revision
become visible. Each frame's SHA-256 covers the frame before it, so frames cannot be dropped, repeated, reordered or
brought in from another database.

**Checkpoint:** write `snapshot.new`, flush, read back and check, rename over `snapshot.holo`; then write `journal.new`,
flush, rename over `journal.holo`. The snapshot records the digest of the last frame it covers. If the program stops
between the two renames, the old journal still leads to that digest, and opening finishes the job.

**Recovery** has two endings: a state that was committed, or a named refusal. A file that ends inside a frame is an append
that never finished; those bytes are dropped and counted. Bytes that are present and wrong are damage, and opening
refuses. `salvage` is the explicit way to go on from the last good frame.

**Durability.** With `Flush` (the default) a commit returns after `FlushFileBuffers`. With `Write` it returns after
`WriteFile`: that survives the program ending, not the machine stopping. See `LIMITS.json` for what was not tested.

## What was taken from other packages

| From | Taken | Not taken, and why |
| --- | --- | --- |
| MNEMOSYNE BC-01 | The Cold-H byte layout: file header, 64-byte chunk headers, digest table at the end; torn tail versus damage | Its code: a generation holds at most 256 records of 24 bytes, and the envelope belongs to cbwa-v2 |
| Looking Glass LGWL01 / LGDB01 | Write, flush, rename with write-through; a snapshot that carries a replay position | Its code: one operation per frame, so no transactions; the digest leaves out the operation number; a torn tail makes opening fail |
| HOLO | The requirement that identity is exact and that a contribution can be named: (triple, born) | Nothing of its algebra; that is L01 |
| CHIASMA, OCELLUS | Separate named outcomes instead of one yes or no | Their 64-byte receipts: L00 has no scores to report |
| Odin core | SHA-256 with hardware support | |
