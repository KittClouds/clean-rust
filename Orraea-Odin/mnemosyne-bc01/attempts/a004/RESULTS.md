# MNEMOSYNE BC-01 a004

**Disposition:** completed, proposed / HOLD.

- **Inherited suite:** 18/18 a001-a003 checks retained; current package suite: 24/24 passed under Odin dev-2026-12, -o:speed -microarch:native -vet, bounds checks enabled.
- **Durability:** append-only WAL frames are flushed before sealing; crash controls cover torn tails, interior corruption, orphan .tmp, post-rename recovery, stale WAL cleanup, and active-manifest corruption.
- **Rollover:** G0-G15 sealed across 4,096 records, reopened from the manifest, and fully replay-validated with 8 shared verified-cache slots. The fixed cache and overlay budget is 9,728 bytes across rollover.
- **Retractions:** the exact root-1 prediction moves from 4/7 to 2/5 after G2->G0 retractions. G7->G5 resumes at G5 with zero reads from G0-G4; an intra-G15 query reads zero sealed chunks. 57 bitemporal cursors match the full-replay check.
- **Hot path:** 32 tracked warm cross-generation queries allocate zero bytes; the test runner reports no leaks or bad frees.
- **Wire:** newly sealed generations pass both the a001 whole-file validator and a002 positional reader using the frozen a009 chunk digest convention.
- **Determinism:** two bench runs emitted byte-identical output ($(@{schema=mnemosyne-bc01-a004-receipt-v1; campaign=ginger-kitsune-odin-lab-v01; attempt=mnemosyne-bc01-a004; authority=proposed; status=completed; scientific_qualification=HOLD; review_kind=single-agent engineering verification; compiler=Odin dev-2026-12; build_flags=-o:speed -microarch:native -vet -vet-packages:mnemosyne_bc01; bounds checks enabled; inherited_tests=; gates=; rollover=; replay=; memory=; wire=; determinism=; build_resumption=; custody=; source_manifest_sha256=dd2f8a0249f7f87bc68d0347d7bec25cb737445c1dfe5e821199a60e8e197b18; final_binaries=System.Object[]; limitations=System.Object[]}.determinism.functional_runner_sha256)). OS-cache-eligible wall times are in A004-TIMING-SIDECAR.json and are not included in the functional receipt.

Receipt SHA-256: `d09543f52e0cc011418a8fdff93470c92d42558e6b4a38c7f4ddf526d11aada2`  
Source manifest SHA-256: `dd2f8a0249f7f87bc68d0347d7bec25cb737445c1dfe5e821199a60e8e197b18`  
Read-only a007 manifest: 25b79012fca7c1ea3fe2c2a040f6cf13909b06e7a4689646bd706da90d2e601d

This is engineering verification for the bounded synthetic lifecycle. It is not a general safety proof or scientific qualification.