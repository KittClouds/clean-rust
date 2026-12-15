# Tied-tail replacement qualification freeze

**Frozen before replacement qualification execution.** This supplement
replaces only the three exposed tied-tail null fixtures identified in
`QUALIFICATION_REPLACEMENT_PREREGISTRATION.md`. It does not change the
candidate inference procedures, acceptance gates, or any original v01 file.

## Frozen identities

| Input | SHA-256 |
|---|---|
| Replacement preregistration | `FE96C2B914955079DEE213500F48C31B541970AD36405AB4E482908FD9A08288` |
| Replacement runner | `5A770F64797476A471D3E45F183B48BEC686A116AD916CDB63A5A2131093792E` |
| Included candidate source `src/main.rs` | `B0DB76D0B6B4B429E00B02C61C05209494D01BB5F38D19705A5F7FC2CCA5C506` |
| `Cargo.toml` | `FA1B5DF9E2084269C3B0B45E976A810C94D970C2B11A6688598222FEC47726D8` |
| `Cargo.lock` | `90275115822F6643A1F5026099C78E8DA460263257042EE8E8F83BFD89649735` |
| Release runner binary | `AC72F45003AB7984FD1BFB1783C4309E02070A1DB9C84F74436E9F1B8AF7CCDF` |

The runner includes the frozen v01 source and calls its existing `scenario`
and `record_fixture` implementation. Qualification seeds are
`0xA7041001`, `0xA7041002`, and `0xA7041003`; 1,000 replications each.
Only synthetic data are generated. The development smoke uses disjoint XOR
mask `0x5245504C5F534D4B` and is not qualification evidence.

## Verification and execution

The standalone crate's five unit tests passed before freezing. The replacement
runner also completed its 20-replication smoke path before freezing. Build
target: `D:\phoenix-target-overgraph\gen04-h2-feasibility-v01`.

Frozen qualification command:

```powershell
cargo run --release --offline --manifest-path experiments/genesis-gen-04/h2-feasibility-v01/Cargo.toml --target-dir D:\phoenix-target-overgraph\gen04-h2-feasibility-v01 --bin qualify_tied_atom_replacement -- --qualify
```

The resulting JSON is supplemental; the original v01 qualification JSON is
retained byte-for-byte. No prospective inputs, forecasts, canonical
executables, contenders, or production services are accessed or modified.
