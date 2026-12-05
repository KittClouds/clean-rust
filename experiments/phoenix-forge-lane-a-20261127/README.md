# Phoenix Forge Lane A benchmark

This isolated runner executes the first bounded B00/B01 loop over the user's
selected H notes folder. It does not edit Phoenix workspaces, libraries, indexes,
or source documents.

## Scope

- **B00:** fixed-corpus read plus BLAKE3 content hashing using owned
  `read_to_end` buffers versus read-only memory maps.
- **B01:** compare Phoenix's existing `plan_plain_chapter` against an isolated
  variant that reserves upper-bound mapping/segment capacity from the same
  newline census. Both variants use the same owned read path, hashes, UTF-8
  checks, validated `NarrationPlan`, and exact output-digest verification.
- **B01-MEMCHR:** compare the existing planner against a second isolated
  implementation that fuses newline discovery with line processing using
  `memchr`; plan IDs, every mapping, every segment, and source accounting must
  match before timing is accepted.
- **B01-SOURCE-VIEW:** compare the existing planner with a source-backed view
  that stores mappings and paragraph ranges but does not copy the spoken text.
  The semantic digest covers source identity, every mapping and segment range,
  and each copied source span; exact parity is checked on every measured pass.
- An unscored repeatability probe runs `phoenix_text_analytics::analyze` twice
  per source and counts any result drift; it is deliberately excluded from
  B01 timing because its phrase ranking may vary across identical calls.
- Both variants use one document at a time. Parsing/analysis results are reduced
  to an in-memory digest and counters, then dropped. No parsed text, plans,
  indexes, or source copies are written to disk.
- Corpus discovery and SHA-256 preflight are outside measured intervals. The
  corpus is warmed by preflight; these results are warm-cache measurements,
  not cold-disk claims.
- The user asked to avoid durable corpus data, so the B00 write calibration is
  intentionally omitted. Receipts contain only corpus-level identity and
  aggregate timing/correctness metadata, never source text or a file-name list.

This does **not** qualify the full Forge ingestion engine. It measures the
available Phoenix plain-text paragraph planner, not a complete structural
parser, lexical index, NER, dynamic chunking, graph build, or atomic publication
pipeline. Text analytics repeatability is reported separately, not scored.

## Reproducible run

Run from this directory (PowerShell):

```powershell
$env:CARGO_TARGET_DIR = 'D:\phoenix-target-overgraph\forge-lane-a-20261127'
cargo test --offline
cargo run --release --offline -- --root 'D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\E notes\H notes' --expected-files 45 --expected-bytes 1949232 --trials 15
```

The runner fingerprints the exact sorted immediate `.txt` file set before the
loop, checks the fingerprint on every timed pass, and revalidates the full set
between paired trials. Any added, removed, changed, invalid UTF-8, or oversized
input fails closed. Source handles deny new write/delete sharing on Windows
while each file is being processed, so a mapped view cannot race a writer.

The variants alternate order by pair. Two unscored warm-up pairs precede 15
paired samples per suite. The reported bootstrap interval is deterministic and
uses 10,000 paired resamples. A winner requires at least a 5% median advantage
and a 95% paired bootstrap interval wholly on the winning side of zero;
otherwise the suite reports `no_supported_winner`.

Benchmark runs write only small JSON metadata receipts under `receipts/`.
Failed attempts also produce failure receipts without document data. After a
candidate won the paired loop in replicated runs, the post-winner persistence
step wrote one compact source-view artifact. It contains filenames, content
hashes, and offset mappings, but no source text and no copied source files.

## Observed results

All seven B00 runs used the same corpus manifest
`4614169f8f5f51a81e0bdc8affa19e73f78f7d7ba984a8ba38f3a5699d49dd5a`.
Owned `read_to_end` was faster than read-only mmap in all seven paired medians;
six runs met the predeclared 5% advantage and confidence-interval rule, while
one was inconclusive. This applies only to warm-cache read-plus-hash on this
small corpus.

The exact-capacity planner did not meet the winner rule in four runs. The
`memchr` planner met it once, then failed to repeat in the next run, so it is
not selected. The source-backed view won four independent 15-pair loops:

| Receipt | Median speedup | Paired 95% interval | Exact output parity |
| --- | ---: | ---: | --- |
| `forge-lane-a-r4.json` | 39.94% | 33.03% to 42.10% | yes |
| `forge-lane-a-r5.json` | 35.28% | 30.25% to 38.01% | yes |
| `forge-lane-a-r6.json` | 35.75% | 25.84% to 43.06% | yes |
| `forge-lane-a-r7.json` | 34.30% | 28.21% to 40.79% | yes |

In the two final runs, estimated derived text/map/segment payload decreased
from `3,766,180` bytes to `2,870,016` bytes (23.8%). This estimate excludes the
shared source buffer, allocator headers, object metadata, and temporary peak
memory. The finalized binary source-view artifact is `1,745,156` bytes and was
read back, checksum-verified, and compared against the Phoenix planner for all
45 source documents. The only retained data is the offset-based representation;
it does not contain the source text.

## Post-winner source-view persistence

The winning artifact is stored at:

`artifacts/phoenix-forge-lane-a-source-views-v01.bin`

Its receipt is `artifacts/phoenix-forge-lane-a-source-views-v01.receipt.json`.
The binary format starts with `PFVIEW01`, version, document count, and the
64-byte corpus-manifest SHA-256. Each record stores one source filename, its
length and BLAKE3 identity, line/spoken lengths, mapping runs, and segments. A
derived BLAKE3 checksum closes the file. It contains no text bytes.

The persistence mode refuses to overwrite an existing artifact and requires an
exact manifest match from a passing benchmark receipt. The run also rechecks
every source hash, parity against Phoenix's current planner, artifact read-back,
and the corpus manifest before reporting success.

```powershell
$env:CARGO_TARGET_DIR = 'D:\phoenix-target-overgraph\forge-lane-a-20261127'
cargo run --release --offline -- --persist-source-views --root 'D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\E notes\H notes' --expected-files 45 --expected-bytes 1949232 --expected-manifest-sha256 '4614169f8f5f51a81e0bdc8affa19e73f78f7d7ba984a8ba38f3a5699d49dd5a'
```

This remains a Lane A paragraph/source-view experiment. It does not qualify the
full Forge pipeline, a production parser, lexical indexing, Dynamic NER,
Dynamic Chunking, concurrency, or publication.

## Corpus B0: Complete Enoch (one document only)

The next corpus step is intentionally limited to the single selected source:

`D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\E notes\F notes\THE COMPLETE Enoch.txt`

No other F-notes file, Bible source, or manuscript/story collection was in the
benchmark corpus. The source was staged as a temporary NTFS hard link, not
copied. The benchmark is complete; the temporary hard-link entry remains at
`D:\phoenix-forge-enoch-bench-20261128\THE COMPLETE Enoch.txt` because the
available file-operation policy rejected its removal. It points to the
original file and stores no duplicate document bytes. Its SHA-256 was
`1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df`; source
size was 329,220 bytes. The one-file manifest SHA-256 was
`87b048b98bae98679bd8c2faa17c5d0c5ed194eb559f41674c66662bbbf3c795`.

Four independent release runs each used 15 alternating paired measurements
per suite, two unscored warm-up pairs, exact output parity, source-hash checks,
and the same 5% + paired 95% bootstrap winner rule. The source-backed view won
all four runs:

| Receipt | Median speedup vs validated plain planner | Paired 95% interval | Exact parity |
| --- | ---: | ---: | --- |
| `forge-enoch-b01-r1.json` | 40.52% | 28.70% to 65.25% | yes |
| `forge-enoch-b01-r2.json` | 44.19% | 38.84% to 49.90% | yes |
| `forge-enoch-b01-r3.json` | 30.60% | 23.93% to 45.34% | yes |
| `forge-enoch-b01-r4.json` | 34.61% | 32.82% to 57.28% | yes |

The derived mapping/segment payload estimate fell from 669,538 to 589,824
bytes (11.9%). This is an estimate of those vectors' capacities only; it does
not include shared input bytes, allocator overhead, other objects, or peak
temporary memory. One preallocated-planner comparison met the winner rule in
one run but did not reproduce and is not selected. The B00 read-vs-mmap result
was inconclusive in three of four runs and favored owned reads in one; this
single-file result does not establish a general intake policy.

After the fourth replicated win, the compact Enoch source-view artifact was
persisted separately from the H-notes artifact. It contains source identity,
offset mappings, and segment ranges; it embeds no Enoch text and is useful only
alongside the unchanged source file. This does not yet constitute the
structural hierarchy, lexical index, NER, chunking, or full Lane A ingestion
described in the Forge plan. Those stages remain to be benchmarked against this
same one-document scope before expanding the corpus.

The retained artifact is `artifacts/phoenix-forge-enoch-source-views-v01.bin`
(321,069 bytes; SHA-256
`02fce97ebc786bedebe09f968f77774eb7e52749229b157eb977a64669dde972`). Its
sidecar is `artifacts/phoenix-forge-enoch-source-views-v01.receipt.json`
(SHA-256
`fe182c82142498d7b073b6c36456eb773d8dd620b558e5ba6fdb1c1fbb66c24a`). The
sidecar records 9,723 mappings, 4,862 segments, 4,862 lines, 589,824 bytes of
estimated mapping/segment capacity, `source_text_embedded: false`, and
`source_files_copied: false`. The artifact payload BLAKE3 is
`4c3895a5b67581969dc5236fadc3edfc829c7837f787a6aa09e1d12aa5fd1b93`.

## Enoch B01: explicit structure plus Phoenix QPS

