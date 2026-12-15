# CASTING-ENGINEERING-CLOSEOUT-V01

Directive `GENESIS-FOUNDRY-I-CASTING-V01` · Attempt `genesis-foundry-i-casting-20261205-v01` · Date 2026-12-05

## 1. Terminal disposition

**Primary disposition: `CASTING_PARTIAL`.**

The binary owned persistence candidate (C1) is established for the tested populations: S01 and LONGPROSE with full independent verification and dense golden exactness, and SCALE100K with measured persistence and activation. The reproduction from the release copy matched byte for byte. Several required responsibilities remain incomplete, so the broader label is not used:

- **C-G4 (independent representation verification) is partial.** SCALE100K was verified only in comparison-only mode. The full-validation decoder timed out at 901 s, and two comparison runs failed with empty logs.
- **C-G5 (bounded admission and integrity) is partial.** Scale-level negative controls, decoded-allocation refusal at scale and writer fault injection were not executed.
- **C-G0 (protected inheritance) is partial.** The expected candidate delta identity `2e32d069…` was not found in the predecessor files.

Under directive §20, `CASTING_BINARY_OWNED_CANDIDATE` means exact binary owned persistence established with required validation. The required validation at scale is not complete, so that label would overstate the evidence. My earlier working plan leaned toward the candidate label if the release reproduction matched. The reproduction did match, but that was a necessary condition, not a sufficient one. This closeout therefore departs from the leaning and records `CASTING_PARTIAL`. The directive's §16.1 requirement for established correctness and integrity responsibilities is not yet met at scale.

`CASTING_V1_RETAINED` is not selected. The binary candidate met its correctness requirements on the tested populations and reduced both persisted bytes and complete activation cost. GNRF v1 nonetheless remains the canonical production format (§16.3).

### Supplementary statuses

| Dimension | Status |
|---|---|
| Binary owned persistence (C1), S01 and LONGPROSE | Established: full independent verification; dense golden 7,120 / 0 |
| Binary owned persistence (C1), SCALE100K | Persistence and activation measured; verification comparison-only |
| Dense (v2 owned) | Qualified for the golden suite |
| Slipstream W256, W2048, W16384 (v2 reopen) | Qualified for the golden suite, scoped |
| A1-P | Affected-path regression only. Not golden-qualified. |
| W1-E | Inherited. Not newly qualified. |
| V3, competitive, exhaustive | Unsupported. Refused explicitly. |
| Bounded staging (C2) | Not established. Not retained. The stable owned-byte path is the retained activation path. |
| Scale: SCALE100K | Measured |
| Scale: SCALE1M | Not executed (C-07, C-G11). |
| Query latency | No established direction |
| Cold-storage activation | Not measured |
| Release reproducibility | Reproduced in the tested environment |
| Canonical production format | GNRF v1 (unchanged) |

### What would upgrade the disposition to `CASTING_BINARY_OWNED_CANDIDATE`

1. Complete full independent validation at SCALE100K, with the negative controls run at scale, in a successor run that can finish inside the supervised envelope.
2. Explain or eliminate the r2 and r3 failures. Their logs are empty, so this needs the verifier re-run with logging.
3. Establish the candidate delta identity, or supply a justified replacement receipt agreed by the owner.
4. Repair R-01 (`capabilities()` version) and R-02 (the flaky parallel test) in a successor.
5. Add writer fault injection and atomic publication (R-05).

## 2. Gate table

The directive defines the gates twice: §10 gives C-G0 to C-G9 (with C-G9 as conditional larger-population), and §16 gives C-G0 to C-G11 as the acceptance gates. This table uses §16. The two definitions disagree on the meaning of C-G9. That disagreement is recorded here and not resolved.

