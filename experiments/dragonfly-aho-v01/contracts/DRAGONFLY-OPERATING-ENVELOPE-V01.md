# DRAGONFLY-OPERATING-ENVELOPE-V01

Phase: DA-00 · Status: **frozen before authoritative measurement** (2026-12-06). Targets in section 3 may not be lowered to obtain a passing disposition (directive §68). If a target is later shown to be wrong, the correction is recorded as a new dated revision, and the original value stays in the record.

Host: AMD Ryzen 7 5800X3D (8 cores, 16 logical), 31.9 GiB RAM, Windows 11 Pro, `x86_64-pc-windows-msvc`, rustc 1.96.0. Free space at planning: C: 153 GiB, D: 304 GiB.

## 1. Consumer requirements (what is known)

Alex has no declared maximum pattern length or inventory size. The envelope below is therefore **provisional** and derives from the Chrysalis qualified envelope, which is the only measured consumer envelope in this repository (`experiments/chrysalis-first-flight-v01/CHRYSALIS-PRODUCTION-CONTRACT.md` §2).

| Responsibility | Dragonfly I envelope | Basis |
|---|---|---|
| Unique admitted patterns | 200,000 | directive §16 planning value; Chrysalis qualified 200,000 |
| Pattern length | 256 bytes | Chrysalis max key length 256; Alex is unbounded (H-2 in the contract), so this is a known compatibility gap |
| Pattern alphabet | arbitrary bytes at the kernel; canonical alphabet at the adapter (contract §3) | directive §16 |
| Input representation | arbitrary bytes (kernel); UTF-8 through canonicalization (adapter) | directive §16 |
| Surface identifiers | `u32` stable identifiers, supplied by the caller | directive §15 |
| Scan concurrency | immutable shared automaton, any number of readers | directive §16 |
| Mutation ownership | serialized generation management | directive §16; Chrysalis D-2 |
| Activation | rebuild from trusted logical pattern records (no serialized automaton in DA-00) | directive §61 permits this |
| Toolchain / platform | Rust 1.96.0; Windows x86-64 MSVC | directive §16 |

## 2. Independent limits

Every limit is checked at build or admission and returns a typed error. A limit on dictionary cardinality alone does not bound the automaton, so state, transition and output limits are separate.

| Limit | Value | Reasoning |
|---|---|---|
| `max_patterns` | 200,000 | envelope |
| `max_pattern_bytes` (per pattern) | 256 | envelope |
| `max_total_pattern_bytes` | 64 MiB (67,108,864) | 200,000 × 256 = 51.2 MB, rounded up |
| `max_states` | 2^26 (67,108,864) | trie states ≤ total pattern bytes + 1; index fits `u32` with margin |
| `max_transitions` | `max_states` | a trie has states − 1 edges; checked separately for the sparse table |
| `max_outputs` | `max_patterns` | at most one output per state |
| `max_input_bytes` (per scan) | 1 GiB (2^30) | offsets fit `u32` with checked arithmetic |
| Construction memory | observed peak ≤ 1.5 GiB at 200,000 patterns | target, see section 3 |
| Retained generations | 2 published (current and previous while readers hold it), plus 1 building | directive §16 concurrent retained generations |
| Matches per scan | caller-supplied budget; default unbounded but reported explicitly | directive §26; never silent truncation |

## 3. Frozen acceptance targets

Each target carries an identifier, the measurement that tests it, and the pass condition. "Host" means the host in the header.

| ID | Requirement | Measurement | Pass condition |
|---|---|---|---|
| T-COR | Correctness | oracle (DA-01) and Daachorse 0.4.1 on all fixtures plus ≥ 10,000 seeded random inventories, leftmost-longest and overlapping | 0 mismatches |
| T-ORD | Ordering and identifiers | stream order, stable identifiers, source spans | 0 mismatches |
| T-BUILD | Construction | 200,000 Alex-shaped synthetic surfaces, release build, median of 5 | ≤ 2.0 s |
| T-MEM | Retained memory | explicit accounting of allocated capacities for the selected representation vs Daachorse 0.4.1 on the same set | ≤ 2.0 × Daachorse 0.4.1 |
| T-SCAN | Scan speed | matched semantics (leftmost-longest, non-overlapping), W0 and W2 at 25,000 patterns, median of 7 | ≤ 2.0 × Daachorse 0.4.1 time |
| T-ALLOC | Scan allocation | counting global allocator, steady-state scan of W0 | 0 allocations per scan |
| T-REF | Resource refusal | one test per limit in section 2 | the specific typed error, every time |
| T-CONC | Concurrency | 8 reader threads and 1 publisher, 60 s, cross-checked by generation digest | 0 panics, 0 inconsistent reads |
| T-REUSE | Reuse | redundant and cancelled mutations, then digest verification cost at 200,000 | 0 recompilations for no-change batches; digest ≤ 5% of build |
| T-LIFE | Publication | capture → compile → publish at 200,000 | ≤ 2.0 s (same bound as Chrysalis D-4) |
| T-CONSUMER | Consumer | the standalone example and the Chrysalis-integrated example | output equal to the expected transcript |

**Competitive comparison.** Daachorse 0.4.1 is the pinned Alex engine and the primary reference. Daachorse 5.1.0 is an additional reference. Dragonfly does not need to beat either engine on every workload (directive §35). The targets above are the criteria. A miss on T-MEM or T-SCAN is a recorded result, not a hidden one. It gives PARTIAL or SCOPED dispositions, not a silent pass.

## 4. Workload families

Following directive §51: W0 ordinary lexical recognition, W1 sparse matches in irrelevant input, W2 dense recognition output, W3 shared prefixes and suffix inheritance, W4 multilingual UTF-8 and mixed bytes, W5 adversarial repeated characters, W6 lexical growth and renewal, W7 redundancy and cancellation, W8 publication with concurrent readers. Scales 1,000, 25,000 and 200,000 patterns. Selective: not every treatment runs at every scale.

## 5. Budgets (planning, from directive §54)

Seconds to minutes for development checks; minutes for targeted verification; up to 45 minutes for authoritative comparisons; a 15-minute sustained test; about two hours total active qualification. These are planning budgets. The execution manifest (`../DRAGONFLY-EXECUTION-MANIFEST-V01.json`) states the operational ceilings.

## 6. Change control for this envelope

Changes after the date above are dated revisions in this file. Each revision lists the reason and the target affected.