The file's table of contents is a preamble; exact `Book N: title` and
`Chapter N` headings define the indexed source ranges. The parser deliberately
does not treat the table-of-contents lines or prose such as a lowercase
"chapter 11" reference as structural headings. The two candidates are:

- Reference: `str::split_inclusive` line scan, explicit byte ranges, copied
  chapter bodies, then Phoenix's existing `QpsBuilder`.
- Candidate: `memchr` byte scan, the same validated ranges, borrowed chapter
  slices, then the same QPS builder.

The index contains one QPS document per explicit chapter. Both candidates must
match all book/chapter offsets, QPS counts, and 25 sampled chapter queries.
Each receipt is one 15-pair alternating run, with two warmups and the same
deterministic 10,000-resample paired bootstrap. Negative speedup means the
borrowed candidate was slower. The rule still requires at least a 5% median
advantage and a confidence interval wholly beyond zero.

| Receipt | Borrowed median speedup | Paired 95% interval | Exact parity | Receipt SHA-256 |
| --- | ---: | ---: | --- | --- |
| `forge-enoch-lane-a-index-r1.json` | -0.34% | -2.88% to 0.40% | yes | `dc1d82f8c8f82edfb8c0b164bc05534d18cf3bdd2e64df98e61d88040e4b4c70` |
| `forge-enoch-lane-a-index-r2.json` | -1.38% | -5.05% to 0.50% | yes | `f1486085dcc1da1d2f8d42dd2879169d85932985f097d56fc785ec3cdfae5cc7` |
| `forge-enoch-lane-a-index-r3.json` | -1.92% | -7.50% to -0.68% | yes | `565954c301f37441fa7fbb8c8ab8eae4d07e9072ccf9e0b3b06850f0dcc5c0df3` |
| `forge-enoch-lane-a-index-r4.json` | -2.05% | -4.71% to -0.26% | yes | `a892b706b2c7d25d0d6f0fe999c514cd9f9400cd1904f5ebcccc2408d02a11ac` |

All four runs produce 5 books, 25 chapters, 4,992 terms, 12,795 posting
rows, 58,594 positions, and an 846,232-byte QPS index estimate. The reference
candidate copies 315,466 chapter-body bytes; the borrowed candidate copies
zero chapter-body bytes. Even so, borrowing did not win the timed end-to-end
structure-plus-index operation. The result is `no_supported_winner`, so this
stage's structural representation and QPS index were dropped after each run;
the receipts contain only aggregate metadata and signatures. The earlier
PFVIEW01 artifact is only the separately qualified offset/segment source view,
not this structural parse or QPS index.

The measured interval begins after the source has been read, hash-verified,
and held as an in-memory buffer. Cold-cache and file-read performance are not
included. Search checks establish parity for these sampled inputs, not broad
relevance quality. The command used for each replicate is:

```powershell
$env:CARGO_TARGET_DIR = 'D:\phoenix-target-overgraph\forge-lane-a-20261127'
cargo run --release --offline --bin bench-enoch-lane-a -- `
  --source-file 'D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\E notes\F notes\THE COMPLETE Enoch.txt' `
  --expected-bytes 329220 `
  --expected-sha256 '1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df' `
  --trials 15 `
  --output 'receipts\forge-enoch-lane-a-index-rN.json'