| Gate | Requirement (§16) | Status | Basis | Open items |
|---|---|---|---|---|
| C-G0 | Protected inheritance | **PARTIAL** | Predecessor release manifest `7cb07ee4…` and Cargo.lock `1ea7a9a6…` match. Parent snapshot 48 files, 0 mismatches. 13 frozen modules unmodified by this attempt; 10 of 13 match the original G0 freeze, 13 of 13 match the parent candidate. Expected candidate delta `2e32d069…` not found. | R-11, R-12, R-13 |
| C-G1 | Persistent field census | **PASS (scoped)** | Field census and byte anatomy reconcile the SCALE100K artifact exactly (282,103,911 bytes). | R-19: empty morph, stem and compound channels |
| C-G2 | Versioned binary format | **PASS with deviation** | GNRF0002 specification with explicit identities, capabilities and canonical rules | R-25: two sections, not twelve. R-26: two deliverables are spec sections. |
| C-G3 | Exact logical equivalence | **PASS** | Canonical metadata and state equal for S01 and LONGPROSE (full) and SCALE100K (comparison-only) | Scale verification mode (R-03) |
| C-G4 | Independent representation verification | **PARTIAL** | Full for S01 and LONGPROSE, with 23 controls each. SCALE100K comparison-only. | R-03 |
| C-G5 | Bounded admission and integrity | **PARTIAL** | Admission limits and structural checks implemented and tested on small populations. Native rehash cases pass. | R-04, R-05 (gaps G-1 to G-4) |
| C-G6 | Dense native compiled-reopen exactness | **PASS** (dense scope) | Dense v2 golden 7,120 / 0, reproduced from the release copy. Native default 61 of 61. | R-02 (parallel flake) |
| C-G7 | Matched economic evaluation | **PASS** (scoped) | Matched protocol across three populations and two runs. Atlas erratum E-1 corrects the memory claim. | R-07, R-08, R-09, R-10 |
| C-G8 | Developmental release reproducibility | **PASS** (tested environment) | Release copy rebuilt with a fresh target. Five artifacts byte-identical. Golden 7,120 / 0. | Single environment. R-23. |
| C-G9 | Slipstream profile inheritance (§16), where claimed | **PASS** (scoped) | Dense, W256, W2048, W16384 golden through v2. Only this set is claimed. | A1-P not claimed beyond affected path (R-18) |
| C-G10 | Bounded-staging treatment (conditional) | **NOT ESTABLISHED** | Peak transient reduction 8.0% at SCALE100K; full `DenseState` copy remains | R-06 |
| C-G11 | Million-document persistence (conditional) | **NOT EXECUTED** | No 1M run. Reasons in `CASTING-SCALE-HORIZON-RECEIPT-V01.md` §3. | Not run. Not projected as a result. |

## 3. Final engineering questions (directive §21)

Labels: **[Fact]** measured or read from a receipt; **[Interpretation]** engineering reading of the facts; **[Hypothesis]** not tested here.

**Q1. What exact logical information does GENESIS require to persist?** [Fact] Generation and configuration identity and fingerprint; the logical manifest digest; source records (namespace, resource identifier, document identifier, revision, content digest, source bytes); four document vectors (external identifiers, text bytes, token counts, attribute bytes); stale flags; helper documents; temporal rows; revision-group count; the lexical dictionary and its term identifiers; lexical document frequencies; lexical postings with exact `u32` impact bits; the alias channel; the empty morph, stem and compound channels; positional directories, offsets and encoded spans; scalars. Source: `CASTING-BYTE-ANATOMY-V01.md` §2, §3, §5.

**Q2. Which physical costs arose from GNRF v1's textual encoding?** [Fact] SCALE100K v1 query state and metadata, classed exactly: decimal numeric literals 189,985,601 bytes (67.35%); structural punctuation 77,162,348 (27.35%); property names 7,500,187 (2.66%); string values 5,255,175 (1.86%); literals 2,200,004 (0.78%). The 32-byte content digests cost 11.5 MB as decimal integer arrays, against 3.2 MB as raw bytes. The IDX-P1 payload costs 51.4 MB as text for 21.0 MB of content.

**Q3. How much persistent storage did binary encoding save?** [Fact] SCALE100K: 282,103,911 → 148,063,221 bytes (−47.5%). S01: −29.4%. LONGPROSE: −43.9%. The reduction is smaller for S01 because the fixed 184-byte framing and fixed-width vectors take a larger share of a small artifact. The independent size model reproduces the v2 section sizes exactly.

**Q4. How did encoding and writing costs change?** [Fact] SCALE100K write synchronization: v1 1.33 to 1.95 s; v2 0.79 to 1.08 s, lower in both runs. Writer gross requested bytes fell 7.8%, peak transient bytes 8.0%, and allocation calls 64%. At S01 and LONGPROSE, v2 write synchronization was higher, and that is not interpreted here. [Interpretation] Small-file synchronization dominates those rows. The writer also re-reads the artifact to hash it, which is included in the write cost.

**Q5. How did complete verified activation costs change?** [Fact] Read plus verified open, which includes the whole-artifact digest, structural validation and decode: SCALE100K 2,681 ms → 914 ms (earlier run) and 2,045 ms → 1,043 ms (staging run). S01 and LONGPROSE also fell in both runs. The stages inside the open are not timed separately (`CASTING-ACTIVATION-ANATOMY-V01.md`).

**Q6. Which temporary allocations were eliminated, and which remain?** [Fact] Writer side: gross allocation requests fell, but the writer still builds a complete `DenseState` copy and grows its encoder buffer by doubling. Activation side: the artifact bytes are read in full before open (149.1 MB for SCALE100K v2, against 283.4 MB for v1), and the decoded state is materialized in full. [Interpretation] The v1 JSON parse tree is gone, but the activation-side transient allocations were not measured, so the size of that elimination is not established.

**Q7. Is GNRF v2 independently decodable and verifiable?** [Fact] Yes for S01 and LONGPROSE, with full independent verification and 23 controls each. For SCALE100K, the independent canonical comparison agrees, but the verification was comparison-only and the full validation did not complete. [Hypothesis] The decoder and the writer were written from the same specification, so a shared misreading would not be caught by this evidence.

