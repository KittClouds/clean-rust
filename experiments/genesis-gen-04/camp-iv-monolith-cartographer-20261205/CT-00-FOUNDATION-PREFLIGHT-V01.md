# MONOLITH IV-G3B Cartographer — Foundation Preflight V01

Status: owner-authorized developmental research; preflight complete, native treatment not yet built.
Directive: `MONOLITH-IV-G3B-CARTOGRAPHER-V01`
Owner directive SHA-256: `138b4722a368a8a21cdc3c7880922fa9f700e05bdb67b55c707b2ea80a373bc1`

## Scope and inheritance

The principal reference is Quicksilver Q0: compacted P2 positional representation with raw `u32` internal document ordinals and raw `f32` impact bits. No impact compression, position-layout change, numerical recomputation, scoring change, or combined representation is in scope.

The Quicksilver source tree is `C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-monolith-quicksilver-20261204`, source-tree SHA-256 `2403273112486b1eda99a9e4bcb6dc3cf4870c78fc907b4b40cb4fd8f17748e7`. Its 60 source files match `QS-SOURCE-MANIFEST-V01.json` (SHA-256 `7e8f47b94f44c923340fe549b280a423801c2ee4a2e3a4e7c18f302b8bb18fda`). All 51 external build-input files also match the manifest. The CT0 and initial CT1 working copies each match all 60 frozen source-file hashes. CT1 will be separately versioned and hashed after implementation.

The initial inspection also copied the 52-file Alchemist P2 source as two ancestry snapshots. Those are preserved under `source-alchemist-inherited-snapshot-r01` and `source-alchemist-inherited-snapshot-copy-r01`; they are not the selected CT0 build base. CT0 and CT1 use the exact Q0 source above so their code lineage and golden harness are aligned.

## Frozen reference identities

| Item | Identity |
|---|---|
| Quicksilver executable manifest | `QS-EXECUTABLE-MANIFEST-V01.json`, SHA-256 `8b0a36203f9ee11388b7f98c95f40f3f899c2dba5b9caca6b4ae9ec8f8fa8856` |
| CT0 SCALE100K query executable | `Q0-alchemist-query-bench.exe`, 578,560 B, SHA-256 `f9cbdde4f2f71c52678eafc9dbd50a096c96a37b573c82304ad97328c7dd6484`, feature `idx_p2` |
| CT0 LONGPROSE query executable | `Q0-qs-longprose-bench.exe`, 608,256 B, SHA-256 `8492e77b22acea4400bcadc7aeb901413b8932ba7f8f88e8a855e1440b69cb92`, feature `idx_p2` |
| CT0 census executable | `Q0-idx_anatomy.exe`, 783,872 B, SHA-256 `ad3782b67d26e43d96e1b2d28eafb86c35c515f1124ef1f8b2f530bab3d8697a`, features `idx_p2,ig01m_instrument` |
| Posting sidecar | `D:\genesis-monolith-nav-scrooge-20261204\output\SCALE100K-P2-atlas-reference-r01.json.postings.ig01m.bin`, 99,937,567 B, SHA-256 `3272bc94ea2492b811f6f54cf9417d21c5209842f73a4a8ec01463a4f078345e` |
| Occurrence sidecar | `D:\genesis-monolith-nav-scrooge-20261204\output\SCALE100K-P2-atlas-reference-r01.json.occurrences.ig01m.bin`, 92,026,074 B, SHA-256 `5241f978ee2d716c3e55e00eebf78fc7725fb44512e94d620b61c434f7312981` |
| Ordered posting records | 5,978,134 serialized records; SHA-256 `eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe` |
| Ordered occurrences | 5,894,854 records; SHA-256 `82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552` |
| Population source | SCALE100K mixed, seed 102; 100,000 documents; source SHA-256 `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef` |
| LONGPROSE sections | `experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SECTIONS.json`; SHA-256 `4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb` |
| LONGPROSE queries | `experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev/LONGPROSE_DEV_V01_SMOKE_QUERIES.json`; SHA-256 `cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c` |

The inherited golden harness is the Quicksilver `gen-golden` target, invoked in verify-only mode against its frozen local input bundle. Current input hashes are:

| Golden input | SHA-256 |
|---|---|
| `experiments/neon-standalone/instrument/s01_exhaustive_corpus.json` | `91a005caf0b5b5643e9c9daac66cad9a9a02a02da9194646610629f2d451fd2f` |
| `experiments/neon-standalone/instrument/s01_exhaustive_queries.json` | `3f8e735e38b97667bae478a128ea06685f05788c8a0a2424a90410e5b82b03f4` |
| `experiments/genesis-gen-04/developmental-inputs/gen04-dev-v02-mechanism-discrimination-20261129/track1_bundle.json` | `e53146a789f92e100309e38860b57861860fa661956d35f7340fecc68b7319aa` |
| `experiments/genesis-gen-00/data/gen00-t1-diagnostic-ge-v02.json` | `e43d56481562b1e3206faef19a63ef5550240707cd7e771fe3048688a5b3bab7` |
| `experiments/genesis-gen-00/data/gen00-t1-diag-unobservable-v02.json` | `36937f095cc0ab4bf3b00d226e7d93e98bb72e9aa0665249e641fcf2842002eb` |
| `experiments/genesis-gen-04/gen-engine/results/GEN_ACQ_GOLDEN_OUTPUTS_PRE_V3_V01.json` | `cc9613ee9ab3143bb39fc6c17d3c0d40bd2ad8170cd0fcb7ef779562719c4e8f` |

The frozen LONGPROSE inputs are 610,125 B and 9,213 B respectively, matching the protocol hashes above. No protected evaluation data is used.

## Host and containment

The host is Windows x86_64, AMD Ryzen 7 5800X3D, 8 cores / 16 logical processors; `rustc` and Cargo are 1.96.0, target `x86_64-pc-windows-msvc`. Frozen builds use `--release --locked --offline`, `CARGO_BUILD_JOBS=1`, and the pre-existing `C:\Users\shuga\.cargo` cache read-only.

At preflight, `D:` had 339,194,404,864 B free and `G:` had 336,445,440 B free. `D:\genesis-monolith-cartographer-20261205` is therefore the build/output/temp root; the research source remains isolated under this campaign directory. This follows the directive's storage autonomy and does not reset resource accounting.

The inherited Windows Job Object supervisor will be copied into this campaign and used for every compile, test, diagnostic, and workload process. Hard process-group commit ceiling: 4 GiB, verified by supervisor readback. Aggregate supervised time: 5,400 s. Disk growth ceiling: 8 GiB, and diagnostic-output ceiling: 1 GiB; both are sampled early-stop safeguards, not hard filesystem quotas. Resource outputs will preserve the distinction. Campaign source and new D target/output/temp roots are included in disk accounting. No cloud transfer or paid compute is authorized.

## Preflight deviations and preservation

Two PowerShell setup invocations failed before running any child process: one passed a wildcard as a literal path and created only the empty campaign/source directories; one had a parse error and made no changes. The corrected copy preserved both Alchemist snapshots and verified all 60 Quicksilver source files in each selected working tree. These are setup/tooling deviations, not scientific outcomes; predecessor files and protected sources were not modified.

This preflight binds only the inherited reference and containment. It does not claim CT1 exactness, a memory benefit, a latency benefit, or treatment qualification.
