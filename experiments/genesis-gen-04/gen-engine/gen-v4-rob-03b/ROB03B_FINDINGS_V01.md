# ROB-03B Findings v01 (capacity pass)

Scope: the W1-H parent (`gen-engine-scale-w1`, built with `--features w1_active`) and an experimental candidate C128 (`gen-engine-scale-w1-c128`, MAX_GROUPS 128, u128 group masks, input limit 128), built with `w1_active`. C128-E (`w1_active,w1_e`) was used for retention schedules only. No canonical GENESIS-Core or parent source was modified. All labels are exploratory. No population-level claim is made.

Preregistration: `ROB03B_PREREGISTRATION_V01.md` (hashes in `receipts/ROB03B_PREREG_HASHES_V01.txt`). Deviations and post-hoc items are listed in section 7.

## 1. Exactness (reported first, counts not rates)

| Check | Result | Source |
|---|---|---|
| H8 boundary battery (17 cases) | 0 contract mismatches; shared equals fresh in every case; input limit 128 | `raw/c128_boundary_v01.json` |
| H2 high-bit group-coordinate oracle | 0 oracle mismatches over 7 width digests and 9 schedule steps | `raw/c128_highbit_v01.json` |
| H1 common-domain parity, ROB-03A replay (984 queries) | 982 of 984 identical to the W1-H parent; the 2 differences are the intended availability change (33-raw-token queries accepted by C128, refused by P32) | ROB-03A replay; comparison receipt not yet in this folder (see section 7) |
| H1 fresh vs shared workspace, B3 instrument (200 queries) | C128 0 mismatches; P32 fresh 0 mismatches | `raw/b3_c128_{fresh,shared}_v01.json`, `raw/b3_p32w1h_fresh_v01.json` |
| K_A = 8 closure, admitted set = prefix_8(E) | 0 mismatches over 6 kadiag rows; 0 mismatches over 200 B3 queries with \|E\| > 8 (all 200) | `raw/c128_kadiag_v01.json`, `raw/c128_kadiag_b3_v01.json` |
| Historical golden set | 7,120 checked, 0 mismatches (run in the earlier session) | ROB-03A integrity receipt |

Exactness gates H1, H2 and H8 pass on the checks above. The H2 gate rests on an oracle whose sensitivity to mask corruption is limited (section 2).

## 2. Defect sensitivity (B1.3): the instrument is weak for mask corruption

| Control | Coordinate oracle mismatches | Downstream digest differences | Status |
|---|---|---|---|
| D-OFF (`w1_defect_off`, parent control) | 17 | 5 schedule steps | detected by oracle |
| D-REM (`w1_defect_rem`, parent control) | 15 | 5 schedule steps | detected by oracle |
| D-TRUNC64 (`c128_defect_trunc64`, new, diagnostic only) | **0** | differs from clean C128 at 4 of 7 width digests (the widths that use groups ≥ 64) | **not detected by the coordinate oracle** |

Reading. The coordinate oracle reads winner positions, and the truncated mask does not change those positions, so it cannot see mask aliasing. TRUNC64 is caught only by the downstream score, pool and menu digests, at the widths where the aliasing changes the result. The prereg requires the oracle to be extended before B1.4 is reported. That extension was not done, so the oracle is recorded here as a weak instrument for mask-level faults. TRUNC64 must not be read as a passed defect control at the coordinate level. The remaining exactness conclusions rest on the downstream digests and the parity runs.

## 3. Physical capacity and allocation (B2)

Corpus: Camp II 10K generator (`w2_census.rs`, seed 1, 10,000 documents, length 64), regimes rare, mixed and ubiquitous, 12 deterministic queries per width. Host: single machine, AMD Ryzen 7 5800X3D, 32 GB RAM, Windows 11 Pro; no thermal or background-load control.

### 3.1 Work counters (counters build, `s1_counters`)

At widths 8 and 32, C128 and P32 match exactly in candidate count, posting visits, touched documents, allocation calls and bytes, and retained bytes, in all three regimes.

| Regime | Width | Candidates (mean) | Posting visits (mean) | Touched docs (mean) |
|---|---|---|---|---|
| rare | 8 | 24.0 | 164 | 104 |
| rare | 32 | 18.6 | 675 | 338 |
| rare | 64 | 2.4 | 1,342 | 543 |
| rare | 128 | 2.2 | 2,486 | 680 |
| mixed | 8 | 24.0 | 14,731 | 7,837 |
| mixed | 32 | 24.0 | 59,766 | 9,944 |
| mixed | 64 | 24.0 | 125,544 | 10,000 |
| mixed | 128 | 21.6 | 245,498 | 9,167 |
| ubiquitous | 8 | 24.0 | 51,127 | 9,999 |
| ubiquitous | 32 | 24.0 | 208,256 | 10,000 |
| ubiquitous | 64 | 24.0 | 412,976 | 10,000 |
| ubiquitous | 128 | 22.0 | 759,705 | 9,167 |

