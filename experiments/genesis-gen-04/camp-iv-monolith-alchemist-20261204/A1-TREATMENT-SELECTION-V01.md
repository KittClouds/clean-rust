# A1 Treatment Selection — frozen before native candidate timing

Selection timestamp: 2026-12-04. Classification: developmental. Basis: offline exact-pattern atlas only; no native candidate timing has been inspected.

## Population integrity

The verified sidecar contains 5,978,134 ordered records: 83,280 term descriptors plus 5,894,854 logical posting records. The latter count equals the impact population; the former is term-level metadata, not an additional impact value. The original 32-bit numerical payload is therefore 23,579,416 B.

The descriptor/posting arithmetic is exact. The independent sidecar source-hash discrepancy is recorded in `ALCHEMIST-PREFLIGHT-V01.md`; this selection relies on the file SHA, record SHA, and exact decoded record content, while native execution must re-establish the generated source identity.

## Offline frontier

| Exact representation model | Impact/codebook bytes | Illustrative per-term metadata | Modeled total | Interpretation |
|---|---:|---:|---:|---|
| Raw P2 f32 values | 23,579,416 | already within 8-byte posting | 23,579,416 | incumbent numerical payload |
| Channel-global dictionary, packed IDs | 9,342,931 | small fixed channel table | 9,342,931 | 13-bit lexical IDs; fixed widths for other channels |
| Channel-global dictionary, aligned IDs | 11,412,927 | small fixed channel table | 11,412,927 | 16-bit lexical IDs; byte-aligned smaller channels |
| Independent per-term dictionaries | 2,283,718 | 999,360 | 3,283,078 | exact local patterns, but repeated dictionary values |
| Global codebook plus term-local palettes/codes | 1,985,979 | 999,360 | 2,985,339 | two-stage local-code → palette → global exact bits |

The JSON atlas records exact codebook, palette and code-stream sums; the table recharges metadata at 12 bytes per term. Per-term metadata assumes a conservative 12-byte descriptor (code bit offset, palette bit offset, palette length, local code width, flags). A later implementation must measure allocator capacities and all padding. Models are not measured native memory.

## Selected treatment

Implement one family: **A1-P, hierarchical exact palettes**. Each nonempty channel has one sorted global dictionary of original `u32` IEEE-754 patterns. Each term has a compact palette of identifiers into that channel dictionary and a packed stream of local palette IDs. Constant terms use a zero-width posting-code stream and one palette entry. Empty terms remain empty. Decoding performs bounded direct bit extraction; no prior posting decode is required.

Selection rule, frozen: implement A1-P if its complete model remains at least 20% smaller than the best A1-G packed model after charging 12 bytes per term and channel dictionaries. Do not use measured timing or a native candidate result to change the selection. If actual costs later violate the rule, report the candidate as an economic miss; do not switch codecs post hoc. A1-G packed and aligned remain modeled comparators, not additional native treatment arms.

## Deferred families

A1-T independent per-term dictionaries duplicate exact values and model larger than the shared-palette design. A1-B block dictionaries are not selected because the 128-posting estimate is larger than A1-P and adds restart/directory work. XOR, run-length and bit-pattern frame-of-reference remain atlas observations only: no result yet justifies their decoder complexity or random-access costs. Raw remains the exact fallback and boundary comparator.

## Acceptance direction

Candidate consideration requires bit-exact codec and native parity, a measured complete-retained-memory improvement, bounded random/ordered access costs, and transparent construction/workspace accounting. A modeled byte win alone is not a scientific gain.
