# ABYSS GF-05R · The Continuity Reckoning
## Shared working handoff and artifact index

Run ID: gf05r-continuity-reckoning-v01-a002  
Run date: 2026-12-12  
Engineering status: COMPLETE_SYNTHETIC_RECONCILIATION  
Scientific qualification: HOLD  
Boundary: GF-05R complete; GF-06 was not started.

This is a domain-shared ORRÆNIX Notebook working record. It indexes local artifacts by relative path, byte length, and SHA-256. The artifact files remain in the local bundle at C:\code land\clean-rust\experiments\abyss-our-space-gf-05r-v01; this Notebook record is not a permanent Library registration.

## Result

The narrow reconciliation compared full exact scan, fixed unbounded frontier, fixed-capacity rescan, and RisingBoundaryFrontier over fresh DEV, SELECT, STRESS, and burst/deletion-control populations. The corrected run has 48 policy configurations, zero exact ranking mismatches, and 48 digest matches against both the independent Rust scalar oracle and separate Python arbitrary-precision oracle.

The V01 frozen-population metadata claimed 64 actions per main trace. The frozen files contain 62. Run a001 and its receipt are preserved; run a002 changes metadata only, keeps the frozen input bytes unchanged, and binds the corrected V02 manifests.

| Population | Universe | Actions | Configurations | Exact mismatches |
|---|---:|---:|---:|---:|
| DEV | 128 | 62 | 12 | 0 |
| SELECT | 1,024 | 62 | 14 | 0 |
| STRESS | 16,384 | 62 | 14 | 0 |
| CONTROL-BURST-DELETE | 6 | 5 | 8 | 0 |

On the frozen STRESS trace, full exact scan median/p90 was 192.07/244.01 ms and 64,938,432 coordinate products. RisingBoundaryFrontier at M=34 was 7.33/8.01 ms and 1,049,600 products, with 13 boundary raises and no refills. These are workload-specific synthetic measurements, not general performance claims. At M=10, the rising policy refilled 22 times and took 83.18 ms median. At M=4,096, its index lower bound was 351,232 bytes and median path time rose to 15.70 ms. FixedUnbounded was the fastest unbounded comparator at 9.55 ms median.

The deletion-only continuation enumeration matched n!/(n-m)! in all four checked cells. Twelve separate-process publication races had exactly one winner each. Six process-exit interruption points exposed only the prior valid or fully committed generation; corruption failed closed. Reclamation removed uncommitted payloads while retaining committed history and some orphan manifests/staging files. These are process-exit tests, not OS crash or power-loss durability evidence. The synthetic disclosure gate does not establish ORRÆNIX permission linearization or external TOCTOU safety.

## Verification and resource boundary

The isolated workspace suite passed 56 tests with 0 failures using cargo test --workspace --locked --offline. cargo fmt --all -- --check passed. Independent Python parity was rerun: 48 configurations verified. Corrected source and population manifest audit found 82 source entries and 4 population entries, with zero missing files or hash/size failures.

The run was CPU-only and synthetic. The runner sampled 6,631 ms wall time, 5.25 CPU seconds, 30,490,624 peak private bytes and 29,671,424 peak working set for the parent process; short-lived child peaks were not aggregated. No allocator profiler, device-level I/O, physical-read count or cold-cache measurement was collected. State-byte figures are lower bounds. The build target was D:\abyss-gf05r-target-20261212; G: was left untouched at 245,760 bytes free; no hard process cap was applied.

The real ORRÆNIX archive census remains unavailable. No production source-authorization test, OS crash/power-loss test, arbitrary workload generalization, GF-06 execution, or scientific qualification is claimed. Missing archive information is not a negative finding.

## Scoped disposition and next boundary

Keep full exact scan as the conventional reference and mandatory coverage fallback. Keep RisingBoundaryFrontier only as a synthetic candidate when the fixed total-key and complete-mutation contract holds, M>=k, and exact refill is available and budgeted. Do not use fixed-capacity rescan as an efficiency default under the tested burst schedule. FixedUnbounded remains a comparator without a hard entry cap. Independent scientist review is the next step; qualification remains HOLD. Stop before GF-06.

## Pinned ORRÆNIX Agora inputs

All four exact Notebook source revisions were current-verified and read over their full payload lengths.

| Role | Local ID | Revision | Payload SHA-256 |
|---|---|---|---|
| Raised-boundary proposal | liber-computationis-agora-52315a87a867cead93b7912692854106b4db0cabc33b299475bb4bcc646516a4 | r-orraenix-c44d42948956a1ce13f4dbb7b278a6d31807c9b6aafbf4c3107fc11563fa4761 | 7718a06a73dd1954c3587a22a2c555b8f94550f71e5afb5c8e201025c0f98a21 |
| Burst/deletion counterexample | liber-computationis-agora-decb1397e2bb2d098fddd346ae6ab2a83031b2afa2972c92969d4275614ec8fa | r-orraenix-8b3806d414cb3fb97d66063a78841a844019641de670c331d34910a81a64c8a4 | ad25da46c49aa48d9c1020f6f86279af608aefc3ba867f47c524f6ef4e5c969f |
| Continuation information lower bound | liber-computationis-agora-366696bbc4331d73847b3faf0eebadf1d055054612ce65da85a53781147c0544 | r-orraenix-fd9975ee977e8cb9049347f6c0037d5e0b7a5180ef6adfb18af233e5bf5667bc | 61a8611b92c92e962b8545fab43f8fd2c7f3734137495369cdcb5e2522e87144 |
| Finite deletion horizon lemma | liber-computationis-agora-e310f3ac5ca4ba653539be38bd68d4c964d473c4f0c3d109f1d041badf524469 | r-orraenix-565e2c7df1bfb093023135de1b390e5766621e7dee8ed9895cca5c9e0bc3684b | cd1bb77643c0dfb9bd5777d9811839f5762828acc66c09f1a36ccf0807bd7c3c |

