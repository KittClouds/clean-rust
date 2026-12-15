# ROB-03B Completion Addendum v01 (B4-R capacity correctness closure)

Status: addendum to `ROB03B_FINDINGS_V01.md`. V01 is kept unchanged. Corrections to V01 are listed in section 2 and apply here; V01 text is not edited. No canonical promotion. No change to native scoring, structural depth, or allocation behaviour.

Scope (from the owner-approved completion scope): (1) independent mask oracle, (2) golden verification on the w1_active C128 configuration, (3) historical refusal at limit 32, (4) registered ROB-03A replay comparison, (5) resource row q=4, (6) freeze and register this addendum.

## 1. Results by scope item

### 1.1 Mask oracle (B4-R.1)

Two checks, both written in `src/bin/rob03b_native.rs` (`maskoracle`).

Direct check. Expected values use explicit arithmetic (`1u128 << g`), never the engine's `group_bit`.
- Constructor: `group_bit(g) == 1 << g` for every g in 0..128.
- Consumer: the exact-phrase mask consumer (`exact_phrase_slice`), via the diagnostic probe `rob03b_probe_exact_phrase`, on token sequences for widths 1, 2, 31, 32, 33, 63, 64, 65, 96, 127 and 128. Cases: all groups present in order (expected true); present with an extra bit 127 (true); last token carrying the wrong group (false); a position gap (false).

| Build | Checks | Failures | Failing checks |
|---|---|---|---|
| C128 clean (`w1_active`) | 170 | 0 | none |
| C128 with D-TRUNC64 (`w1_active,c128_defect_trunc64`) | 170 | **72** | constructor groups 64–127 (64 checks); exact-phrase at widths 65, 96, 127, 128 in the two "present" cases (8 checks) |

The oracle detects D-TRUNC64 directly, on the constructor and on a downstream consumer.

Engine-level check. Per-passage membership, touched coverage (within 1e-5 of an independently computed idf-weighted value) and admitted winner-group sets, over 140 passages with fixed group sets, at seven query widths. Result: 637 coverage values checked, 0 critical, 0 schedule mismatches on both the clean and the D-TRUNC64 build.

Reading. The engine's touched-coverage path does not read the group masks, so this check is blind to mask corruption, as V01 suspected. It remains valid as a check of membership and coverage, but it is not the mask oracle. The mask oracle is the direct check above. Earlier "weak instrument" wording in V01 is superseded by this result: the oracle now detects D-TRUNC64.

### 1.2 Golden verification (B4-R.2)

`gen-golden verify` against the frozen file `gen-engine/results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json` (sha256 `cc9613ee9ab3143bb39fc6c17d3c0d40bd2ad8170cd0fcb7ef779562719c4e8f`, 642,261 bytes, 5 arms × 1,424 digests = 7,120).

| Build (final sources) | Checked | Mismatches |
|---|---|---|
| C128, `w1_active` (intended configuration) | 7,120 | 0 |
| Parent W1-H, `w1_active` | 7,120 | 0 |

Provenance reconciliation. The file was written by `record`, which is append-only and refuses to overwrite. The repository holds no separate record log, so the original recording command is not recoverable from the repo. The operative check is the verification of current code against this frozen file, which passes on both builds. The default-feature C128 verify from the earlier session (7,120 / 0) is superseded by the `w1_active` runs above.

Historical parity tests: the replay in 1.4 (984 queries) and the B3 fresh/shared runs are the applicable parity checks in this flight. The unit test count (47/47) from the earlier session predates the probe additions; it was not re-run in this addendum.

### 1.3 Historical refusal at limit 32 (B4-R.3)

C128 with the input limit set to 32 (`rob03b_native boundary <out> 32`), 17-case battery:

| Case | Raw tokens | Accepted | Refusal |
|---|---|---|---|
| visible_31 | 31 | yes | none |
| visible_32 | 32 | yes | none |
| **visible_33** | 33 | **no** | **QueryTooLarge** |
| visible_128, compound_raw_128, duplicate_raw_128, oov_raw_128 | 128 | no | QueryTooLarge |
| empty, punct_only | 0 | no | EmptyQuery |

Contract mismatches: 0. Refusal isolation (refused query then valid query equals a fresh workspace): true. The historical 33-token boundary is tested directly. The 129-token case is not used as a substitute.

### 1.4 ROB-03A replay comparison, registered (B4-R.4)

File: `receipts/ROB03B_ADDENDUM_ROB03A_REPLAY_COMPARISON_V01.json`.

- Instrument: `gen-v4-rob-03a/instrument/rob03a_worlds_v02.json` (984 queries).
- Parent: `gen-engine-scale-w1`, `--features w1_active`, `rob03a_run.exe`, exe sha256 `c4af14a5…`.
- Candidate: `gen-engine-scale-w1-c128`, `--features w1_active`, `rob03a_run.exe`, exe sha256 `0aae3a65…`.
- Both executables were rebuilt from the final sources. The parent reproduces the registered ROB-03A traces byte-for-byte (fresh `46a79fe6…`, shared `9ae219d8…`).
- Parity: 0 mismatches for each of the four runs (parent and candidate, fresh and shared). Fresh vs shared: 0 record differences in each arm.
- Parent vs candidate: **2 record differences in each arm**, `bnd:raw33:orig` and `bnd:raw33oov:orig`. Both are the intended acceptance change: the parent refuses 33 raw tokens (`QueryTooLarge`); the candidate accepts them. Unexplained differences: 0.