Posting visits grow linearly with width in the dense regimes: about 1,900 visits per group in mixed and about 6,000–6,500 per group in ubiquitous across widths 8–128. In the rare regime the candidate count collapses at width 64 and above (2.4 and 2.2), so wide rare queries have little eligible evidence.

### 3.2 Latency (uninstrumented timing build, paired and interleaved)

Three passes with the arm order alternated (C128 then P32 in passes 1 and 3, reversed in pass 2). Per-query median of 7 repetitions, 12 queries per cell. Ratios are the median over 12 queries per pass.

Mean of per-query medians (µs), all passes pooled:

| Regime | Width | C128 | P32 | Per-pass median ratio C128/P32 |
|---|---|---|---|---|
| rare | 8 | 30.5 | 25.8 | 1.43, 1.05, 1.03 (mean 1.17) |
| rare | 32 | 68.2 | 59.8 | 1.07, 1.04, 1.14 (mean 1.09) |
| mixed | 8 | 357 | 343 | 0.99, 1.11, 0.91 (mean 1.00) |
| mixed | 32 | 1,214 | 1,176 | 1.03, 1.06, 1.01 (mean 1.03) |
| ubiquitous | 8 | 705 | 772 | 0.67, 1.04, 1.08 (mean 0.93) |
| ubiquitous | 32 | 2,428 | 2,331 | 0.94, 1.05, 1.13 (mean 1.04) |

Reading. At widths 8 and 32 the arms differ by roughly 0–10% on average, and the sign changes between passes, so the difference is within run-to-run noise on this host. This is a descriptive result on one host, not a portable benchmark.

C128 latency at widths 64 and 128 (no P32 counterpart; P32 refuses these widths in this build) is in `raw/resource/interleaved_c128_*`: mixed 2,998 µs at 64 and 5,202 µs at 128; ubiquitous 4,965 µs at 64 and 9,122 µs at 128; rare 97 µs at 64 and 212 µs at 128. Latency is roughly linear in width in the dense regimes.

An earlier single-block timing pass (`raw/resource/timing_*`, arm order not interleaved) is kept as a superseded run. Its medians agree in direction with the interleaved run and it is not used for the table above.

### 3.3 Retained memory (`w1_storage`)

The high-water policy retains `5 · N · g` bytes per workspace, where N is the document count (10,000) and g is the width. This is exact in every measurement: 400,000 bytes at width 8, 1,600,000 at 32, 3,200,000 at 64 and 6,400,000 at 128.

Retention schedules (mixed regime, C128 high-water and C128-E reclaiming):

| Schedule | C128 high-water, retained after each step (bytes) | C128-E reclaiming, retained after each step (bytes) |
|---|---|---|
| 8 → 32 → 8 | 0.40 M, 1.60 M, **1.60 M** | 0.40 M, 1.60 M, **0.40 M** |
| 8 → 128 → 8 | 0.40 M, 6.40 M, **6.40 M** | 0.40 M, 6.40 M, **0.40 M** |
| 32 → 64 → 32 | 1.60 M, 3.20 M, **3.20 M** | 1.60 M, 3.20 M, **1.60 M** |
| 128 → 16 → 128 | 6.40 M, 6.40 M, 6.40 M | 6.40 M, 0.80 M, 6.40 M |
| 128 → refusal → 8 | 6.40 M, 6.40 M, **6.40 M** | 6.40 M, 6.40 M, **0.40 M** |
| repeat 128 ×4 | 6.40 M throughout | 6.40 M throughout |

Reading. The high-water policy never shrinks: after a wide query the workspace keeps its peak retention. The reclaiming policy returns to `5·N·g` for the most recent width. Both policies allocate the same peak bytes at each width. Refusal does not change retention in either policy.

Multi-workspace (four workspaces, C128 high-water, measured, not modelled): width 32 gives 6.4 MB total; width 128 gives 25.6 MB total. Retention is independent of regime.

### 3.4 Not measured in this pass

- Fallback winner storage (`winners_kind` and `winners_qual`) retention is not in the W1 report and is not measured here.
- C128-E work counters: no counters build of C128-E was made; C128-E is measured for retention only.
- Latency for C128-E is not measured.
- Latency is single host and interleaved in three passes only.

## 4. Functional capacity on wide queries (B3)

Instrument: 8 controlled roots, 5 need classes per root, witness bundles of size 4, decoy and near-miss material, generated by `analysis/rob03b_b3_build.py` (seed 20261203 plus root index). The instrument is controlled and synthetic. Natural-source roots were not run.

Obligation coverage per class and width (candidate; mean over 8 roots):

