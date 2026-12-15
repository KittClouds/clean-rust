# GE-03I Dependency Closure Audit v01

## Method

Inspected the locked workspace dependency closure, not lockfile size:

```text
cargo tree --locked --offline -p genesis-compose -e normal
cargo tree --locked --offline -p genesis-compose -e normal,build
cargo tree --locked --offline -p genesis-inspect -e normal
cargo tree --locked --offline -p genesis-inspect -e normal,build
cargo tree --locked --offline -p genesis-inspect -e all
```

The captured command outputs are under `receipts/ge03i-a001/`. The first Inspector tree attempt before its lock entry was generated is preserved as a failed audit command; the final tree uses the updated lockfile and no network resolution.

## Findings

The inherited `genesis-compose` normal/build closure includes the existing Phoenix structural and workspace adapter crates. The proposed Inspector normal closure reaches those same Phoenix producer/workspace/scene-contract crates through the existing path dependencies, plus the GENESIS crates, serde/serde_json, SHA-256, and BLAKE3. The workspace lockfile grew when the Phoenix composition adapters were introduced, but lockfile byte size is not evidence of runtime reachability.

Exact package-name inspection of the captured normal and build trees found no SQLite, ONNX Runtime/ORT, WGPU, Naga, or Ash dependency in the Inspector executable closure. No new runtime model or database stack was introduced for the Inspector. Phoenix workspace/scene dependencies are inherited and reachable; they are not development-only merely because the executable is read-only.

The full lockfile can contain packages used by other workspace members, test targets, examples, optional features, or unrelated experiments. Those entries are not attributable to `genesis-inspect` without a reachable edge in the selected tree. Feature and target closure must be repeated after any manifest or feature change.

## Lock integrity

The Inspector path dependencies and its package member were added in the isolated GE-03I workspace. `Cargo.lock` was regenerated offline; no inherited parent workspace lockfile was edited. Final lock digest and reference source identities belong in `GE03I-REFERENCE-MANIFEST-V01.json` after sources stabilize.

## Qualification limit

This is a dependency-reachability audit, not a binary-size, startup, memory, or lifecycle measurement. Those broader economics remain part of GE-05.
