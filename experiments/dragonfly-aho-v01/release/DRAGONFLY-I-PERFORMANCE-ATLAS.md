# DRAGONFLY-I-PERFORMANCE-ATLAS

Campaign: dragonfly-aho-v01 · Terminal measurements of the shipping configuration, 2026-12-06.
Host: AMD Ryzen 7 5800X3D (8 cores, 16 logical), 31.9 GiB RAM, Windows 11 Pro 10.0.26300, `x86_64-pc-windows-msvc`, rustc 1.96.0.
All timings are release builds. Each measurement ran in its own process; the sustained run and the concurrency run were the only long runs. Ratios are against Daachorse 0.4.1 unless stated.

This atlas gathers the measurements. The frozen targets and their pass conditions are in
`contracts/DRAGONFLY-OPERATING-ENVELOPE-V01.md` §3; the verdicts are in `DRAGONFLY-I-GATE-MATRIX.json`. A result that misses a
target is reported as a miss. Every number below is copied from the named receipt; where a median is taken over runs, the
range is given beside it.

## 1. Construction at 200,000 surfaces (T-BUILD, T-MEM)

Source: `benchmarks/DA06-SHIPPING-KERNEL-200000-V01.json`. Alex-shaped synthetic lexical family, seed 20261206, median of five builds.

| Engine | Median build | Single build | Retained bytes | Peak heap above baseline | Allocation calls |
|---|---:|---:|---:|---:|---:|
| `dragonfly-aho` 0.1.0 (R2) | **0.663 s** | 0.786 s | **31,593,254** | 177,099,050 | 1,097,364 |
| Daachorse 0.4.1, leftmost-longest | 0.913 s | 0.878 s | 16,784,904 | 210,925,544 | 1,085,286 |

- T-BUILD (≤ 2.0 s): **PASS**, 0.663 s.
- T-MEM (retained ≤ 2.0× Daachorse): **PASS**, 1.882×. The margin is small (about 6%). The kernel reports 1,259,259 states, 1,259,258 transitions and 200,000 outputs.
- On this host the kernel builds faster than Daachorse 0.4.1 and retains about 1.9 times the memory.

## 2. Scanning at 25,000 patterns (T-SCAN, T-ALLOC)

Source: `benchmarks/DA06-SHIPPING-KERNEL-25000-V01.json`. Text 8 MiB, median of seven scans. Each scan agrees with Daachorse by match count and digest (`all_engines_agree: true`).

| Workload | Mode | Kernel median | Daachorse median | Ratio | Matches |
|---|---|---:|---:|---:|---:|
| W0 ordinary lexical | leftmost-longest | 0.1720 s | 0.1046 s | **1.645×** (T-SCAN pass) | 2,169,691 |
| W2 dense output | leftmost-longest | 0.2882 s | 0.0928 s | **3.105×** (T-SCAN miss; accepted as a scoped limitation) | 1,430,792 |
| W0 ordinary lexical | overlapping | 0.2344 s | 0.1359 s (Daachorse `Standard`) | 1.72× (not gated) | 4,675,865 |
| W2 dense output | overlapping | 0.3371 s | 0.1591 s (Daachorse `Standard`) | 2.12× (not gated) | 6,335,857 |

- T-SCAN (W0 and W2, leftmost-longest, ≤ 2.0×): **PARTIAL**. W0 passes, W2 misses. The owner accepted the W2 miss as a scoped limitation. It is not relabelled PASS.
- T-ALLOC (0 allocations per steady-state W0 leftmost scan, counting allocator): **PASS**, 0 calls.

### 2.1 Earlier kernel receipts at 25,000 (DA-03, same scan path)

Source: `benchmarks/DA03-PROD-KERNEL-25000-V01.json`, median of seven, ratios computed from the receipt's scan medians.

| Workload | Leftmost ratio | Overlapping ratio |
|---|---:|---:|
| W0 ordinary lexical | 1.70 | 1.74 |
| W1 sparse irrelevant | 0.38 | 0.57 |
| W2 dense output | 2.75 | 2.18 |
| W3 shared prefix | 1.02 | 1.17 |
| W4 multilingual | 1.95 | 2.11 |
| W5 adversarial repeats | 5.46 | 2.24 |

W1 to W5 were not re-measured in DA-06. The DA-06 shipping run covers W0 and W2 only, which are the T-SCAN workloads.

The scan path of `dragonfly-aho` has not changed since DA-03. The kernel source changes after that commit are in `verify_structure` only (`git diff cf578374 HEAD -- rust/dragonfly/crates/dragonfly-aho/src/lib.rs`). The W2 leftmost ratio is 2.64 in the DA-03 ledger, 2.75 in the DA-03 receipt and 3.10 in the DA-06 run. The spread is run-to-run variance on this host. It is not explained further, and it does not change the disposition.

