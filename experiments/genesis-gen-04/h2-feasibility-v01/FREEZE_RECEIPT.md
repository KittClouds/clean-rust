# GEN-04 H2 feasibility candidate freeze

**Freeze state:** candidate and qualification contract frozen before independent synthetic qualification  
**Canonical executable changed:** no  
**Prospective input consumed:** no  
**Frozen:** 2026-11-28

## Frozen identities

| Artifact | SHA-256 |
|---|---|
| `PREREGISTRATION.md` | `6292F5C7FDBDDC990F8355DEE93F32664EE36071CBD4914E470D455A8202DFC9` |
| `Cargo.toml` | `FA1B5DF9E2084269C3B0B45E976A810C94D970C2B11A6688598222FEC47726D8` |
| `Cargo.lock` | `90275115822F6643A1F5026099C78E8DA460263257042EE8E8F83BFD89649735` |
| `src/main.rs` | `B0DB76D0B6B4B429E00B02C61C05209494D01BB5F38D19705A5F7FC2CCA5C506` |
| Release binary on `D:\phoenix-target-overgraph\gen04-h2-feasibility-v01\release\gen04-h2-feasibility-v01.exe` | `809C08A03440391A8F6A39F6F25244B4308214D427487AB18F0D63E521953BC5` |
| Development-only smoke result | `24E481D29F9276D65B6CD186D2C2C8F5450E2C0B6EB8196C9D59FE13C5AB0785` |

## Pre-qualification checks

- Standalone crate; no dependency on `gen_04_qual` or the frozen V02.1 runner.
- `cargo test --offline`: 5 passed, 0 failed.
- Release smoke: 32 fixtures x 20 replications; 1.775 seconds measured by harness.
- Smoke seed stream is disjoint from qualification seeds using the preregistered XOR mask.
- Qualification command: `cargo run --release --offline --manifest-path experiments/genesis-gen-04/h2-feasibility-v01/Cargo.toml --target-dir D:\phoenix-target-overgraph\gen04-h2-feasibility-v01 -- --qualify`.
- Qualification is fixed at 1,000 independent replications for each of the 32 frozen fixtures.

Any source, threshold, fixture, seed, confidence allocation, or acceptance-gate change after this receipt invalidates the qualification identity and requires a new version with independent seeds.