**Q8. Does the new artifact preserve exact native computational behaviour?** [Fact] The dense golden suite passes with 7,120 checks and 0 mismatches through v2. The Slipstream W256, W2048 and W16384 suites pass the same way. Query-result digests are identical between v1 and v2 at all three populations in fresh processes, and the builder is not called during activation (12 of 12 records). The one parallel test failure (R-02) is a test-isolation defect, not a result mismatch.

**Q9. Which Dense, Slipstream and A1-P configurations were qualified?** [Fact] Dense (v2 owned) and Slipstream W256, W2048, W16384 are qualified for the golden suite. A1-P has affected-path regression only. W1-E is inherited. V3, competitive and exhaustive configurations are unsupported and refused. See `CASTING-PROFILE-COMPATIBILITY-MATRIX-V01.md`.

**Q10. Can malformed artifacts be refused within the declared admission boundaries?** [Fact] Yes for the 23 independent controls on each of S01 and LONGPROSE, and for the native rehash, identity and limit tests. [Fact] Not demonstrated: decoded-allocation refusal at the SCALE100K estimate, writer fault injection, and negative controls at scale (`CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md`, gaps G-1 to G-4).

**Q11. Can equivalent logical generations possess independently identified physical representations?** [Fact] Yes. The same logical generation has different artifact digests in v1 and v2 (S01 `be108374…` and `cb508c87…`; LONGPROSE `7b2fba76…` and `c9bdbaca…`; SCALE100K `d18490bd…` and `48a69520…`), with equal generation identity. At SCALE100K the canonical state digests are equal (`6b6dabb1…`, comparison-only).

**Q12. What does the million-document frontier reveal, if executed?** [Hypothesis] Not executed. Nothing is measured above 100,000 documents. A linear projection of the 100K peak commit exceeds the 16 GiB ceiling, but that projection is not evidence and is not presented as a result.

**Q13. Which dictionary responsibilities are prepared for The Lexicon?** [Fact] Lexical dictionary: 51,082 terms; serialized 614,716 bytes in v2 (756,845 in v1 JSON). Alias channel: 4,874 terms; dictionary and postings 166,266 bytes in v2 (200,172 in v1). Morph, stem and compound: 0 terms. Term identifiers are contiguous, checked by deep validation. Term-to-posting relationships are explicit (lexical postings reference term identifiers and carry document frequencies). The format does not persist a lookup structure. [Hypothesis] FST or DAWG alternatives were not evaluated.

**Q14. Which physical sections are prepared for The Living Image?** [Fact] Two sections: metadata (10,489,003 bytes) and state (137,574,029 bytes), both aligned to 8 bytes. Fixed-width records: lexical postings (two `u32` per row, 8 bytes), positional directory (three `u32` per entry, 12 bytes), offsets as `u32`, document vectors as length-prefixed `u64` vectors. Ownership is owned bytes. [Interpretation] Lexical posting rows and positional directory entries are candidates for direct consumption. [Fact] Neither has been qualified for borrowed execution, and direct mapped serving is not claimed.

**Q15. What remains unresolved before lifecycle or operational qualification?** [Fact] Scale verification (R-03), scale negative controls (R-04), writer fault injection and atomic publication (R-05), the query-latency direction (R-07), cold storage (R-08), activation stage timing (R-09), the candidate delta identity (R-11), the parallel test (R-02), the capabilities defect (R-01), concurrent-reader throughput, operational-corpus behaviour, production lifecycle and direct mapped serving (R-18), and GE-05 responsibilities (`inheritance/GE05-RESIDUALS-V01.md`).

## 4. Deviations from the directive

1. **Two sections instead of twelve** in the provisional layout (R-25). Justified by the measured flat state stream.
2. **Two C-01 deliverables are sections of the specification**, not separate files (R-26).
3. **Gate numbering conflict** between §10 and §16 of the directive. §16 is used (see §2).
4. **Terminal disposition** departs from the earlier working leaning (see §1).
5. **Memory reduction in the economics atlas was overstated** and is corrected by erratum E-1 (R-10). The atlas was not rewritten.
6. **The resource passport was regenerated** from the full 39-record ledger. The earlier 36-record version is retained as superseded.
7. **Clippy was not run** (R-15), so the inherited and new warnings are not separated.
8. **No git commit was made.** The release copy is the versioned source.

## 5. What this attempt does not establish

- That binary owned persistence is correct at the million-document scale.
- That the candidate is faster to query. No query-latency direction is established.
- That bounded staging reduces transient materialization.
- That GNRF v2 is portable beyond the tested Windows environment.
- Any production, serving, concurrent or lifecycle property.
- Authority of any kind. All results are proposed developmental evidence. No promotion occurred.

## 6. Inheritance and release

- Release package: `release/` (see `release/README.md` and `release/RELEASE-MANIFEST-V01.json`).
- Inheritance: `inheritance/LEXICON-HANDOFF-V01.md`, `inheritance/LIVING-IMAGE-HANDOFF-V01.md`, `inheritance/GE05-RESIDUALS-V01.md`.
- Library registration and readback: `receipts/LIBRARY-REGISTRATION-READBACK-V01.json`.
- Review label: AI-only. No human adjudication has occurred. This closeout is for independent scientific review, and it is not itself a verification.