## Local artifact index

Bundle root: C:\code land\clean-rust\experiments\abyss-our-space-gf-05r-v01

| Relative path | Bytes | SHA-256 |
|---|---:|---|
| reports/ABYSS-CONTINUITY-ATLAS-GF05R-V01.md | 9,429 | 80e1bb9bf27a88ed75da7fb3d067b50b639d7f8ce4d635879a5c845460de325d |
| reports/SCIENTIST-HANDOFF-GF05R-V01.md | 2,808 | fe5b41c2634b447c42bde05cbe100bfb37034f66944a87af8b15e4eb5693353f |
| reports/GF05R-HYPOTHESIS-CROSSWALK-V01.md | 2,400 | 716677ddfa86eedae8137d4c47593342790aafe01b62f57db26688f26ca387f4 |
| reports/GF05R-NEGATIVE-DATA-LEDGER-V01.md | 3,011 | a7cdd376ab33c1788075ae60e01dc74953531ba3b2e49c396eed9ab31b9fe106 |
| reports/GF05R-ORGAN-DISPOSITION-V01.md | 1,801 | a9a37be6d3763030215a15058b4ba8d2327b255abbee0fe7313a74cadcb1be40 |
| reports/GF05R-CHARTER-V01.md | 5,919 | 28836bdf4d97bae454042a77614aae3fd0535ae8195ac712b4a51155d3635a7a |
| reports/GF05R-CHARTER-V02.md | 1,381 | d62b914147bc5c46c565df7938c4e71f3e3d91327cdf7abd59573bf15751f757 |
| SOURCE-MANIFEST-GF05R-V02.json | 14,991 | 60acafc2a288b3f1316d2bf0585f3d07da2663026ff6ab2a64ab3a70a834c30d |
| data/gf05r-populations/POPULATION-MANIFEST-GF05R-V01.json | 2,711 | 33d4a4f801fed8ea61cadd50dfc707cd754aa61fbb91beb4eac981ae5e693a5a |
| data/gf05r-populations/POPULATION-MANIFEST-GF05R-V02.json | 3,080 | 6f710f19ae2765c929228cb07c3d3b01b3e62a506a4b732fcbd92df6f3116463 |
| sources/orraenix-agora/SOURCE-PINS-V01.json | 2,220 | 34d16f91890c8a55430dfd4b0a245b33d46c7edf85c980eda167159c507b2e07 |
| results/GF05R-COMPUTATIONAL-RECEIPT-V01.json | 83,229 | d77c038b9df0e5b8fb34397768d289386e7dfd5584b2209247822bcd092e0c0f |
| results/GF05R-COMPUTATIONAL-RECEIPT-V02.json | 83,244 | fac719da8baa6c909cd0b1c5fe9e224e32a49fce2c8cc9f5a8108e391128c8e5 |
| results/GF05R-INDEPENDENT-PARITY-RECEIPT-V01.json | 10,087 | 8d5191d7bf638e399e0982505a6eb865fced536cfb5855a0fe8b93ac81413e5b |
| results/GF05R-RUNTIME-RESOURCE-RECEIPT-V01.json | 1,333 | 0d491e1e6e4e94566536088512dbd22d72108fe962eb323c91371963bc6c15dd |
| results/GF05R-HOST-RESOURCE-OBSERVATION-V01.json | 1,963 | 872670bca746db3ffb20140e9a9c5f26d1935fb5e893d086932df8f94d8c73dd |
| results/GF05R-WORKSPACE-TEST-RECEIPT-V02.log | 7,731 | 186e252a4a91e4a7e8f76b5e118bf80e9c70441807ac2cacdd00d460bfdf314a |
| results/GF05R-WORKSPACE-TEST-SUMMARY-V01.json | 380 | 302c5ad4b01b19deaf9288f41ee5cf05f056e7798cba5898ed0fe581295acde3 |
| results/GF05R-ATTEMPT-LOG-V01.md | 1,825 | 972d87a0c283276512c7faba4c17acd9607ebc50488d17fe019db1fbbf312064 |

Standalone local inventory artifact: results/GF05R-ARTIFACT-INVENTORY-V01.json  
Inventory file SHA-256: ef40aed4f842774127b1454829ae7f260529b1b9c9dd304a261621c3ac941bce  
Inventory file size: 3,709 bytes