## 3. Publication lifecycle at 200,000 surfaces (T-LIFE)

Source: `benchmarks/DA06-LIFECYCLE-200000-V01.json`. Capture, compile and publish timed separately; total is the sum. Median of five repetitions.

| Stage | Initial publication | Renewal (recognition change) |
|---|---:|---:|
| Capture (`LexiconStore::snapshot`) | 0.000145 s | 0.000100 s |
| Compile (`Generation::build` / `build_reusing`) | 0.910 s | 0.999 s |
| Publish (`Publisher::publish`) | 0.109 s | 0.105 s |
| **Total, median of five** | **1.020 s** | **1.104 s** |
| Total, maximum of five | 1.099 s | 1.123 s |

- T-LIFE (≤ 2.0 s): **PASS** for both paths, with about 1.8× margin on the median renewal.
- Bulk load of the 200,000 surfaces (untimed for T-LIFE): 18.43 s.
- After the renewals, a store at the consumer key limit refused a 200,001st key with `KeyLimit { keys: 200001, max: 200000 }` (typed refusal, observed once in the lifecycle harness).

## 4. Mutation, renewal and reuse at 200,000 surfaces

Sources: `receipts/DA06-ACCOUNTING-200K-V01.json` (four post-change runs; each run's median over nine renewal rounds), `receipts/DRAGONFLY-RECOGNITION-REUSE-RECEIPTS-V01.json` (DA-05).

| Operation | Median of four post-change runs | Range across runs | Note |
|---|---:|---:|---|
| Recognition-relevant upsert (copy-on-write catalog) | 501 ms | 429 to 561 ms | Owner decision D-02. DA-05 measured 518 ms. |
| Metadata-only upsert | 459 ms | 441 to 484 ms | Owner decision text gives 640 ms; not reproduced (R-DA06-MET-01). |
| Renewal build (recognition change, reuse-aware) | 890 ms | 722 to 964 ms | Full automaton recompilation. DA-05 measured 866 ms. |
| Renewal publication with full validation | 106 ms | 92 to 113 ms | Includes digest and structure verification. |
| Digest share of renewal build (ratio of medians) | 4.59% | 4.44 to 4.92% | Per-round maximum 5.53% (run 4). Pre-change runs gave 5.05% and 5.06%. Reading open: R-DA04-03. |
| Unchanged snapshot, metadata-only fast path | 0.0001 ms | — | No compilation and no digest on the fast path. |
| Redundant publication and cancelling pair (DA-05) | 0.0013 ms and 0.0005 ms | — | Against an 866 ms build. No digest computed on the fast path. |

The digest share is computed as the digest time over the renewal build time, with digest staging in 64 KiB blocks (post-change) and collected vectors (pre-change). The block-staged runs are the authoritative set.

## 5. Memory accounting at 200,000 surfaces

Source: `receipts/DA06-ACCOUNTING-200K-V01.json` (four post-change runs; the figures are identical across runs), `reports/DA06-ACCOUNTING-V01.md`.

| Component | Bytes |
|---|---:|
| Automaton, measured (kernel reports 21,686,180 retained) | 21,686,028 |
| Inventory | 125,200,030 |
| Surface records (transient, during build) | 50,217,118 |
| Construction peak above compile start | 108,898,112 |
| First generation (inventory and automaton) | 146,886,058 |
| Renewal candidate retained | 146,886,493 |
| Serving plus candidate during renewal (coexisting) | 293,772,551 |
| Publication peak above live (post-change; pre-change 25,753,139) | 22,121,880 |

The accounting family is the Chrysalis-side inventory at 200,000 surfaces. It is not the lexical family of section 1, so the automaton sizes differ: 866,089 states and 21.7 MB here, against 1,259,259 states and 31.6 MB in section 1. The two sets of figures are not interchangeable.

**Process working set, accounting runs (four post-change runs):** 4.9 MiB at start; 668 to 672 MiB after the bulk load; 733 to 735 MiB after the kernel build; 1,696 to 1,704 MiB after the renewals. The last figure is above 1.5 GiB. The envelope target (section 2 of the operating envelope) is a construction-memory target, and this working-set figure includes the store's load residue. The two readings are open for the owner (R-DA06-MEM-01).

## 6. Concurrency and sustained operation

| Run | Duration | Readers | Result | Source |
|---|---:|---:|---|---|
| Concurrency | 60.03 s | 8 | Test passed (no panic). 1,173,269 mutations; 156,111 publisher rounds, 23,937 published; 5,631,958 reader scans, each cross-checked twice; final revision 937,876. | `receipts/DA06-CONCURRENCY-60S-V01.log.txt` (exit 0) |
| Sustained (900 s sampling budget; 1,132 s wall time) | 1,132.1 s | 8 | All verdicts pass; see section 6.1 | `receipts/DA06-SUSTAINED-200000-V01.json` |

The superseded pre-stream attempt is kept as `receipts/DA06-CONCURRENCY-60S-ATTEMPT-01-PRE-STREAM-SUPERSEDED.log.txt`.

### 6.1 Sustained operation

Source: `receipts/DA06-SUSTAINED-200000-V01.json` (schema `dragonfly-da06-sustained-operation/v01`), harness `chrysalis-harness/src/bin/da06_sustained.rs`, exit 0.
Configuration: 200,000 surfaces, 8 reader threads, 1 writer thread, 1 publisher thread. The writer's mutation mix is 60% replacement, 20% redundant, 10% cancelling pair and 10% remove-and-restore, with 2 ms pacing. The sampling budget was 900 s (90 samples at 10 s). The measured wall time was 1,132.1 s; the difference is the per-sample capture and status work, the settling publication and the from-scratch comparison. The bulk load of 18.2 s is untimed.

| Measure | Result | Bound | Verdict |
|---|---:|---:|---|
| Panics (readers, writer, publisher) | 0 | 0 | pass |
| Stalled windows (no scans, mutations or rounds in a 10 s window) | 0 | 0 | pass |
| Live generations, maximum | 2 | ≤ 10 (readers + 2) | pass |
| Heap growth, median of last third ÷ middle third | 0.994 | ≤ 1.10 | pass |
| Private memory growth, same ratio | 1.001 | ≤ 1.10 | pass |
| Working-set growth, same ratio | 0.997 | ≤ 1.10 | pass |
| Final currency | `Current` | `Current` | pass |
| Final served generation equals the from-scratch derivation (inventory digest, bundle digest, scans) | true | true | pass |

Counts and ranges over the run:

- Reader scans: 726,821 across eight readers (89,491 to 91,830 each). Reader checks: 173 (each reader checks every 4,096th scan; see below). Matches counted: 2,904,521,084.
- Mutations: 545, of which 446 changed the lexical state and 99 were redundant. Surfaces refused at admission: 0.
- Publications: 249 during the run, plus the settling publication (publication 250). Publisher rounds: 1,747. Redundant candidates: 1,499.
- Independent verifications: 9 (every 25th publication). Each recomputes the served inventory and bundle digests, and compares the served scan with a fresh compile of the same inventory.
- Working set: 877 to 1,652 MiB (0.86 to 1.61 GiB). Private memory: 896 to 1,730 MiB. Live heap: 588 to 1,325 MiB.
- Currency observed across the 90 samples: `RecognitionStale` in 89 samples and `Current` in 1. The publisher is the limit: a recognition-relevant publication at 200,000 surfaces takes about one second, and the writer produces mutations faster than the publisher can publish them. Each reader scan ran against a generation that the publisher had published and that the reader held. The reader checks below test each held generation against its recorded digests.

What each reader check asserts: the held generation's publication id never goes backwards; its lexical revision, inventory digest and bundle digest match the record the publisher stored at publication; every match names a surface in that generation; and a repeated scan of the same held generation returns the same matches.

**Result:** every sustained-operation verdict is `pass`. The release has not been shown to tolerate any load above the one measured: this run is one configuration on one host.

## 7. Where Daachorse remains superior

- Leftmost-longest scanning of ordinary lexical text (W0, 1.645×) and dense output (W2, 3.105×) at 25,000.
- Leftmost-longest scanning of adversarial repeats (W5, 5.46×) at 25,000, measured in DA-03. This workload is not a frozen T-SCAN workload, so it is not gated.
- Leftmost-longest scanning of multilingual text (W4, 1.95×) at 25,000, measured in DA-03.
- Overlapping scanning of W0 and W2 (1.72× and 2.12× against Daachorse `Standard`).
- Daachorse 5.1.0 is faster than R2 on several leftmost workloads (N-13 in the negative data ledger). At 200,000, its leftmost time on W0 is 0.1783 s against R2's 0.4285 s, and it is faster on W1, W2 and W4. At 25,000 it is faster on W1 and W5.

## 8. Where Dragonfly demonstrates advantage

- Construction time at 200,000 surfaces on this host: 0.66 s against 0.91 s (Daachorse 0.4.1, median of five).
- Lifecycle of a generation at consumer size: capture, compile and publish in about one second, and a no-change or metadata-only path that costs well under a millisecond.
- Zero allocations per steady-state leftmost scan on W0, measured by a counting allocator.
- Coherence across publication: readers hold immutable generations, and the integrated consumer and the 60-second run check each generation against its recorded digests.

These advantages are specific to this release, this host and these workloads. They are not claims of universal superiority (directive §64).
