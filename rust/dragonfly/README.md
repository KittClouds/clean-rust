# Dragonfly I

Independent literal recognition for Kammi: a dependency-free Aho–Corasick kernel, an Alex-compatible surface
layer, and a Chrysalis-backed lexicon store with coherent generation publication.

Version 0.1.0 · terminal disposition `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED` · not published to any registry.

| Document | Purpose |
|---|---|
| [DRAGONFLY-PRODUCTION-GUIDE.md](DRAGONFLY-PRODUCTION-GUIDE.md) | Build, test, use, operate |
| [DRAGONFLY-PRODUCTION-CONTRACT.md](DRAGONFLY-PRODUCTION-CONTRACT.md) | What is promised, measured, and excluded |
| [DRAGONFLY-CHANGELOG.md](DRAGONFLY-CHANGELOG.md) | Release history and known limits |

Qualification record: `../../experiments/dragonfly-aho-v01/`. Start with
`release/DRAGONFLY-I-OWNER-HANDOFF.md`.

## Crates

- `crates/dragonfly-aho` — kernel (no dependencies, `#![forbid(unsafe_code)]`).
- `crates/dragonfly-alex` — Alex-compatible surface adapter (depends on the kernel).
- `crates/dragonfly-chrysalis` — lexicon store, generations and publisher (depends on the kernel, the adapter, and the
  protected `rust/incremental-fst`).

## Quick check

```powershell
cargo test --workspace --locked
```

Toolchain: Rust 1.96.0, pinned in `rust-toolchain.toml`.
