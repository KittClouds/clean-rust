# Results

Proposed evidence, HOLD. Reviewed by the AI that wrote it and by nobody else.

## Checks

| Check | Result |
| --- | --- |
| Native tests | 15 of 15 |
| Python verifier | 156,070 operations in 39 random traces, 5,005 state digests, 84 kinds of result, 0 differences |
| Recovery checks | 211, of which 12 killed the program in the middle of a run |
| Damage sweep | 36,556 cut or flipped files; 2,106 opened at a committed state, 34,450 were refused, 0 wrong |
| Planted bugs | 43 of 43 caught; the unchanged copy passes |
| Source and machine code | 17 files and 79 compiled procedures: no floats, no divides, no `do` |
| Warmed lookups | no allocations |

Failed traces left: none. One real engine bug was found on the way; `fixtures/falling-keys.trace` keeps it (DISCOVERIES 1).

## Speed

Ryzen 7 5800X3D, Windows 11, one thread. Medians of three runs on a desktop in use; the machine was 8, 18, 28% busy
when each run began and 18, 16, 21% when it ended. All raw runs are in the checkpoint.
The baselines are bare structures: no transactions, revisions, checks or files.

| At 1,000,000 associations | Uniform | Clustered | High degree | Mutation heavy |
| --- | ---: | ---: | ---: | ---: |
| Insert a triple, commit included | 1,319 ns | 579 ns | 1,159 ns | 1,186 ns |
| — three hash maps, no checks or commit | 1,168 ns | 1,078 ns | 923 ns | 1,046 ns |
| Membership, present | 426 ns | 509 ns | 398 ns | 340 ns |
| — hash map | 116 ns | 130 ns | 120 ns | 133 ns |
| — packed sorted arrays (read-only) | 238 ns | 194 ns | 162 ns | 225 ns |
| Membership, absent | 396 ns | 310 ns | 277 ns | 253 ns |
| Forward list | 534 ns | 489 ns | 3,935 ns | 504 ns |
| — hash map of lists | 203 ns | 185 ns | 2,419 ns | 195 ns |
| — packed sorted arrays | 354 ns | 280 ns | 940 ns | 319 ns |
| — mean length of that list | 1 | 1 | 7,271 | 1 |
| Reverse list | 549 ns | 514 ns | 1,362 ns | 415 ns |
| Delete a triple | 1,965 ns | 591 ns | 1,516 ns | 1,882 ns |
| — three hash maps | 576 ns | 390 ns | 510 ns | 443 ns |
| Record by ID | 28 ns | 30 ns | 24 ns | 29 ns |
| Record by key | 330 ns | 331 ns | 242 ns | 314 ns |
| Update a record | 128 ns | 187 ns | 119 ns | 190 ns |
| Insert a record | 582 ns | 608 ns | 530 ns | 537 ns |
| Verify a triple in both directions | 1,226 ns | 977 ns | 745 ns | 642 ns |

| Uniform | 10,000 | 100,000 | 1,000,000 |
| --- | ---: | ---: | ---: |
| Insert a triple | 443 ns | 761 ns | 1,319 ns |
| Membership, present | 86 ns | 200 ns | 426 ns |
| Forward list | 145 ns | 272 ns | 534 ns |
| Reopen from the snapshot | 3.6 ms | 16.5 ms | 136.1 ms |

**Lookups are the weak spot.** Membership takes 2.1 to 5.0 times as long as in a hash map over all sizes and shapes. Lists take 1.6 to 4.4 times
as long as in a hash map of lists; the gap is smallest for long ones, and only this engine returns them sorted. That is the price of one ordered,
versioned structure that answers every question. Inserts are level, in a fifth of the memory.

**How far to trust the timings.** The goal was a machine at most 10% busy; only 1 of the 3 runs started that way, so single figures move by up to about 2x between
runs. Differences below that mean nothing here. Counts and bytes are exact.

| At 1,000,000 associations | Uniform | Clustered | High degree | Mutation heavy |
| --- | ---: | ---: | ---: | ---: |
| Commit of 1 change, flushed, median | 867.6 µs | 849.9 µs | 824.7 µs | 821.3 µs |
| Commit of 1 change, flushed, slowest | 1,200.2 µs | 9,309.7 µs | 16,337.0 µs | 25,826.0 µs |
| Commit of 1 change, written only, median | 6.5 µs | 6.7 µs | 8.9 µs | 9.6 µs |
| Commit of 10,000 changes, flushed, median | 1,236.2 µs | 1,281.0 µs | 1,313.6 µs | 1,292.3 µs |
| Checkpoint | 148.2 ms | 139.7 ms | 132.7 ms | 144.8 ms |
| Reopen from the snapshot | 136.1 ms | 136.0 ms | 132.1 ms | 140.7 ms |
| Reopen from the journal alone | 1,286.1 ms | 690.4 ms | 1,312.8 ms | 1,527.4 ms |
| Rebuild both derived indexes | 48.3 ms | 49.7 ms | 38.5 ms | 45.0 ms |
| Full audit | 103.7 ms | 90.5 ms | 88.5 ms | 94.6 ms |
| State digest | 33.7 ms | 35.9 ms | 32.8 ms | 35.8 ms |

## Memory

| At 1,000,000 associations | Uniform | Clustered | High degree | Mutation heavy |
| --- | ---: | ---: | ---: | ---: |
| Memory per association, both directions | 47 B | 49 B | 46 B | 47 B |
| — after reopening (pages packed full) | 36 B | 36 B | 36 B | 36 B |
| — three hash maps | 242 B | 242 B | 240 B | 242 B |
| — packed sorted arrays | 32 B | 32 B | 32 B | 32 B |
| Memory per record, with 22 bytes of content | 74 B | 74 B | 74 B | 74 B |
| Pages in use | 52.2 MB | 54.6 MB | 51.9 MB | 52.3 MB |
| Memory committed for pages | 66.8 MB | 59.5 MB | 66.8 MB | 66.8 MB |
| Memory committed for keys and payloads | 2.4 MB | 2.4 MB | 2.4 MB | 2.4 MB |
| Resident memory added | 62.5 MB | 57.9 MB | 62.1 MB | 62.5 MB |
| Journal per triple | 16 B | 16 B | 16 B | 16 B |
| Journal file | 22.1 MB | 22.1 MB | 22.1 MB | 27.7 MB |
| Snapshot file | 24.3 MB | 24.3 MB | 24.3 MB | 24.3 MB |

Of the memory per association, the reverse index takes about 3/8: its entries are 12 bytes and the forward ones 20.

## Limits

`LIMITS.json` has all of them. The main ones: no power-loss test; one writer; opening reads the whole database into memory; and
without checkpoints the journal, and old payloads in memory, keep growing.

## Public interface

```text
crystal    store_open store_close  begin commit rollback  pin unpin pinned  compact memory
           insert_record update_record upsert_record delete_record  insert_triple delete_triple
           get_record find_record has_triple forward reverse  triples_begin triples_next
           state_digest canonical_write canonical_load rebuild_indexes
witness    verify_record verify_triple verify_answer  audit audit_committed
chronicle  open close  begin commit rollback  checkpoint verify_disk  recover
```

`crystal` also exposes a few procedures that only `witness` and `chronicle` need, such as `publish`, `replay`, `issued_restore`, `derive_reverse` and `derive_keys`.
A program with a database on disk changes records through `crystal` and commits through `chronicle`.