```

Replace `rN` with a new run number to preserve every receipt. No source text,
chapter copies, structural spans, or index data are written by this benchmark.

## Enoch B01 follow-on: tokenizer and QPS integration

The earlier stage profile separated parse, chapter-copy, QPS insertion, and
index finalization. Across four runs, parsing took about 0.24 ms and copying
chapter bodies took about 0.12-0.14 ms; QPS insertion and finalization together
accounted for roughly 10.5 ms of an 11 ms measured build. Removing 315,466
copied chapter bytes therefore did not create a repeatable speed win. The
stage-only receipts are `forge-enoch-lane-a-profile-r5.json` through `r8.json`.

### ASCII tokenizer candidate

The reference is the current Phoenix `char`-based tokenizer. The isolated
candidate scans ASCII bytes directly and falls back to Rust's Unicode
classification and lowercase iterator for non-ASCII characters. Both produce
the same token strings, positions, and sentence-segment IDs on the full Enoch
chapter set, including Unicode parity controls. Only token generation is timed;
structure parsing, QPS insertion, and hashing the output signature are outside
the timed interval.

| Receipt | Fast-path speedup | Paired 95% interval | Token parity | Receipt SHA-256 |
| --- | ---: | ---: | --- | --- |
| `forge-enoch-tokenizer-r1.json` | 43.34% | 40.79% to 45.99% | exact | `09be903ab6bce6bfe54f2a5cf6c852e35d6e55a81a73f7791ba3391eeb2690b5` |
| `forge-enoch-tokenizer-r2.json` | 41.92% | 39.81% to 45.02% | exact | `8d31503f2f6c543744ebd7cad396e30c4c3bcc5ce52ae9d05f573ac89fd62f16` |
| `forge-enoch-tokenizer-r3.json` | 42.16% | 41.44% to 46.48% | exact | `42c63530a115f0fa7b56d100b8ab69496b2155bc18fa89ab6c406c548d25d43a` |
| `forge-enoch-tokenizer-r4.json` | 40.71% | 39.09% to 42.64% | exact | `b0252f0c2c346148c2d2f9579092cc911997f9a97b7294c03eabb6bf22891ce8` |

This is a tokenizer microbenchmark on one document, not an end-to-end engine
claim. It justified the next isolated integration test.

### Full QPS builder integration

The stock Phoenix QPS crate and an isolated copy with only the ASCII fast path
were built into the same release benchmark. Each path builds the actual QPS
index from all 25 Enoch chapters, then checks index statistics and every
returned `SearchHit` field for the same 25 chapter queries. Timings include
builder setup, all chapter inserts, and index finalization; the query
fingerprint is outside the timed region. No index or token data is persisted.

The first four v1 receipts are preserved, but their inferential claims are
superseded because that version omitted sorting bootstrap resamples before
selecting percentile bounds. The defect produced reversed bounds in r3 and r4.
The metadata-only erratum is `forge-enoch-qps-e2e-r1-r4-erratum.json`; the four
corrected v2 receipts below are the accepted benchmark set.

| Receipt | Index-build speedup | Paired 95% interval | Exact index/search parity | Receipt SHA-256 |
| --- | ---: | ---: | --- | --- |
| `forge-enoch-qps-e2e-r5.json` | 19.39% | 16.03% to 20.19% | yes | `4c068361f95cd1186135852c7c80149eb265d4bdba95b610190ef7c9851d1306` |
| `forge-enoch-qps-e2e-r6.json` | 17.62% | 13.54% to 18.98% | yes | `008a669e0fc4fa8baec92258a1067fb348eb5815487556af1c8baaea06f18fdd` |
| `forge-enoch-qps-e2e-r7.json` | 15.71% | 14.20% to 18.64% | yes | `ee6c50769b19780b82eb1d3ad50d79bc563c47b8dbf2926d011156787edb21eb` |
| `forge-enoch-qps-e2e-r8.json` | 16.64% | 4.29% to 20.30% | yes | `14896eea1c728580d3395538cb008cae948a67afe82ccf94b4d0005492f8841e` |

Each index contained 25 documents, 4,992 terms, 12,795 posting rows, and
58,594 positional entries. Across the four runs, QPS build p50 was 9.78-10.13
ms with the stock tokenizer and 8.13-8.67 ms with the isolated fast tokenizer.
The candidate wins the predeclared 5% median + positive-interval rule in all
four corrected runs. The fast implementation remains in the experiment-only
copy; the production Phoenix crate was not intentionally edited.

### Full structure plus fast QPS

With the fast QPS copy active, the full timed operation again compared the
reference line parser plus copied chapter strings against the `memchr` parser
plus borrowed chapter slices. Both outputs remained exact. No run met the
winner rule: median borrowed speedups were `-3.42%`, `-0.35%`, `-2.19%`, and
`+0.39%`, and every interval included zero. Receipts are
`forge-enoch-lane-a-index-r9.json` through `r12.json`. The borrowed view still
avoids 315,466 bytes of temporary chapter-text copies, but this one-document
measurement does not support a speed claim.

| Receipt | Borrowed speedup | Paired 95% interval | Receipt SHA-256 |
| --- | ---: | ---: | --- |
| `forge-enoch-lane-a-index-r9.json` | -3.42% | -4.30% to 5.31% | `1e8348f60061d57eab0f014cf23f30db63ff2d08c9a9c81c3c2a55f5a04e71e9` |
| `forge-enoch-lane-a-index-r10.json` | -0.35% | -2.27% to 2.29% | `10286253cbe2ac71f125999162738bb86a9d6f76e5000a2e96a86ec72b2f0f72` |
| `forge-enoch-lane-a-index-r11.json` | -2.19% | -9.50% to 2.18% | `bcb8b186a699cc5d995676079c72d5e517e394e10ac41ca6671664e4087df188` |
| `forge-enoch-lane-a-index-r12.json` | 0.39% | -6.01% to 3.30% | `cacb816205cea8b2f67e0c256a31f1fbbebb7fa37f54acde5274866bbd7d39d55` |

### Builder capacity hint probe

A separate candidate reserves document capacity from the 25 explicit chapter
count and term capacity from `source_bytes / 64` (`5,144` requested versus
`4,992` actual terms). It does not scan content to derive the estimate. All
four runs preserved exact index/search signatures, but speedups were
`-2.90%`, `-1.24%`, `+1.13%`, and `+2.12%`; all are `no_supported_winner`.
The generic byte-derived reservation is not selected for this Enoch run.
Receipts: `forge-enoch-qps-capacity-r1.json` through `r4.json`.

| Receipt | Reserved speedup | Paired 95% interval | Exact parity | Receipt SHA-256 |
| --- | ---: | ---: | --- | --- |
| `forge-enoch-qps-capacity-r1.json` | -2.90% | -8.21% to 3.86% | yes | `ea256b98432b9006024857670a46b7af51a8af9fc80aa25fe8fbc79e3add27ce` |
| `forge-enoch-qps-capacity-r2.json` | -1.24% | -5.83% to 0.85% | yes | `0478a8f4002d420c38c835ea6e0dc41cf3dd0d1b1a841f96521445cb3b65afc7` |
| `forge-enoch-qps-capacity-r3.json` | 1.13% | -8.68% to 5.72% | yes | `71d89b17636931ffc6187540e737ad033aac6931cd1532ad02b67a6e86fb30e4` |
| `forge-enoch-qps-capacity-r4.json` | 2.12% | -2.80% to 2.69% | yes | `c4436eeec898a206235dfe48060e5bd6ca597a2ffe147a07633eb68ed8ac65050` |

Every follow-on receipt records the frozen Enoch source hash and states that no
source text or parsed data was persisted. The QPS fork, benchmark binaries,
and all new receipts remain inside this isolated experiment. The next Enoch-only
step from the B01 follow-on was to qualify the Lane A representation before
testing later ingestion lanes; do not expand to the Bible or manuscript collection.

## Enoch B02: GLiNER full-source baseline

The pinned Phoenix GLiNER 2.5 FP32 path was run over the complete selected
Enoch file with the fixed exploratory labels `person`, `place`, `people group`,
`deity`, `angel`, `religious text`, and `event`. This is a latency and
source-coordinate baseline only; no gold annotations were created, and the
entity counts are not a semantic-quality score.

| Receipt | Threads | Windows | Entities | Median full-source inference | Repeat parity | Receipt SHA-256 |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| `forge-enoch-ner-baseline-r1.json` | 8 | 237 | 4,420 | 107.31 s | exact across 3 measured repeats plus warmup | `8793aabfcc219082bb4aa66c4e1ca4b4490e37ebe25e5a21fa89e7cab6238326` |
| `forge-enoch-ner-baseline-r3-t4.json` | 4 | 237 | 4,420 | 129.56 s | exact baseline fingerprint in all 3 measured repeats plus warmup | `a1c9e1f36d73eda0c985e23a8f832ddfa4673cf8b6d29419d8964867ba75d6c` |

The source was 329,220 bytes / 71,340 model words with SHA-256
`1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df`.
All words were covered, every returned span matched the exact UTF-8 byte range,
and the model returned the same 4,420 spans and BLAKE3 output fingerprint in
all repeated passes. Model initialization took 2.77 s. The process was observed
at roughly 1.15–1.26 GiB working set during inference; this is sampled usage,
not a measured peak. The selected ONNX Runtime bundle contains the CPU runtime
only, so this baseline used no GPU. The baseline receipt does not bind a GPU
device identity; the RTX 3080 name came from a separate historical inventory.

The original receipt's `chapter_regions: 40` was a naming error: it counts
regions found by the generic GLiNER chunker, not canonical Enoch chapters.
The Enoch structural parser recognizes 5 books and 25 explicit numeric chapter
headings. The generic chunker also splits at 12 uppercase inner headings and
2 prose lines that begin with “chapter”. The metadata-only erratum is
`forge-enoch-ner-baseline-r1-erratum.json`; the original receipt remains
unchanged. Later receipts call this field `chunker_regions`.

This run establishes that Lane B is currently the dominant measured cost for
this single source: about 107 s warm inference versus about 8 ms for the QPS
index build. This is a single-document baseline, not a corpus-wide throughput
claim. The 4-thread candidate used the same source, model, labels, chunking,
precision, and output checks as the 8-thread reference. Its median was 129.56 s,
20.74% slower than the 8-thread median, so it is not a winner. The 8-thread
setting is only the best of the completed settings tested so far; this does not
prove a global thread-count optimum.

`forge-enoch-ner-baseline-r3-t4-binding.json` binds that run to its exact
benchmark source SHA-256 and release executable SHA-256. Both were last written
before the run started; the binding also records the fixed model asset manifest,
runtime, thread count, and result receipt hash.

The next Enoch-only probe set 16 ONNX intra-op worker threads per session on a
16-logical-processor host and required the exact output fingerprint. The CPU
probe was stopped after 1,318 s (about 22 min), more than 12 times the 8-thread
median for one full-source pass, without reaching the harness's receipt write.
The metadata-only timeout record is
`forge-enoch-ner-baseline-r2-t16-timeout.json`. It has no candidate fingerprint,
so 16-thread output parity and latency are unverified; this attempt is not a
winner. The selected CPU runtime did not use a GPU; this older receipt does not
independently identify the machine's graphics device.

The complete 8-thread result remains the usable Enoch B02 reference. No
extracted names, source text, or parsed document structures were saved.
Further Enoch-only work should reduce the repeated per-window model cost or
qualify a working GPU execution provider before considering wider corpora.

## Enoch B03: structural parser microbenchmark

The first B03 comparison times the existing Enoch structural parser against its
byte-scanning `memchr` implementation on the same already-resident source
buffer. File reading and correctness checks are outside the timed region. The
run alternates candidate order for 251 paired trials after five warmup pairs;
both implementations produced exactly the same five-book, 25-chapter ranges,
and every UTF-8 boundary and contiguous source range check passed.

| Receipt | Reference p50 | `memchr` p50 | Paired median change | Paired bootstrap 95% interval | Result |
| --- | ---: | ---: | ---: | ---: | --- |
| `forge-enoch-structure-b03-r1.json` | 196.70 µs | 207.90 µs | -6.356% | [-7.110%, -5.389%] | No winner; keep the standard parser |
| `forge-enoch-structure-b03-r2.json` | 229.30 µs | 258.90 µs | -6.260% | [-7.670%, -5.031%] | No winner; keep the standard parser |

The second receipt binds the run to its exact benchmark source and release
executable hashes; r1 is retained as the earlier unbound attempt. R2 benchmark
source SHA-256: `e236277d234420a7ff3ff4ed424405bd80a5058ba7a59f8c3bc360d2d24aad57`.
Release executable SHA-256: `f855344febad0ff9586ce32fb58c4560509072313aec8f3e93893c667984b9fa`.

The receipt stores only counts, a byte-range fingerprint, timing samples, and
the Enoch source identity. It does not contain Enoch text, extracted names, or
serialized book/chapter ranges. This is a parser-latency check, not a complete
dynamic-chunking or semantic-quality qualification for Lane C.

## Enoch B03: native structural-substrate failure

The first full-substrate check exercised the existing
`phoenix-chunker::build_structural_substrate` implementation against the
independent five-book, 25-chapter Enoch parser. It correctly found 25 chapter
starts, but did not produce the same chapter ends. The failure receipt is
`receipts/forge-enoch-substrate-b03-r1-fail.json` (SHA-256
`520d0d9d570f1aba87d46fc31dc1cac0faaea75b6cd5759e1cab27aa1228ca9d`).

The diagnostic counters isolate two causes without recording source text:

- `raw_chapter_ranges` splits at the next `Chapter` heading but does not close
  a chapter at a new `Book` heading.
- `raw_paragraph_ranges` recognizes only blank-line separators. This Enoch file
  has 4,862 nonblank physical lines and no blank lines, so it becomes one
  paragraph. The native result also has 102 sentence spans outside the
  reference chapter ranges and 12 crossing a chapter boundary.

The failed warm-up took 179,081 µs. It was not a measured sample or a valid
performance result. The receipt is retained as a failed qualification record;
it contains only source identity, counts, booleans, hashes, and timing metadata.

## Enoch B04: book-aware, line-backed substrate

Rather than change the shared Phoenix chunker, this isolated Enoch experiment
uses its independently checked book/chapter ranges to partition the source
into preamble, book-header, chapter-header, and chapter-body regions. It uses
physical line ranges as the source-backed units because the selected file has
no blank lines. The standard Phoenix sentence splitter and chunk builder run
inside each body region, preventing a sentence or chunk from crossing a book
or chapter boundary. Header lines remain explicit source ranges and are not
misreported as body paragraphs.

Release receipt: `receipts/forge-enoch-substrate-b04-r1.json` (SHA-256
`dfe54136813bc1896383368d34241edcfaef1a4b35e726c1fee015379fdc10f7`). It
records 2 warm-ups and 9 measured runs; the median was 1,320 µs. The measured
samples in order were 1,320, 1,340, 1,094, 1,063, 1,485, 1,391, 1,073, 1,519,
and 1,063 µs. The fingerprint was identical on all runs.

The candidate produced 5 books, 25 chapters, 4,862 physical-line units, 56
contiguous regions, 2,576 sentence ranges, and 828 chunks at 500-byte target
size with 100-byte overlap. Independent parser agreement, line-scanner parity,
UTF-8 boundaries, exact source coverage, chapter alignment, region partition,
sentence/chunk containment, and sentence coverage all passed.

This is a single-source structural baseline, not a speedup claim: B03 and B04
produce different structural outputs, so their timings are not an apples-to-
apples winner comparison. The Enoch text read and SHA-256, reference parse, and
correctness validation were outside the timed interval. The receipt persists
no source text or parsed ranges. It does not qualify NER, semantic quality,
meaning frames, graph construction, dense retrieval, or the complete Forge
pipeline. No Bible or manuscript/story source is in scope or should be added
until the user explicitly expands the corpus.

## Enoch B05: chapter-bounded GLiNER integration

B05 feeds the pinned GLiNER engine the verified Enoch preamble and 25 chapter
bodies as separate source slices. Heading bytes are excluded from inference;
local model offsets are lifted back into the original UTF-8 byte and model-word
coordinates. Every returned span is checked against the original source and
its allowed body region. The run used the same 8-thread FP32 CPU model, labels,
384-word chunks, 64-word overlap, and 0.5 threshold as the B02 baseline.

The metadata-only receipt is `receipts/forge-enoch-ner-chapter-b05-r1.json`
(SHA-256 `f91d373afe45afd96f79ac97057df559a59c4740fc345f8186d67aef5d92e2ea`).
The source, parser, Cargo lock, model-asset manifest, and release executable
are bound in that receipt. The candidate had 26 inference regions, 236
windows, 71,260 covered body words, and 80 excluded heading words. Warm-up
plus all three measured passes produced 4,427 entities and the same output
fingerprint; all source, region, label, and finite-score checks passed.
Measured times were 128.420, 115.547, and 134.254 seconds (median 128.420 s).
No extracted names, source text, parsed spans, or indexes were persisted.

Compared with the earlier B02 receipt, B05 appeared 19.7% slower, but those
were separate runs without paired process-load telemetry, so the gap could not
be attributed to segmentation. The matched B07 diagnostic below does not
reproduce a stable penalty. B05 is not a performance winner, and its changed
segmentation means the 4,427 outputs are neither an exact-parity nor a
semantic-quality result against B02's 4,420 outputs.

## Enoch B06: model-window bucket diagnostic

B06 mirrors the model's actual terminal-period rule and length-bucket choice
without loading or running the model. The whole-source layout used 237 windows
and 97,984 total padded word slots; the chapter-body layout used 236 windows
and 97,664 slots. Bucket counts were nearly identical: whole-source
`128:9, 256:19, 320:2, 384:22, 448:185`; chapter bodies
`128:10, 256:17, 320:2, 384:21, 448:186`. Both layouts covered every word in
their stated scope. The padding hypothesis therefore does not explain B05's
earlier unpaired latency difference.

Receipt: `receipts/forge-enoch-window-profile-b06-r1.json` (SHA-256
`0ff7e466ce4af8455ab5aa9546a0b6e9139b6b6203a9d529bec7f3d44ea85042`). It
persists only bucket counts, word counts, hashes, and run metadata; it has no
inference, source text, or parsed document payload.

## Enoch B07: same-process alternating NER timing diagnostic

B07 loads one engine and alternates the whole-source and chapter-body methods
in three measured pairs after warming each method once. Both arms use the same
Complete Enoch buffer, 8-thread FP32 model, model assets, labels, threshold,
chunk size, and overlap. The run order was whole/chapter, chapter/whole,
whole/chapter. Within each arm, all measured fingerprints exactly matched its
warm-up; all returned byte spans were valid and contained in that arm's input
regions.

| Arm | Measured seconds | Median |
| --- | --- | ---: |
| Whole source | 125.124, 111.743, 101.551 | 111.743 s |
| Chapter bodies | 112.409, 118.851, 99.364 | 112.409 s |

The medians differ by 0.596% (chapter bodies slower), while the three paired
changes vary in sign: +10.16%, -6.36%, and +2.15% speedup for chapter bodies.
With only three pairs and that spread, this is no stable winner or semantic
comparison. It indicates the earlier B05 latency gap was not reproduced as a
consistent per-region penalty under matched same-process conditions. The
segmentation outputs remain different (4,420 vs. 4,427 entities), so no
semantic equivalence or recall advantage is claimed.

Receipt: `receipts/forge-enoch-ner-paired-b07-r1.json` (SHA-256
`ae00462441bfd753ed3ad5b8f8492b1e80b94106211b735cd5a02d7b572a801f`). Its
benchmark source, parser, lockfile, executable, Enoch source, ONNX Runtime,
and pinned model asset manifest are hash-bound. Source text, parsed document
data, and entity text were not persisted.

The next justified Enoch-only step is not to select a semantic winner from
these counts. It is to choose a frozen evaluation set with independently
reviewed entity spans if semantic recall/precision is needed, or continue
integrating the source-backed structural and lexical representations while
keeping the NER output transient. No Bible or manuscript/story source is in
scope.

## Enoch B08: transient integrated Lane A + Lane B generation

B08 exercises one shared, read-once Enoch UTF-8 buffer through the currently
implemented single-owner path: independent structural parse and validation,
source-backed line/region/sentence/chunk ranges, the experiment QPS lexical
index, and chapter-bounded GLiNER inference. It builds one in-memory generation
at a time, runs one warm-up plus three measured generations against the same
loaded 8-thread FP32 CPU model, fingerprints each output, validates source and
region containment, and checks repeatability. It does not claim a relevance
benchmark: its 25 QPS smoke queries are the first six words of their own
chapters and are used only to ensure each chapter document is searchable.

Release receipt: `receipts/forge-enoch-forge-transient-b08-r1.json` (SHA-256
`63acac4499ccad29ff32d7b91255a70512b9c328680f8c59547fd537889c3dda`). The
selected source is bound to SHA-256
`1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df` and was
read once. Each receipt explicitly records `source_text_persisted: false`,
`parsed_document_data_persisted: false`, `entity_text_persisted: false`, and
`index_persisted: false`; parsed structures, mentions, chunks, queries, and
indexes remained in memory and were discarded after each pass.

| Output | Result |
| --- | ---: |
| Books / chapters / physical lines | 5 / 25 / 4,862 |
| Contiguous regions / sentences / chunks | 56 / 2,576 / 828 |
| QPS documents / terms / posting rows / positions | 25 / 4,992 / 12,795 / 58,594 |
| QPS estimated index bytes | 846,232 |
| Chapter-prefix smoke queries with hits | 25 / 25 (not relevance evidence) |
| GLiNER entities (transient) | 4,427 |
| Invalid source spans / region spans / labels / non-finite scores | 0 / 0 / 0 / 0 |

The three integrated-generation samples were 112.312, 110.274, and 103.907 s
(median 110.286 s; range 103.920–112.337 s). The warm-up was 118.120 s.
NER accounted for 103.907–112.312 s per trial; parser, structural, and QPS
build stages together were under 13 ms per trial. Identical generation
fingerprints across warm-up and all measured runs passed. This localizes the
next optimization work to model inference and its invocation/batching path;
structural and QPS preparation are already negligible in this single-document
run.

The runner and fingerprint module are each below 800 lines. Runner SHA-256:
`9af83eedf8bf0469d0f07623e707812248be8c979bf1b950ddc768ac174f12a6`;
fingerprint module SHA-256:
`9d8143bb3314293c454562ddb0b75230dc97bb8c77abc6dea0a24a4bd6616bb4`;
release executable SHA-256:
`52c08ad47e9e66c3ced585b0fc106b18fc73c059ba1c4b05b9b21206b043294c`.
The full experiment workspace test suite passed (65 tests), and all-target
Clippy passed with warnings denied. B08 qualifies only a deterministic,
transient, single-document sequential integration. It does not yet implement
or qualify cross-document scheduling/backpressure, dynamic entity-aware
chunking, ALEX or graph convergence, ANN, incremental reuse, atomic
publication, crash recovery, or retrieval quality.

## Enoch-only scope and plan-flight naming

The only natural document in scope is `THE COMPLETE Enoch.txt`. No Bible,
research-library, or manuscript/story document may be added until the Owner
explicitly expands the corpus. Parsed source ranges, entity mentions, chunks,
queries, and indexes are transient; receipts may retain only counts, timings,
hashes, and validation outcomes until a final winning run is selected.

The local `B03`–`B08` filenames are historical diagnostics and do not map
one-to-one to the Full Engine Plan's `B00`–`B11` flights. In particular, the
initial worker-pool pilot was temporarily named `B09`, but it measures only
single-lane CPU NER scheduling. It is **not** plan B09 (retrieval coexistence)
or a full plan B04 multi-lane qualification. The follow-up was renamed C01 to
keep that distinction explicit. The later B09 section below is the actual
retrieval-coexistence flight. Plan B04 now has a partial Enoch-only CPU overlap
result; full CPU/GPU qualification remains open.

The first worker-pool receipt also exposed an audit-check bug: the checker
compared the maximum in-flight byte count from one instant with the maximum
region count from any instant, incorrectly combining separate peaks. The
corrected check counts actual simultaneous over-budget admissions. Its failed
receipt is retained, while parsed byte-range metadata was removed from the
passing pilot receipt; see the companion sanitization receipt.

## C01: CPU NER scheduler confirmation

The corrected bounded scheduler was re-run as five alternating paired trials
against the serial NER setting. Both arms processed the same 26 source regions,
emitted 4,427 mentions, and matched the frozen B08 fingerprint in every warm-up
and measured trial. Invalid source spans, region spans, labels, non-finite
scores, and simultaneous byte-budget violations were all zero. The largest
region (130,873 bytes) was admitted alone under the 65,536-byte limit.

| Arm | Median NER time | Peak process working set |
| --- | ---: | ---: |
| 1 model × 8 ORT threads | 101.942 s | Included in process peak |
| 2 models × 4 ORT threads | 97.995 s | 3.43 GiB process-wide peak |

The parallel arm was faster in all five pairs; its median speedup was 1.0403×
(4.03%). This is a promising but modest Lane B scheduler candidate with higher
resident model memory, not a selected engine winner or plan B04 qualification.
The source was read once. The receipt contains metadata, counts, timings, and
hashes only; source text, parsed data, mentions, and indexes were not persisted.

Receipt: `receipts/forge-enoch-cpu-ner-scheduler-c01-r1.json` · SHA-256
`cfe6b0372f40b5a1b55a4ffcd2d12505b20d4db56221189c8d91b1eb9da7ca91`.
Runner SHA-256 `d55afebe9ca9a733365c67b6991dbb2b6e4eecd4d4199bd17ef9fdea0bc3c6b4`;
scheduler SHA-256
`b3547cdf50cd48c48bd085ec5d80f204e89ff735bf958b88524c455065a32d51`.

## B09: retrieval coexistence during Enoch NER

Two QPS readers ran through one transient 25-chapter index while the full
source-backed NER pass ran. The input set reuses B08's chapter-prefix smoke
queries, so this measures response latency and exact result stability, **not
retrieval relevance**. Each query response matched its pre-inference result;
both NER arms matched all 4,427 baseline mentions and the B08 fingerprint, with
zero scheduler byte-budget violations.

| Condition | NER threads | NER time | Query count | Query p95 |
| --- | ---: | ---: | ---: | ---: |
| Idle baseline | — | — | 1,000 | 337 µs |
| During NER | 8 | 101.86 s | 9,272 | 538 µs |
| During NER with two-thread reserve | 6 | 104.22 s | 9,809 | 512 µs |

Peak process working set was 1.20 GiB. The 6-thread arm reduced query p95 by
26 µs relative to the 8-thread arm while NER took 2.36 s longer; this single
run is a resource-reservation diagnostic, not a statistically qualified
default. The frozen B08 QPS fingerprint matched, and all 1,000 baseline query
responses plus every response during inference had exact result parity.

Receipt: `receipts/forge-enoch-retrieval-coexistence-b09-r1.json` · SHA-256
`9b0c7514edff55d4a61b37251c9738ea8cdc1ea56379b1ecd61981c8dedd895b`.
Runner SHA-256
`d4ae8d4e66fa215fe7257db689b7716b02cc20ef1b406b305e56dba4f8ea01d3`;
query module SHA-256
`ec30a293b18f32bb67e05f25a0b0cac069b9af1b569ce2c2fd81a073ae6ee820`;
release executable SHA-256
`67761999f45d7e75ef19d9cf5fd5ffc635eb240eae11e2aa1acf1d672923024c`.

At the B09 checkpoint, the experiment workspace test suite passed 73 tests and
warning-denied workspace Clippy passed. The expanded B04 runner is covered by
the full-workspace verification below.
At this B09 checkpoint, the Enoch-only responsiveness result was complete while
B04 concurrency qualification and B05–B08, B10–B11 were still open. GPU
qualification remains unavailable with the pinned CPU-only ONNX Runtime build.

## B04: concurrent structural/QPS and CPU NER lanes (partial)

This Enoch-only run builds the verified book/chapter structure, source-backed
line/region/sentence/chunk views, and transient QPS index on Lane A while a
resident two-model CPU NER pool runs on Lane B. The source is read once, parser
implementations agree before the timed trials, and one warm-up plus three
measured runs must match every frozen B08 structure, QPS, NER, and generation
fingerprint. All four runs passed exact parity and recorded positive measured
overlap.

| Measure | Result |
| --- | ---: |
| NER pool startup | 9.731 s |
| Concurrent NER time, 3 measured runs | 93.890–95.691 s; median 95.412 s |
| Lane A time | 10.870–11.703 ms |
| Measured Lane A / Lane B overlap | 10.864–11.698 ms |
| Peak process working set | 2.32 GiB |
| Peak completed inference regions | 26 / 26 |
| Entities, exact B08 parity | 4,427; all fingerprints identical |
| Invalid spans, labels, scores, simultaneous byte-budget violations | 0 |
| Bounded queue / source-byte budget | 4 jobs / 65,536 bytes; oversized region runs alone |
| Persisted source, parsed data, query text, entities, or index | No |

The largest inference region was 130,873 bytes and was admitted alone; the
simultaneous budget-violation count remained zero. Structural and QPS work
overlapped with inference but completed in about 12 ms, so this result proves
the dependency-aware CPU lanes actually overlap and preserve B08 outputs. It
does **not** establish a material throughput speedup: the measured NER pass
remains about 94–96 s, and there is no matched serial Lane A + Lane B control
in this run. The pinned ONNX Runtime is CPU-only; GPU scheduling, ALEX, Lane C
entity-aware frames, multi-document scaling, and production qualification are
not covered.

Receipt: `receipts/forge-enoch-concurrent-lanes-b04-r2.json` · SHA-256
`ea0e2f77d2458d4f389234e8c2349843938550c105f34d4141ae2701e085af68`.
Runner SHA-256
`4011e2e2f351cd3bf4cafca8fdeb4cebb20e00ac54cee989e45bc7871846b167`;
scheduler SHA-256
`b3547cdf50cd48c48bd085ec5d80f204e89ff735bf958b88524c455065a32d51`;
fingerprint module SHA-256
`9d8143bb3314293c454562ddb0b75230dc97bb8c77abc6dea0a24a4bd6616bb4`;
release executable SHA-256
`2f85bb2d98c96861df79270625b05234a5c067c116934c61b25bbed243e6c14b`.

The earlier r1 PASS receipt is preserved as-is; r2 adds peak working-set
telemetry to the receipt and is the complete result used above. The full
workspace suite passed 113 tests after B04 was added, and
`cargo clippy --workspace --all-targets --offline -j 1 -- -D warnings` passed.

Plan B04 has partial Enoch-only CPU concurrency evidence. It does not qualify
the full GPU lane, which is unavailable with the pinned CPU-only ONNX Runtime
build.

## B05: transient graph/index convergence (partial)

The B05 runner reused the exact B08 Enoch generation and compiled its
structural chunks plus GLiNER mention evidence through Phoenix's graph snapshot
compiler. Source, parsed structures, query indexes, mention surfaces and graph
outputs remained in memory only. The only new durable output is a metadata-only
receipt.

The first attempt (r1) correctly failed because one of 4,427 mention spans did
not fit wholly inside a single structural chunk. The run wrote a small failure
receipt and no parsed text. The repair preserves that mention's source range
as evidence with no chunk link; it neither drops the mention nor invents a
cross-boundary chunk assignment. The r2 receipt records one such span.

| Measure | Result |
| --- | ---: |
| Source reads / source bytes | 1 / 329,220 |
| Structural chunks / QPS documents | 828 / 25 |
| GLiNER mentions / graph evidence anchors | 4,427 / 4,427 |
| Mentions without one containing chunk | 1; retained unlinked |
| Graph atoms | 841 |
| Graph compile, 3 measured runs | 3.667–5.939 ms; median 3.735 ms |
| Exact graph parity with warm-up | 3 / 3 |
| Exact B08 generation, NER and QPS parity | Pass |
| Facts / roles / projected edges / bundles | 0 / 0 / 0 / 0 |
| Canonical entity IDs assigned / graph persisted | No / No |
| Source or parsed document data persisted | No |

This is an evidence-only convergence seam, not a complete plan-B05/full-engine
qualification: semantic fact extraction, entity resolution, persistent graph
generation, atomic publication, ANN, peak working set and GPU behavior remain
unmeasured. In particular, the graph compile timing excludes NER and model-pool
startup and must not be compared to end-to-end ingestion latency.

Failed r1 receipt: `receipts/forge-enoch-convergence-b05-r1.json`.
Successful r2 receipt: `receipts/forge-enoch-convergence-b05-r2.json` · SHA-256
`7fb3341b7688b1c24938c99d6ce464d378450cea7740dda98e3951c549414111`.
Runner SHA-256
`021056a92901bf54cf6008ae53c16b6c75389e7d23d42fc4d7dbc2b8b658c36e`;
release executable SHA-256
`1b639e0bf8c50df09f5f99346597652af52bd59e35552ccc5ae1dcb3352a3efd`.

## B06: unchanged-refresh identity diagnostic (partial)

B06 reads and hashes the Complete Enoch source once, then builds a metadata-only
manifest from the frozen B08/B05 receipts. The cache keys include a logical
source ID plus content revision and the relevant parser, chunker, QPS, model,
runtime, graph compiler and stage configuration identities. A composite
generation fingerprint includes the graph result; the earlier B08 fingerprint
is retained separately because it predates graph compilation.

| Measure | Result |
| --- | ---: |
| Source streaming read + SHA-256 | 477 µs; 329,220 bytes, one read |
| Unchanged metadata lookups | 1,000,000 / 1,000,000 hits |
| Metadata lookup cost | 39.114 ms total; 0.196 µs per 5-stage round |
| Chunker config change invalidates | structure, graph, generation |
| Chunker config change preserves | QPS, NER |
| NER config change invalidates | NER, graph, generation |
| NER config change preserves | structure, QPS |
| Parsed payloads or indexes written to disk | No |

Five regression tests verify stable/domain-separated keys, source identity
separation for equal content, chunker/model invalidation closure, and graph
inclusion in the composite generation fingerprint. This is an identity and
manifest lookup diagnostic only: it does **not** prove persistent refresh or
reuse of parsed/compiled payloads. It also does not model caller authorization;
a real engine must recheck access before reusing any cached payload.

B06 r1 is preserved as a superseded metadata-only PASS; r2 is preserved as a
failed invalidation-check attempt. Successful r3 receipt:
`receipts/forge-enoch-refresh-identity-b06-r3.json` · SHA-256
`e2abed8699765eeae1932480c81ed9786c8edd2b34fc68c43e44bd5c57530dc2`.
Runner SHA-256
`38971a935066dfb7a51d32f94368d9d526c3da1d2b991949f26c6042932f6edf`;
release executable SHA-256
`f781fa6a030f4f09c7d1919f08c5368d0a508fe51d9bb438c2bc0bd7f667ad44`.

### B06 transient structural payload cache

A separate in-memory cache probe now exercises actual `Arc` payload reuse under
the no-retention policy. It shares one canonical source buffer and stores
chapter content identities separately from each revision's source-range
bindings. A source revision hit returns the identical snapshot. The test edits
chapter 1, shifting the ranges of all later chapters: the other 24 content
payloads are reused by pointer identity while their range bindings are rebuilt
from the edited parse. A fresh full parse produced identical structure and
chapter products. Different logical source identity or parser/configuration
identity forces a miss. The cache and edited source were discarded when the
process exited.

| Measure | Result |
| --- | ---: |
| Cold structural payload build | 741 µs |
| Unchanged snapshot lookups | 200,000 / 200,000 hits in 5.167 ms |
| Changed chapter / unchanged chapter payloads reused | 1 / 24 |
| Shifted source ranges rebound to edited revision | Pass |
| Fresh full rebuild parity | Pass |
| Parsed payloads written to disk | No |

This closes the narrow structural payload-reuse check. B06 also now verifies
transient reuse of the actual immutable QPS index for an unchanged source
revision. It remains partial for NER/graph payload caching, multi-file durable
refresh, permission revalidation, and deletion invalidation.

The first r1 probe reused chapter objects that still carried old absolute byte
offsets; it is preserved and superseded. The fix separates reusable content
from source-specific range bindings and explicitly verifies the downstream
offset shift. Intermediate r2/r3 receipts are also retained: r2 preceded the
test-only Clippy cleanup, and r3's receipt ID did not match its output version.

Receipt: `receipts/forge-enoch-payload-cache-b06-r4.json` · SHA-256
`b8ead9302f0243ed11d7f8973b7384e72b5355b3922ff51084410db09ede1558`.
Superseded r1 receipt: `receipts/forge-enoch-payload-cache-b06-r1.json` ·
SHA-256 `6690333ece94b94dd14921dccaad8be1f5f4e331b71eb66123c9952b48a45dfe`.
Runner SHA-256
`e8b412acb37245ed63230718a1aa0558ea8a4e1cf63aee106a0f745e41064621`;
release executable SHA-256
`656e0cc904aefdde541431197772293131c5315d4b7e98c4bacaae51685b02d3`.

### B06 transient immutable QPS index cache

A follow-up uses the actual Phoenix lexical QPS builder and index on the same
Complete Enoch source. The cache key includes source identity, source revision,
parser identity, field configuration, and every QPS configuration field. A
same-revision lookup returns the exact same immutable `QpsIndex` through
`Arc`; source rename, parser/config changes, and a synthetic source edit all
miss. The edited revision builds a fresh index whose query fingerprint changes
as expected. Both generations exist only in process memory and are dropped at
exit.

| Measure | Result |
| --- | ---: |
| Frozen B08 QPS fingerprint parity | Pass |
| Same-revision cache hits / pointer identity | 200,001 / 200,001 |
| Verified invalidation axes | Source identity, source revision, parser, QPS config |
| Cold index build / edited full rebuild | 8.672 ms / 8.701 ms |
| Cache lookup verification loop | 200,000 in 4.551 ms (22.8 ns each) |
| Parsed source/index persisted | No |

The lookup loop includes map lookup, `Arc` clone, pointer-identity assertion,
and black-box use; it is not a production refresh speedup or latency claim.
Editing one chapter still rebuilds and tokenizes the full QPS index. This
qualifies only same-process unchanged-index reuse and cache-key separation for
one source; it does not qualify durable refresh or incremental posting updates.

Final receipt: `receipts/forge-enoch-qps-cache-b06-r2.json` · SHA-256
`2e3375d7b2993d46f118d98437ab45a762ceb5e854e2b383181169c1e3503f7e`.
The earlier pre-B07-fix r1 receipt remains preserved at
`receipts/forge-enoch-qps-cache-b06-r1.json` · SHA-256
`1c1de5f57ee14a1a9e774e9e4893dc750439e9fd14fcac2bd30c05d16712f175`.
Runner SHA-256
`d64282038671ee3af3022368217b55bb3638eebebe5387d7ad807787016ee9e625`;
release executable SHA-256
`6952e1bee44242161964fede86c223c924661e47eda3ef31e3d3bc0bbd0d09dd`.

## B07: single-chapter edit invalidation (partial)

B07 appends a labeled synthetic marker to the final Enoch chapter in memory,
then verifies the two structural parsers, source spans, per-chapter content
identities, and the QPS result. It checks that exactly one chapter identity
changes while the other 24 remain unchanged. The original source file is not
modified, and the synthetic text is not saved.

| Measure | Result |
| --- | ---: |
| Chapters / changed / unchanged | 25 / 1 / 24 |
| Baseline parser parity and B08 QPS parity | Pass |
| Edited parser parity and structure validation | Pass |
| Independent full edited QPS rebuilds | Identical |
| Baseline QPS build + verification | 14.225 ms |
| Edited full QPS rebuilds | 12.568 ms / 12.610 ms |
| NER rerun / incremental QPS upsert / payload reuse | No / No / No |
| Original or edited text/index persisted | No |

The measured timings are complete QPS rebuilds, not a delta-build speedup.
This initial run is an invalidation diagnostic; the follow-up below exercises
the existing builder's remove/insert update path. Rename/deletion, NER delta
execution, and multi-file refresh remain untested.

B07 receipt: `receipts/forge-enoch-update-invalidation-b07-r1.json` · SHA-256
`14def7bc8e8864152feef64c503f76e8b5b2a75ec5e286ddd2966da6f914b9a5a`.
Runner SHA-256
`280b8f1793752de1457abd6d43a5e58b0aa2eeea908b97913dc2706bafe99a8e`;
release executable SHA-256
`cdb105dc8578dcd909726de23144d3da2178f51f8f9073ad1c6847226e23a00d`.

### B07 actual QPS builder remove/insert update

The follow-up replaces the middle Enoch chapter body in memory, uses the real
QPS builder's `remove` + `insert` operations, and compares the finalized result
with a clean full rebuild. The stronger middle-chapter case exposed two
independent defects in the vendored experimental QPS builder:

1. Removed-only terms stayed in the vocabulary. The first replacement had
   identical external-ID search results but `5,006` terms versus `2,755` in a
   clean rebuild, wasting index memory and breaking exact representation
   parity. Builder finalization now compacts terms referenced by live documents
   after a removal.
2. Reinserting a removed middle document appended it to the end. Search scores
   and external IDs matched, but internal document IDs and index ordering did
   not. Reinserting the same external ID now reuses its original builder slot.

The final middle-chapter run passes exact search-hit, internal document-ID,
index-stat, and full fingerprint comparisons against a fresh rebuild. The
isolated regression test confirms a removed-only term cannot survive and the
replacement retains its document slot. Changes are confined to this
experiment's vendored QPS fork; the canonical Phoenix crate is untouched.

| Measure | Result |
| --- | ---: |
| Updated chapter / original index | 12 / 25 |
| Clean rebuild vs remove/insert representation | Exact match |
| Live terms / posting rows / positions | 4,995 / 12,629 / 58,100 |
| Clean edited rebuild | 8.838 ms |
| Remove + insert + full index finalize | 4.792 ms |
| Existing mutable-builder seed cost | 4.245 ms |
| Single-document delete + finalize / clean delete rebuild | 4.471 ms / 7.945 ms |
| Delete-builder seed cost | 4.212 ms |
| Parsed source/index persisted | No |

The update timing assumes the mutable builder's tokenized snapshot is already
resident; its seed cost is reported separately. It still finalizes the whole
posting index, and no total-refresh speedup is claimed. Memory cost of retaining
that builder and durable/multi-file updates are not qualified.

The final run also removes that middle chapter from the builder, confirms the
external ID is absent from targeted search, and matches a clean 24-chapter
rebuild exactly. Failure evidence is preserved: r1 found orphan terms, r3
first found middle-chapter mismatch, and r4 isolated internal ID ordering. The
r2 final-chapter pass and r5 middle-chapter replacement pass are retained as
intermediate checks. Final receipt: `receipts/forge-enoch-incremental-upsert-b07-r6.json`
· SHA-256
`4bdf6dcfa6b33cb50c37685b50379cc0de005663f5de6c60efc15dc35fd5e0a3`.
Prior r5 receipt SHA-256 `720cd03ac70cac307e1ab70511f984943f497831abe1283725052b2bfade11f6`.
Failure receipts: r1 `6f9408b93e14ec5d55def18072ae7f21337733082a911cd51914957f9355f926`;
r3 `966915e1ecc430d2efd425b9c48399bc9fab161011c1d647c044c7835d443ab0`;
r4 `ae9a2ca64c1371ec768904a1d5130cab9b80e664070fb95894ac83254a163447`.
Runner SHA-256
`fd259025dd13b6d7b742e490cd514b63fc26c45d9ed7cb95bf4a4a4b5efa2094`;
vendored builder SHA-256
`876c408bf495df74341fbc56e6fda3e3861104b577be49c13c8b735aac8ff067`;
release executable SHA-256
`0bb818da5966e03267039a12a1442aacfe7a7cc22551f188c848b2539071637d`.

## B08: current-lock sustained repeat (partial)

The frozen B08 pipeline was rebuilt after the graph dependency changed the
experiment lockfile. Its new executable produced exact B08 structure, QPS,
NER, and generation fingerprints across one warmup and three measured runs.
An external process sampler recorded working set every 250 ms. Source and all
derived representations stayed transient; receipts and logs contain only
metadata and benchmark status.

| Measure | Result |
| --- | ---: |
| Median measured generation | 101.415 s |
| Measured range | 101.322–102.931 s |
| Whole process wall time | 411.723 s |
| Peak working set | 1.175 GiB; 1,532 samples at 250 ms |
| Source reads / parsed payloads persisted | 1 / No |
| Exact frozen B08 fingerprints | Pass |

The earlier r2 repeat also matched fingerprints but used the old executable
while recording the new lockfile hash; it is preserved and superseded. The r3
run binds executable SHA-256
`adc811c62120af652556f15c2fbc2a0207e65a66906f5e7d53fac8d32f9438dc` to current
lock SHA-256
`586419406bb7722dfcada1981f3cf6e65bac0963d48fec92e8962945bfad6922`.
The r2 monitor also had a verifier typo (`deterministic` vs the receipt's
`deterministic_output`); its sidecar records that failure and does not claim a
peak. The r3 sampler writes its raw sample before parity checks.

B08 r3 receipt: `receipts/forge-enoch-forge-transient-b08-r3.json` · SHA-256
`7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645`.
Consolidated run and memory receipt: `receipts/forge-enoch-sustained-b08-audit-r3.json`
· SHA-256 `df7836b38c1746957185ca3dc1d54f6572f32dff27e063adc9d10921dae27032`.
Raw memory sample: `logs/forge-enoch-b08-r3-memory-sample.json` · SHA-256
`b6b2de571d4a151027b3f9d60a32c14867250a4a92a1ad665af16ae72ae11353`.
Runner source SHA-256 remains
`9af83eedf8bf0469d0f07623e707812248be8c979bf1b950ddc768ac174f12a6`.

This is a repeatability and short soak result for one 329 KB source, not
industrial throughput or long-term memory-stability qualification. At the time
of B08, actual NER payload reuse and GPU placement were unqualified. Later
follow-on probes establish CPU cache correctness and CUDA device placement, but
not repeated cache performance qualification or CUDA output parity; see the
2026-11-28 follow-on section at the end of this report.

Plan B05 remains partial (evidence-only graph compilation), plan B06 remains
partial (transient structural/QPS cache checks without durable refresh or NER /
graph reuse), and plan B07 remains partial (single-document remove/insert
parity passes, but final posting construction is whole-index and rename,
deletion, and multi-file paths remain open).

## B10: recovery and publication boundaries (synthetic fixtures)

B10 exercises the experiment's isolated generation publisher with 54 bytes of
synthetic product data per generation. At each simulated restart boundary it
checks that the old active generation remains readable until a complete,
hash-verified generation is explicitly published, then resumes without
rewriting valid artifacts. Each fixture directory was removed after its case.
The Enoch source was read once for SHA-256 binding only; its text and parsed
products were not persisted.

| Measure | Result |
| --- | ---: |
| Restart boundaries | 5 / 5 passed |
| Existing artifact reuse on resume | 5 |
| Completed manifest reuse | 1 |
| Atomic active-pointer publications | 4 |
| Temporary fixture directories left behind | 0 |

B10 tests Windows `MoveFileExW` replacement behavior and filesystem boundary
recovery. It does not simulate power loss during an OS write or qualify an
integrated Phoenix multi-index publisher.

Receipt: `receipts/forge-enoch-recovery-b10-r1.json` · SHA-256
`214b743eb631da64f2eb1cff3ec81cc3cc80de689c06b34ec8d624d13e4985c1`.
Runner SHA-256
`ee0ce9281f09e43d19395c610ef12ba7b8931bb7262d2146f340159670d161b7`;
release executable SHA-256
`2b2c8e69d47d66e1878cea027846cfbe5b16f3bad90bf99a95ce4ba07183d68b`.

## B11: bounded streaming pressure (synthetic control)

B11 reads Enoch once to bind the run to its source revision, then generates
unique deterministic BLAKE3 XOF blocks directly into two reusable 1 MiB worker
buffers. A bounded queue holds at most eight work IDs. The 33 GiB figure is
logical generated work, not a 33 GiB corpus file or a set of distinct natural
documents; no stress payload is written to disk.

| Measure | Result |
| --- | ---: |
| Logical generated and consumed | 33.00 GiB / 33,792 blocks |
| Workers / buffer / queue capacity | 2 / 1 MiB each / 8 |
| Queue full events / observed maximum | 33,299 / 8 |
| Elapsed / generated-work rate | 21.976 s / 1,538 MiB/s |
| Peak working set | 6,709,248 bytes |
| Parsed corpus or stress bytes persisted | No |

The first B11 r1 used the same repeated block and was cache-hot; it is preserved
but superseded as an invalid resource-pressure measure. The corrected r2 used
unique deterministic blocks but had the wrong receipt version label. The r3
receipt is the corrected, properly versioned record. These results qualify the
bounded synthetic stream and queue only, not parser, NER, GPU, QPS, or full-engine
resource scaling.

Receipt: `receipts/forge-enoch-pressure-b11-r3.json` · SHA-256
`bf1f80cfd31855232b53bc764c2137ad0700cc6c71338521758b0ee6f6260c03`.
Superseded receipts remain at `receipts/forge-enoch-pressure-b11-r1.json`
(`c8b49b4e9891039ef7cfd8fc33c2dc3e311ffa0443fa60d0d6ba2d0db946f8a8`) and
`receipts/forge-enoch-pressure-b11-r2.json`
(`093bcdc2d423b2fde745aa8714580ef61ddde7791fa66628d89e0d03834c0a07`).
Runner SHA-256
`90795d77c93efc52f1666d085e9b86f732625d93bcc4add785334cb9f23011f0`;
release executable SHA-256
`9057886c1e1c769d6ec6490996df2e2cfba1838122cecbbdb5d33a5ecde1cc50`.

No Bible or manuscript/story corpus has been opened. Parsed Enoch products remain
transient. The target directory remains on
`D:\phoenix-target-overgraph\forge-lane-a-20261127`.

After the B06 QPS cache and B07 builder fixes, `cargo fmt --check` passed, the
full workspace passed **155/155 tests**, and
`cargo clippy --workspace --all-targets --offline -j 1 -- -D warnings` completed
without warnings. The parsed-data file audit found no persisted parsed corpus.

## 2026-11-28 · FORGE-ENOCH follow-on qualification

The inference-optimization skill's transferable method is applied here as a
measurement loop: isolate one variable, alternate control and candidate,
preserve failures, check real process memory, and require output correctness
before accepting speed. Its autoregressive LLM token-rate ceilings do not
directly model GLiNER's windowed NER workload. Scope remains only
`THE COMPLETE Enoch.txt`; no Bible or story corpus was opened.

### Pool shape: keep 2 × 4

Three interleaved pairs compared two workers × four ONNX threads with four ×
two, holding total inference threads at eight. The 4 × 2 candidate lost all
three pairs. Median NER/end-to-end latency was 121.158/129.323 s versus
97.048/102.609 s for 2 × 4 (candidate/control ratios 0.801/0.793). Candidate
peak working set was 4.44–4.50 GiB versus 2.38–2.41 GiB. Keep 2 × 4.

Aggregate receipt: `receipts/forge-enoch-pool-shape-cbr-r1-result.json` ·
SHA-256 `126740f14b406d359eb1c354b3f08611cc5484d3ee32bda4debed10585c8cda1`.
The six individual trial receipts and start receipt remain beside it.

### F03 CPU cache: correctness passed; unchanged-refresh performance passed

The CPU-only R1 run exactly matched frozen B08 (4,427 mentions, 26 regions,
236 windows, fingerprint `e243fc22…91e1e`). An unchanged refresh hit all 26
regions and avoided all 236 windows in 0.752 ms. A one-region insertion
recomputed 2 windows and avoided 234; a deletion recomputed 3 and avoided 233.
Both edited generations matched clean full rebuilds exactly. A threshold
dependency change correctly invalidated all 26 regions and matched a clean
rebuild. The tested downstream byte and word offsets were rebased correctly.

The original one-run insertion and deletion measurements were 0.762 s versus
105.952 s and 1.429 s versus 103.449 s; the repeated edit benchmark below now
qualifies those paths. A separate six-pair alternating unchanged-refresh benchmark passed:
all six cached arms hit 26/26 regions, avoided all 236 windows, beat the paired
clean full NER pass, and matched both clean output and frozen B08 exactly.
Conventional medians computed from the raw six-sample vectors are 0.7435 ms
cached and 100.6904 s clean (135,427.5×); every pair won and the 3% gate
passed. This benchmark reuses one preloaded CPU model session and does not
measure parsing, graph convergence, startup, multi-file behavior, or durable
cache lifecycle. The cache, parsed data, mention surfaces, and synthetic
revisions were dropped before receipt write; only aggregate metadata was saved.

The original six-sample receipt uses the upper middle order statistic; a
metadata-only erratum reports the conventional averaged-middle median without
changing the outcome.

Engine receipt: `receipts/forge-enoch-f03-cpu-transient-cache-r1.json` ·
SHA-256 `8b2b8331b66d116129d26e0baeaea91f9723b69ca4224fdd65ac01699d3f14f7`.
Resource receipt: `receipts/forge-enoch-f03-cpu-cache-monitor-r1.json` ·
SHA-256 `887ddd3a5bbe3d0e243b9a218e16c48812557088df10db0f16bd8b172bdc04e3`.
It records 545.6 s wall time, 1,209 MiB peak working set, and at least 9,751 MiB
free physical memory. CPU R1 is the first F03 cache result that also matches
the frozen CPU B08 reference; the older CUDA cache result is only
within-runtime parity at a different 4,423-mention fingerprint and remains
preserved as a separate outcome.

Six-pair benchmark: `receipts/forge-enoch-f03-cpu-cache-hit-benchmark-r1.json` ·
SHA-256 `5534014e0e40fadb99b147a5a56d94f0c994f28c2b65a30f5aff95c47b6ef6e2`.
Monitor: `receipts/forge-enoch-f03-cpu-cache-hit-monitor-r1.json` · SHA-256
`6d99619533b529eac08a9fb335416771d7bd507e07a1ff947d5d1dac46e1dccf`.
Erratum: `receipts/forge-enoch-f03-cpu-cache-hit-benchmark-r1-erratum.json` ·
SHA-256 `e4f9989b4888ac39743e81fda9f936060652a4245d20b8d5c856d47b0639924c`.

### Repeated edit reuse: insertion and deletion both passed

A new R1 runner performed three alternating incremental-versus-clean pairs for
each one-region edit, always cloning the same warmed baseline cache. Insertion
recomputed 2/236 windows and avoided 234; its median was 0.812 s incremental
versus 103.319 s clean (127.26×), with all three candidate arms faster. Deletion
recomputed 3/236 and avoided 233; its median was 1.273 s versus 99.816 s
(78.38×), again winning all three pairs. Every candidate fingerprint matched
its paired clean rebuild, repeated candidate and clean fingerprints were
stable, and all cache/window coverage checks passed. This is repeated edit-path
qualification for the pinned CPU session; it still excludes parsing,
graph-generation cost, startup, multiple files, and durable cache behavior.

The run took 719.7 s wall time, peaked at 1,205 MiB working set, and retained
at least 8.39 GiB free physical memory. It wrote metadata only; source edits,
parsed regions, mention surfaces, model outputs, and caches were dropped. The
first launch attempt supplied the CPU-reference summary instead of the pinned
B08 receipt and stopped before inference; that preflight failure is preserved.

Engine receipt: `receipts/forge-enoch-f03-cpu-cache-edit-benchmark-r1.json` ·
SHA-256 `6bf1f58b833690e87c9f02e9ace9177e38aa0feb7d11a52e3db8374d4a7e8d5d`.
Monitor: `receipts/forge-enoch-f03-cpu-cache-edit-monitor-r1.json` · SHA-256
`60d9263b4697c92473ea988102b98bec5b711a7b079b83a24f8bcf88bfda17b2`.
Start: `receipts/forge-enoch-f03-cpu-cache-edit-monitor-r1-start.json` · SHA-256
`85f51c178aa3e5e910ce5311f2bd817acfec9bfc872a88fb2da4a3f3087b164a`.
Retained failed preflight: `receipts/forge-enoch-f03-cpu-cache-edit-preflight-r1-failure.json` · SHA-256
`218f22b62db7ee33a8ac01139ffe6066bef788ae4538f83cf2311f58c29bc84d`.
The runner source, controller, and release executable hashes are respectively
`a13ef1f5651f42e0c48cd487720670a44bd8a817c2afa6188c47921b7853fcdf`,
`974fa3ba3002eebfe1fbda1988128453328762da4022c31fceb1e2201c14ae54`, and
`ca28c4ae2dff9e5e83cb269448814938b43bc7d7bdf943c52cec877f4da394bc`.

### F01/F02/F04–F06 boundaries

The strict CUDA trial reports an 11.93× diagnostic timing ratio versus its
same-build CPU arm, but two mention identities differed in each direction and
neither arm matched frozen B08. It is not an accepted speed win. The one-pass
window-batch scout also had output-identity drift at batch sizes 2, 4, and 8;
its timings cannot rank candidates. Diagnose those mismatches before new broad
timing campaigns.

The F04–F06 R4 integration probe passed its evidence-only mechanics: exact
B08 NER, 5,656 atoms, 7,948 bundles, 37,947 evidence anchors, 3,126 weak
same-surface projections, zero invariant failures, and five identical graph
trial fingerprints. It emitted zero semantic facts, roles, or semantic
relationships by design. This is not semantic-quality qualification.

The directly observed 2026-11-28 host was an AMD Ryzen 7 5800X3D with 8
physical / 16 logical processors and 32 GiB memory under Balanced power. Do
not attach this machine identity to earlier receipts that did not record it.
The consolidated metadata-only index is
`FORGE_ENOCH_FOLLOW_ON_LEDGER_R3.json`; no parsed Enoch output is included.

Next, measure full parse-to-generation latency with and without transient NER
reuse on Complete Enoch only. Then diagnose CUDA and batch output drift as
separate correctness work. Do not escalate the source corpus until this flight
closes.

## Applying the inference-optimization skill

The linked skill is written for local LLM serving. Phoenix Forge instead runs
finite GLiNER inference over one fixed source, so its server-specific controls
(token throughput, KV sizing, speculative decoding, and decode graphs) do not
transfer. Its experimental discipline does: freeze inputs, profile the
dominant stage, alter one factor, interleave candidate/control runs, gate on
exact outputs and resource limits, preserve failures, and repeat before
accepting a speed claim. See
`INFERENCE_OPTIMISATION_SKILL_ADAPTATION.md` for the measurement translation.

### F01 mismatch diagnosis: prepared, GPU-busy deferral

The former CUDA timing remains rejected because CPU/CUDA identities diverged.
The new metadata-only comparator separates same-span label disagreement,
overlapping/boundary-shifted spans, and non-overlapping spans without retaining
mention text or raw coordinates. Its immutable runner is
`artifacts/forge-enoch-f01-gpu-mismatch-diagnostic-r1.exe` (SHA-256
`6c731b57069a37755283fa21663431876a210e0ba36ba58188d2c46eb0c74816`). The
guarded launch script verifies the source, B08 reference, model runtime and
provider hashes, then requires three GPU samples at or below 5% utilization
and at least 2 GiB free system memory before inference.

Attempt R1 did not start inference: three samples were 24–25% GPU utilization,
5,592–5,603 MiB GPU memory, and 104.51–104.76 W; free system memory was about
8.3 GiB. The runner correctly wrote `DEFERRED_GPU_BUSY`, with no parsed source,
model output, raw logs, or diagnostic inference receipt. Start and resource
receipts are `receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r1-start.json`
and `receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r1-resource.json`.
Retry with a fresh run ID after the GPU is quiet; never stop the foreground
workload to manufacture a benchmark window.

Guarded attempt R2 repeated the readiness check and also deferred without
inference: GPU utilization was 23%, 40%, and 23%, with 5,555–5,632 MiB used;
free system memory was 8.28 GiB. Its controller explicitly recorded
`preflight_device_not_idle: true`. Receipts:
`receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r2-start.json` and
`receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r2-resource.json`.

The mismatch classifier passed all 10 focused Rust tests and
`cargo clippy --all-targets -- -D warnings`. The pinned release was built at
`D:\phoenix-target-overgraph\forge-enoch-f01-gpu-runtime-20261128\release\forge-enoch-f01-gpu.exe`
and copied to the immutable C-workspace artifact above; both SHA-256 values are
`6c731b57069a37755283fa21663431876a210e0ba36ba58188d2c46eb0c74816`.

Controller R3 failed during a progress-message calculation before inference;
the failure is preserved in
`receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r3-controller-failure.json`.
Controller R4 fixed the progress scan and bounded wait, then reached strict
CUDA session initialization but failed because its child `PATH` omitted the
staged CUDA 13 libraries (`cublasLt64_13.dll` was not found). The exact failure
and resources remain in the R4 engine and resource receipts. No machine-wide
PATH or package installation was changed.

Controller R5 adds the staged CUDA 13 and cuDNN 9 directories to only the
diagnostic child process, hashes all 20 runtime DLLs before and after the run,
and binds the controller, runner, source, and B08 reference. It waited until
the final three 5-second preflight samples were at the 5% GPU threshold, then
completed strict CPU/CUDA inference successfully. Runtime DLL hashes were
unchanged. Receipts:

- `receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5-controller-binding.json`
- `receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5-start.json`
- `receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5.json`
- `receipts/forge-enoch-f01-gpu-mismatch-diagnostic-r5-resource.json`

**Result: `DIAGNOSTIC_COMPLETE`, exact parity failed.** CPU and CUDA each
returned 4,423 mentions; 4,421 identities matched, with two CPU-only and two
CUDA-only identities and one shared-coordinate label-set disagreement. The
unmatched spans had no overlap. Both outputs differ from frozen B08 (4,427
mentions), so CPU remains the exact reference and CUDA is not qualified. The
diagnostic used zero warmups and one trial; its 95.200 s CPU and 8.988 s CUDA
measurements are diagnostic timings only. The system-wide GPU utilization
reached 57% during inference and cannot be attributed to the runner; no speed
claim is accepted. Strict CUDA provider execution succeeded, but this receipt
does not establish per-operator placement or semantic quality.

The r5 engine receipt is metadata-only: source text, parsed products, mention
surfaces, raw outputs, temporary indexes, and logs were not retained. CUDA
and cuDNN DLL pins are recorded in the start/resource receipts and match before
and after execution. The mismatch diagnostic is now closed with a concrete
correctness result; CUDA parity, F02 batch parity, full parse-to-generation
latency, adaptive inference, and semantic convergence remain open work.

The next research pass is scoped in
`NEXT_RESEARCH_PASS.md`: adaptive inference, dependency-aware incremental
compilation, heterogeneous CPU/GPU selection after output qualification, and
eventual KESTREL contextual sharing. It keeps this run Enoch-only and does not
authorize any corpus expansion or production promotion.
