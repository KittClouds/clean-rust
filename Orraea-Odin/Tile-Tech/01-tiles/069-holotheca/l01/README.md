# HOLOTHECA L01: the life cycle of a bank

Proposed evidence, HOLD. Reviewed by the AI that wrote it and by nobody else.

A bank is built from one pinned revision, the pin is let go, the commits made meanwhile are applied, and the bank is compared
byte for byte with one built fresh before anybody may read it. After that it follows every commit.

**There is no HOLO in here.** The cycle has a slot (`tidemark.Maker`) for one. The tests use `standin`, a plain table of counters.
L00 is unchanged: the build script compares every L00 source file and the sealed checkpoint with their manifests first.

```text
SEMANTICS.md   what a bank, a mark and each phase mean; this page decides
tidemark       the cycle, the feed of collected commits, and the audition for makers
standin        the test bank
tests, cli     native tests; the script runner that the Python check drives
oracles        check_tidemark.py (second account of the same work), mutants.py (planted bugs), hygiene.py, repeat.py (timings)
```

`.\build-l01.ps1` runs everything and writes `GATE-RECEIPT.json` and `SOURCE-MANIFEST.json`.

## Plugging in a bank

```odin
maker := tidemark.Maker{
	bytes = SIZE,          // starts as zeros, on a 64-byte boundary
	most  = LIMIT,         // links it can hold and still answer; 0 for no limit
	user  = &my_settings,  // seeds, tables
	takes = my_filter,     // nil for every link
	write = my_write,      // (user, bank, link, +1 or -1)
}
assert(tidemark.audition(maker) == .None)

tidemark.open(&layer, &db)
handle, _ := tidemark.add(&layer, maker)
for tidemark.pump(&layer, 4096) == .Working { }   // or one call whenever there is time

chronicle.begin(&db)
crystal.insert_triple(&db.store, link)
tidemark.commit(&layer)                            // in place of chronicle.commit

view, status := tidemark.read_current(&layer, handle)
```

A maker has to do three things: take a link out exactly, not care about order, and work from the three IDs alone. A bank that
stops at a largest value or fades cannot use this cycle as it is. It would need to be rebuilt instead of corrected.

## Decisions

- **Commits are collected in memory, not read back from the journal.** A checkpoint replaces the journal, whoever is reading it.
- **The mark holds the journal digest as well as the revision.** Revision numbers come back after a damaged end is dropped.
- **The first check comes before publishing.** A difference is final and is never retried away.
- **The check works on a copy**, so a live bank goes on answering and following commits while it is checked again. The price is two
  extra buffers, each as large as the largest bank.
- **Only links are collected.** A record's content is in no bank.
- **All banks share one turn,** so they hold at most one of the 64 pins.

## Results

| Check | Result |
| --- | --- |
| Native tests | 23 of 23 |
| Python check | 1,044,700 script lines in 400 scripts, 1,439,479 bank comparisons, 0 differences |
| Planted bugs | 50 of 50 caught; the unchanged copy passes |
| L00 | 35 source files and the seal match; its 15 tests pass |

Medians of three runs, one thread, Ryzen 7 5800X3D, a desktop in use (9 to 18% busy). Commits have ten changes and are written, not
flushed. "Layer" uses a bank with a single counter, so it shows what the cycle itself costs.

| | 100,000 links | 1,000,000 links |
| --- | ---: | ---: |
| Build, per link: layer / stand-in | 6.0 / 32 ns | 7.2 / 30 ns |
| Check, per link: layer / stand-in | 6.2 / 31 ns | 6.8 / 29 ns |
| Catch up, per change: layer / stand-in | 5.2 / 30 ns | 5.1 / 30 ns |
| Longest `pump(4096)`, stand-in | 0.18 ms | 0.20 ms |
| Commit without the layer | 6.3 µs | 6.3 µs |
| Commit with one stand-in live | 6.7 µs | 6.6 µs |
| Commit with eight stand-ins live | 9.4 µs | 9.6 µs |
| Memory for 2,000 collected commits | 0.4 MB | 0.4 MB |
| Old pages held by a pin over 2,000 commits | 169 MB | 203 MB |
| Of those, still held after the release | 0 | 0 |

Differences of one or two microseconds between commit rows are noise: the same case moved that much between runs.

## Limits

- Banks live in memory only and are built again when the database is opened.
- Whoever commits with `chronicle.commit` directly costs every bank a rebuild. It is noticed, never papered over.
- A collected commit is applied whole, so a commit with a million links makes one long `pump`.
- A pin keeps the pages that later commits replace: about 100 KB for a commit of ten scattered links. `max_held` bounds this.
- The check finds a bank that went wrong. It cannot find a maker that is wrong in the same way every time.
- `audition` cannot find a counter that only fills up above its test load (131,072 copies of one link), and does not try `takes`.
- Close the layer before the database. If the database is reopened first, the layer notices unless another user of the
  new handle holds the same pin slot at the same revision.
- One thread, Windows only, like L00.

## Open questions

1. Whether a HOLO bank earns its place. A list lookup in L00 takes about half a microsecond, so a bank has to answer what the lists cannot:
   partial or noisy keys, several conditions at once, likeness. Nothing here measures that.
2. Saving banks on disk with their mark, to skip the build at opening. With the stand-in, a build takes about 0.03 s for a million links, so
   it only pays for makers that are much slower.
3. Makers that cannot take links out: rebuilding beside the old bank instead.
