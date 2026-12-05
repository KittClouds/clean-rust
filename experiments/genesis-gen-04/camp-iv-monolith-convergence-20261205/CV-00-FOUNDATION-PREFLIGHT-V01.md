# MONOLITH IV-G3C Convergence — CV-00 Foundation Preflight V01

**Status:** Developmental setup verified; execution not yet started  
**Directive:** `MONOLITH-IV-G3C-CONVERGENCE-V01`  
**Directive SHA-256:** `738e4e1afd0f68d523035f57c98d069a99fa4ba01084ec494ba9f2426222d531`

## Scope and preservation

The new campaign is isolated at `experiments/genesis-gen-04/camp-iv-monolith-convergence-20261205`. Predecessor campaign records, sources, binaries, timing results and the frozen Cartographer lock remain untouched. No prospective or sealed data, cloud service, paid compute or Slipstream source is in scope.

The principal representation factor is fixed as:

| Arm | Document identities | Numerical impacts | Build features |
|---|---|---|---|
| CV0 | raw ordinals | raw IEEE-754 bits | `idx_p2` |
| CV1 | raw ordinals | A1-P exact palettes | `idx_p2_alchemist` |
| CV2 | Elias-Fano | raw IEEE-754 bits | `ct1_ef` |
| CV3 | Elias-Fano | A1-P exact palettes | `ct1_ef,idx_p2_alchemist` |

All four arms use the same Cartographer CT1 source snapshot and P2 positional representation, with the same query/runtime code and the same explicit `exact_capacity` treatment. `idx_p2_quicksilver`, `qs_access_counters`, timer/counter features and Slipstream are disabled in principal builds. CV4 and CV0-S remain conditional; no clean timing has been inspected or repeated in this campaign.

## Inherited source audit

`source-convergence-common` is a byte-for-byte copy of the 61-file frozen `source-ct1-candidate` tree. Every corresponding file hash matched its source copy. The inherited tree identity is `b7011582d05a47ee1dcddf48bb5ad035a391bad2c84acc2ea01450383039bb7e`; dependency lock SHA-256 is `d5b9e16816c2a5949c0e669e78690d950b936d53a6badfc5a7897d00aabd75a0`.

The CT1 source contains both relevant feature-gated mechanisms. Its `impact_codec.rs` differs from the Alchemist A1-P snapshot only at four added calls to Quicksilver access counters; those functions are no-ops unless `qs_access_counters` is enabled, and that feature will be off in clean builds. This code-level difference is recorded rather than represented as byte-identical A1-P source. The principal exactness and timing checks will verify the actual compiled behavior.

## Frozen input identities

- SCALE100K population source: `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef`.
- Ordered posting-record source: `eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe`.
- Ordered occurrence-record source: `82fc377f6c6df792e5e1e6bbbce7ff01561a8d692ba2399404db94ec10d38552`.
- Golden output bundle: 642,261 bytes, SHA-256 `cc9613ee9ab3143bb39fc6c17d3c0d40bd2ad8170cd0fcb7ef779562719c4e8f`.
- LONGPROSE sections: 610,125 bytes, SHA-256 `4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb`.
- LONGPROSE queries: 9,213 bytes, SHA-256 `cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c`.

The owner-specified 7,120-check golden contract and both workload bindings will be verified against the new feature builds before any factorial timing. SCALE100K is seed 102; LONGPROSE is the frozen 101-section/36-query development population.

## Host and resource admission

The host is Windows x64 with 16 logical processors. At preflight, D: had 337,371,672,576 bytes free; G: had 336,445,440 bytes free. The experiment therefore uses the isolated `D:\genesis-monolith-convergence-20261205` target/output/temp roots. No historical D: output is being reclaimed or overwritten.

The campaign uses the authorized aggregate envelope: a 4-GiB Windows Job Object process-group commit limit, 8-GiB sampled disk-growth early-stop, 1-GiB sampled output-growth early-stop, and 5,400 cumulative supervised seconds. Only the memory limit is OS-enforced; disk and output are sampled safeguards. The new append-only ledger starts at zero for this distinct expedition and will track every child attempt, including failures. The existing Cargo cache is used offline and read-only.

## Current boundary

No Convergence build, corpus construction, allocation census, decoder trial or clean timing has run yet. The next action is feature-matrix build/golden qualification; any source-side diagnostics will be versioned in a separate experimental source tree while the inherited common snapshot remains preserved.