| Class | Width | Obligation coverage | Witnesses delivered | Decoys delivered | Near-miss delivered | Eligible E |
|---|---|---|---|---|---|---|
| W1 (compact, primary only) | 8–24 | 0.0 | 0 | 24 | 0 | 58–76 |
| W2 (redundant wording) | 16–48 | 0.0 | 0 | 24 | 0 | 58–76 |
| W3r (redundant qualifiers) | 16 | 1.0 | 2 | 10 | 12 | 45 |
| W3r | 24 | 1.0 | 3 | 3 | 18 | 51 |
| W3r | 32 | 1.0 | 4 | 0.4 | 19.6 | 58 |
| W3r | 40 | 1.0 | 5 | 19 | 0 | 65 |
| W3r | 48 | 1.0 | 6 | 18 | 0 | 72 |
| W3 (necessary extra obligations) | 24 | 1.0 | 2 | 10 | 12 | 52 |
| W3 | 36 | 1.0 | 3 | 3 | 18 | 51 |
| W3 | 48 | 1.0 | 4 | 0 | 20 | 58 |
| W3 | 80 | 1.0 | 5 | 0 | 19 | 35 |
| W3 | 96 | 1.0 | 6 | 0 | 18 | 42 |
| W4 (misleading material) | 32–104 | 1.0 | 2–6 | 0–10 | 12–20 | 35–58 |

Reading, with the instrument's construction in mind:

- Primary-only queries (W1, W2) fail at every width in this instrument. Their delivered pool is 24 decoys, and the witnesses are eligible but never scored (`eligible_not_scored`). This is structural-depth competition, not a capacity limit: adding redundant wording (W2) does not recover them.
- Queries that name the qualifiers (W3r, W3) reach full obligation coverage at every width from 24 to 96. The witness count rises with width (2 → 6). Decoys fall as witnesses rise, which is the expected effect of more evidence-bearing terms.
- W4 (misleading extra material) matches W3 at each matched width on coverage and witness counts. No interference is observed within the 24-item budget in this instrument.
- The W3 versus W1 contrast (1.0 versus 0.0) reflects how the classes were built. It is not evidence that width itself produces coverage, because the W1 reference is not a functioning reference in this instrument.
- Widths 40 and 48 are reached only by the candidate. P32 refuses them.
- Width 128 was not run (section 7).

Evidence feasibility: the preregistered b(q) (minimum distinct items for full obligation coverage) is not computed in `analysis_out/rob03b_b3_analysis_v01.json`. Feasibility is therefore not reported as a result. The W3/W3r rows reach full coverage within the 24-item budget, but that is an observation, not a computed b(q).

## 5. Integrity and provenance

- Source hashes for both crates and all instrument, raw and analysis files are recorded in `receipts/ROB03B_INTEGRITY_RECEIPTS_V01.json` (40 parent source files, 42 candidate source files, 3 instrument files, 45 raw files, 3 analysis files).
- The passage-text world file (`instrument/rob03b_b3_worlds_v01.json`) is hashed but not registered in the Library. Metadata-only retention applies.

## 6. Disposition (B4)

- C128 passes the exactness gates H1, H8 and H2 on the checks in section 1. Its mask-level oracle is weak (section 2). It is an experimental candidate. It is not promoted to canonical GENESIS-Core, and no canonical promotion is recommended from this pass.
- The capacity frontier is linear: retention `5·N·g` per workspace, posting visits roughly linear in width for dense regimes, and latency roughly linear in width. Width 128 costs about 6.4 MB per workspace for a 10K corpus in the high-water policy, and 0.4–6.4 MB under the reclaiming policy depending on the schedule.
- Wider input acceptance has a functional benefit only where the query carries genuinely necessary obligations (W3r/W3). Its cost is the posting and latency growth above.
- The defect-control result (section 2) is a finding about the instrument. The oracle should be extended before any future mask-level claim.
- Further work: the oracle extension for mask corruption; natural-source B3 roots; width-128 B3 queries; C128-E counters and latency; a 100K follow-up (not run).

## 7. Deviations and post-hoc disclosures

Declared in advance (from the preregistration):
- Natural-source B3 roots not run.
- 100K follow-up not run.
- Latency single-host, interleaved.
- D-TRUNC64 is new and is a diagnostic control only.

Undeclared, found during the run (post-hoc):
- The B3 width grid differs from the preregistered widths (33, 48, 64, 96). The instrument uses widths 8–24 (W1), 16–48 (W2), 16–48 (W3r), 24–96 (W3) and 32–104 (W4). No width-128 B3 query was run. Contrast (a), W3 at 128 versus W1 at 32, therefore cannot be tested as written.
- The B1.2 oracle was not extended after the TRUNC64 blind spot was found. The prereg required this before B1.4 is reported. B1.4 is reported here as a parity result with this caveat.
- The ROB-03A replay comparison (982 of 984) is recorded from the run record. Its comparison receipt is not yet in this folder and should be added before the registration is treated as complete.
- The availability field in `analysis_out/rob03b_b3_analysis_v01.json` (`availability_candidate`) was not validated against the per-row acceptance values and is not interpreted here.

## 8. Limitations

- Controlled synthetic B3 roots only. Obligations and witnesses are fixed by construction, so coverage saturates by design at the W3 widths.
- Single-host latency with three interleaved passes. Host conditions are recorded in section 3.
- One corpus seed per regime. No seed sweep.
- Retention and counter results are exact by construction on this corpus and do not generalise to other corpora without measurement.
