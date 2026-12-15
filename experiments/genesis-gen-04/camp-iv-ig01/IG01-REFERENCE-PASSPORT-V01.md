# IG-01 Reference Passport V01

Status: bounded source and artifact identity established; historical executable identities are not recovered.
Authority: Owner GO for IV-G0 and IV-G1 only. No successor implementation or later Camp IV gate is authorized here.

## References kept distinct

| Reference | Identity and current evidence | Scope / limit |
|---|---|---|
| IDX-R0 | Nested positional layout in the current frozen GEN-04 engine source selection; current diagnostic executable `diagnostics/bin/ig01-r0.exe`, SHA-256 `32cdf86cf92076a0caa1d7b5b7e7ef86edd5b5272eff7ebb46e303ab723811cf` | Source-level identity is bounded by the observed RG01 selection below. This does not recover the original historical executable. |
| IDX-P0 | Flat positional layout; `ig01-p0.exe`, SHA-256 `22f6c0de7ef43d2fecfde8a8de32eabe538063bd58cb212cd1aaea6f652ea825` | Same bounded source/build lineage; current profile excludes entropy and uses the frozen P0 feature. |
| IDX-P1 | Selective span layout; `ig01-p1.exe`, SHA-256 `a8c632bc70b3e785f2ad80e779de98e2547f1fbea3025261763920d859ec0ff0` | Same bounded lineage; not equivalent in access work to R0. |
| IDX-P2 | Document-stream layout; `ig01-p2.exe`, SHA-256 `245deb4b9d2d0d1957c434ff89679ac5d020e571eccafcc3fa27facb2ac87ea0` | Same bounded lineage; source reveals sequential block walking and temporary span materialization. These are implementation facts, not yet causal timing attribution. |
| ROB04-NATIVE-W1H32-R0-RG01 | Accepted bounded functional reference in `RG01_ACCEPTANCE_V01.json`; observed source manifest SHA-256 `f3986b4bf40f8b7c1070e9840a16759dee3c225690262149c008f1b0ec9fc442`; source-tree SHA-256 `b4734f6314753c69ff37ceb04dd9cac3c94ec465878f9521e2d917d663506450` over 40 build/source files | Acceptance is 7,120/7,120 on its declared golden population, tied to its rebuild receipt. It does not assert historical source/executable identity or reproduce ROB03A traces. |
| Standalone W1-H / IDX-P1 | Frozen standalone manifest `experiments/genesis-standalone-v01/FREEZE_MANIFEST_V01.json`; 13 copied kernel modules byte-identical to their declared source modules | Separate engineering kernel and API. Not the RG01 R0 scientific reference. Its mapped source validation is followed by decoding into owned arrays; it is not zero-copy serving. |
| Standalone W1-E / IDX-P1 | Same standalone freeze lineage, distinct profile configuration | Must remain distinct from W1-H and from the RG01 reference. No Camp-IV changes were made to either. |

## Observed RG01 source selection

The pinned 42-file selection was checked against the current `gen-engine-scale-w1` checkout: 42 expected, 42 exact, 0 missing or mismatched. The build-source hash algorithm covers `build.rs` plus `src/**` (40 files); the larger manifest additionally binds Cargo.toml and Cargo.lock. Current file hashes: Cargo.toml `7289ab3923e5337c616e7e8d8e8e87e26a17419d62e84f4f1b08a602fe7e4b49`; Cargo.lock `d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0`.

This is observed current source matching a frozen selection. It is not proof that the frozen selection is the historical source that produced every old result. The current diagnostic source tree is deliberately isolated under `camp-iv-ig01/diagnostics`; parent source and the 13-module standalone copy remain unchanged.

## Build and diagnostic identity

The four diagnostic binaries were built Release, `x86_64-pc-windows-msvc`, rustc/cargo 1.96.0, with `o1_compact`, `w1_active`, `idx_counters`, and exactly one layout feature for P0/P1/P2 (none for R0). The diagnostic manifest/lock/source SHA-256 values are bound by `IG01-FROZEN-DIAGNOSTIC-EXECUTION-CONTRACT-V01.json`. Build target used `D:\phoenix-target-overgraph\genesis-ig01` because G: was absent. No target files were emitted into the frozen source trees.

## Corpus and queries

LONGPROSE is the historical developmental corpus: 101 sections, 36 fixed smoke formulations, in file order. The source files and exact digests are recorded in the frozen contract. This is not a relevance benchmark. SCALE is the deterministic 100,000-document, 64-token synthetic mixed/power-law workload from `osel_timing.rs`, with 50,000 vocabulary terms, seed 102, eight query groups, 200 formulations; no external-generalization claim applies.

The sole started arm was R0 × LONGPROSE. Its executable completed the loop and then failed while creating/writing the result path (Windows OS error 123). No observation file was emitted. As the one-pass rule prohibits reruns, no P0/P1/P2 or SCALE arm was launched. The attempted arm therefore supplies no valid comparative measurement. Details are in the execution receipt.

## Passport disposition

IV-G0 is accepted only as a bounded source/configuration reference and supported-domain statement. Historical binaries, toolchain, full corpus ancestry, and some prior performance results are not recoverable from this investigation. These identity limits constrain cross-era comparisons; they do not invalidate direct source inspection, historical artifact reporting with its original caveats, or the synthetic round-trip detector checks.
