# MONOLITH IV-G3B Cartographer — Native CT1 Closeout Addendum V01

**Classification:** append-only developmental evidence supplement  
**Directive:** `MONOLITH-IV-G3B-CARTOGRAPHER-V01`  
**Directive SHA-256:** `138b4722a368a8a21cdc3c7880922fa9f700e05bdb67b55c707b2ea80a373bc1`  
**Pre-timing lock SHA-256:** `2dd543db9f724b367a83797a2b921a287bc8c5661c1730f3fb13fbf36ccc218b`

The Owner's latest attached directive hashes identically to the directive bound in the frozen pre-timing lock. The existing CT1 work is therefore the execution of this exact commission; it is not a new timing attempt or a changed treatment. This addendum supplements, and does not rewrite, `CT-NATIVE-CLOSEOUT-V01.md`.

## Additional exactness controls

The unchanged CT1 EF implementation was compiled directly into a test-only harness. Its five source unit tests plus two supplemental controls passed **7/7**. Coverage includes empty and partial populations, zero-width dense lists, cross-word values, strict monotonicity, duplicate and out-of-universe inputs, invalid descriptor width, upper-bit population mismatch, and concatenated list boundaries. The harness did not modify the candidate crate or any locked binary.

A separate integration probe built the unchanged CT1 library on deliberately unsorted source rows with external IDs `9001`, `7`, `5000000123`, and `42`. The independent oracle sorted the source identities to internal ordinals and predicted the `quartz` posting identities `[42, 9001, 5000000123]`. The decoded posting stream and native query output matched that oracle; **1/1** probe passed. This demonstrates a sparse, unsorted mapping including a `u64` identity above the internal `u32` ordinal range. It is a bounded synthetic control, not qualification of every possible external-ID scheme.

The CT1 representation is in-memory and has no serialized-stream loader. Consequently, truncated serialized lower/upper streams and invalid serialized select metadata are not reachable input cases for this implementation; no select metadata exists. Construction and decoded-state invariants are checked by the implementation and the listed tests. Artifact/source binding is provided by the frozen source/executable lock, not by the EF channel itself.

## Conditional access branches

CT-01 observed **838** selected list openings and **17,032,780** identifier visits across 160 diagnostic queries, with **zero** native select, seek, or membership calls. Thus CT1-S sequential cursor traversal was exercised; CT1-R navigation acceleration and CT2 access-oriented codecs were not justified by observed native operations and were not implemented. Isolated identifiers-per-second throughput was not measured; retain it as an unresolved operation-level economic measurement. The locked end-to-end latency results remain the decision evidence and are not changed by this addendum.

## CT-06 structural handoff and model reconciliation

`evidence/raw/CT-06-ATLAS-HANDOFF-V02.json` streams the verified predecessor per-term records and records the 100K structural model and future measurement schema. Its input is `D:\genesis-monolith-nav-scrooge-20261204\output\SCALE100K-P2-atlas-reference-r01.json.terms.ig01m.jsonl` (38,164,280 bytes; SHA-256 `668a3912444efa836ef098c3f658787e234c3ebef129c3d0c4adeacfe6379ffb`); the population is 100,000 documents, 83,280 term descriptors, and 5,894,854 logical postings.

The explicit CT1 layout model charges 16-byte term descriptors, 64-bit word rounding, channel-global EF for lexical and stem, and raw `u32` payloads for alias, morph, and compound. It estimates **7,527,444 B** versus **23,579,416 B** of raw identifier payload, a modeled saving of **16,051,972 B**. This is 522,772 B below the predecessor atlas's 16,574,744 B all-channel payload opportunity because the present model charges the CT1 descriptor width and word alignment explicitly. Neither is a complete-engine allocation estimate.

The native full-engine allocation saving was **23,106,096 B**. It exceeds the explicit identifier-payload model by **7,054,124 B**; that residual includes implementation layout/capacity effects and is not attributed to packed identifier payload alone. The complete engine measurement remains authoritative for the native disposition.

Only the 100K rung was measured. The 250K–3M ladder, density-preserving versus fixed-rare-count predictions, discontinuity validation, and cloud execution remain future work; no larger corpus or cloud service was used.

## Preserved large local artifacts

The two CT0/CT1 P2-header sidecars remain local at their original paths. They are identical, each **180,683,061 B**, SHA-256 `c5a81b81f0f7fc104727d5fa898c6f8f4a4630cd5bc12060593c7ac1b09e0a11`:

- `D:\genesis-monolith-cartographer-20261205\output\ct0-scale100k-anatomy.json.p2-headers.ig01m.bin`
- `D:\genesis-monolith-cartographer-20261205\output\ct1-scale100k-anatomy.json.p2-headers.ig01m.bin`

They were not copied or uploaded. Their identities and original paths are recorded here; no exclusion was bypassed.

## Continuation resource ledger

After the bounded qualification and CT-06 handoff, the append-only supervisor ledger contains **60 invocations**, **13 nonzero attempts**, and **1,010.643514 cumulative supervised seconds**. All 13 nonzero attempts are preserved in logs/ledger; they are setup, compile, fixture, or test-probe failures, not successful scientific outcomes. No supervisor stop occurred. Maximum Job Object commit was **588,267,520 B** of 4 GiB; maximum sampled disk growth was **1,299,497,767 B** of 8 GiB; maximum per-invocation sampled output growth was **180,713,499 B** of 1 GiB. Disk and output figures are sampled early-stop safeguards, not hard quotas.

Continuation logs are under `evidence/raw/continuation/`; the complete machine ledger is `receipts/CT-RESOURCE-LEDGER-V01.jsonl`. The earlier CT1 source tree SHA-256 remains `b7011582d05a47ee1dcddf48bb5ad035a391bad2c84acc2ea01450383039bb7e`, and the pre-timing locked executable identities remain unchanged.

## Registration status

The primary proposed research registration is prepared under the unique run key:

`research:run:genesis-camp-iv:cartographer-native-ef-20261205-v01:a001`

Registration is metadata-only and remains proposed evidence. Its durable status is established only by the corresponding V03 Library receipt/read-back; submission alone does not promote authority or imply production qualification.