### 1.5 Resource row q=4 (B4-R.5)

Root cause. The census generator picks words from a document, and corpus identifiers have the form `c<d>-<n>`. A hyphen splits one such word into two raw tokens. The width-128 query for q=4 therefore has **132 raw tokens** (four identifier words). C128 refuses it as `QueryTooLarge`, so `full_query` returns zero groups, zero candidates and zero delivered.

Verification. A Python replica of the census generator (`scratchpad/addendum/replay_queries.py`, reproducing `rob03b_resource.rs`) gives the same raw-token count for the q=4 query in all three regimes. The refused set (`raw > 128`) equals the zero-candidate rows exactly in rare, mixed and ubiquitous. Maximum raw tokens by width: 8 → 8, 32 → 32, 64 → 67, 128 → 132. Accepted width-128 queries carry at most 128 raw tokens.

Interpretation. The zero rows are refusals, not empty queries. They are separated from accepted-query cost in `analysis_out/rob03b_addendum_resource_accepted_only_v01.json`. The timing rows for these queries (8–15 µs) are refusal costs and are excluded from accepted-query latency. No targeted rerun was needed: every other row is accepted and measured, and the refusal is itself a correct observation. The instrument's "width" is a word count, not a raw-token count. V01 did not say this clearly.

Accepted-only values (C128, mean over accepted queries; V01 values in parentheses where they changed):

| Regime | Width | Accepted n | Candidates | Posting visits | Latency µs (pooled) |
|---|---|---|---|---|---|
| rare | 128 | 11 | 2.45 (V01 2.2) | 2,712 (V01 2,486) | 190 |
| mixed | 128 | 11 | 23.55 (V01 21.6) | 267,816 (V01 245,498) | 5,228 (V01 5,203) |
| ubiquitous | 128 | 11 | 24.00 (V01 22.0) | 828,769 (V01 759,705) | 9,443 (V01 9,122) |

At widths 8, 32 and 64 all 12 queries are accepted, and the values are unchanged from V01.

### 1.6 Freeze and register (B4-R.6)

V01 files are unchanged. This addendum, its receipts and its raw outputs are new files. Registration: section 4.

## 2. Corrections to V01 (not edited in V01)

1. **Width-128 aggregates** included one refused query per regime (q=4, 132 raw tokens). Corrected values are in 1.5. The V01 statement that candidate counts "drop to ~21–22 at width 128" is wrong: accepted-only means are 23.55 (mixed) and 24.00 (ubiquitous). The fall was the refused row.
2. **Width-128 latency** in V01 (5.2 ms and 9.1 ms) also included the refused row. Corrected pooled accepted-only values are in 1.5. The V01 interleaved-latency conclusion (within noise at 8 and 32) is unaffected.
3. **Width meaning.** V01 and the directive describe widths as raw tokens. The census generator uses word counts. Realised raw tokens for accepted queries are at most 128 at width 128 and up to 67 at width 64.
4. **Mask oracle.** V01 reported the coordinate oracle as weak and the D-TRUNC64 control as detected only by downstream digests. This is now superseded: the direct mask oracle detects D-TRUNC64 (72 of 170 checks). The engine-level coverage check remains blind to masks and is recorded as such.
5. **Golden.** V01 listed the golden check as run in the earlier session (default features). It is now run on the intended `w1_active` configuration (1.2).
6. **Replay comparison.** V01 stated 982 of 984 identical "from the run record". The comparison is now bound to executables, hashes and configurations (1.4).
7. **Parity claim for B1.4.** V01 reported B1.4 with a caveat that the oracle was not extended. The oracle is now extended (1.1). The B1.4 parity result stands as reported in V01, with the caveat removed.

## 3. Still open (unchanged by this addendum)

- Width-128 B3 queries (V01 deviation); the B3 width grid does not include 128.
- Natural-source B3 roots (declared deviation).
- 100K follow-up (declared, not run).
- C128-E counters and latency (retention only).
- Fallback winner-storage retention.
- Unit test re-run on the final sources (47/47 was recorded before the probe additions).

## 4. Registration

- Manifest: `receipts/LIBRARY-REGISTRATION-MANIFEST-ROB03B-COMPLETION-ADDENDUM-V01.json` (20 entries).
- Run key: `research:run:genesis-gen-04-rob-03b:20261203-rob03b-completion-addendum-v01:a001`. Status `succeeded`, attempts in series: 1, retry of: none.
- Readback: `receipts/LIBRARY-READBACK-ROB03B-COMPLETION-ADDENDUM-V01-A001.json`. 19 distinct artifacts are linked to the run, and each sha256 matches the file on disk.
- Four manifest entries are byte-identical to artifacts already in the Library, so the Library links the existing artifacts instead of new copies. These are the parent replay traces (equal to the ROB-03A registered `native_fresh_v02` and `native_shared_v02`), `replay_p32_fresh` and `replay_p32_shared`; the C128 boundary output (equal to `c128_boundary_v01`); and the p32 golden output (equal to the c128 golden output).
