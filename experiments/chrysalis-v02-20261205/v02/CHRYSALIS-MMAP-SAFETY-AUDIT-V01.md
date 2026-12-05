# CHRYSALIS-MMAP-SAFETY-AUDIT-V01

Finding addressed: **F7** (safe public constructor wrapped `unsafe { Mmap::map }` over a file the crate
does not control). Directive section: CH-03, §11.

## Unsafe surface in V02

| Location | Kind | Contract |
|---|---|---|
| `core::persisted_from_mmap` | `pub(crate) unsafe fn`, with one `unsafe` block carrying a `SAFETY` comment | caller guarantees the file is not modified while the mapping lives |
| `IncrementalFstSet::from_persisted_mmap` | `pub unsafe fn` | as above; documented under `# Safety` |
| `IncrementalFstMap::from_persisted_mmap` | `pub unsafe fn` | as above; documented under `# Safety` |

No other `unsafe` appears in the crate.

## Change from V01

- V01: `from_persisted_mmap` was a **safe** `pub fn` that mapped a file it did not control. Any caller
  could trigger undefined behaviour without writing `unsafe`. This was F7.
- V02: the public constructors are `unsafe fn`. Callers must write `unsafe` and accept the contract.
- V02 adds `from_persisted_file`, a safe constructor that **copies** the file into owned bytes. It
  has no file-stability requirement and is the recommended path.

## Lifetime of the contract

The mapping is held by `Arc<Mmap>` inside `FstBytes`. Every clone of the base handle shares it:
streams and checkpoints taken from a mapped container are clones. So the no-modification requirement
holds until **all** of them are dropped, not only the container. A rebuild replaces the base with
owned bytes, after which the file is no longer referenced.

## Call sites

| Site | Treatment |
|---|---|
| `tests/e2e.rs::mmap_round_trip` | `unsafe` with a `SAFETY` comment: the file is written, then only mapped |
| `examples/demo.rs` | `unsafe` with a `SAFETY` comment: nothing modifies the file during the demo |
| `tests/v02_contracts.rs::from_persisted_file_copies_the_file` | safe path; rewrites the file after load and checks the copy is unaffected |

## Residual

The crate cannot enforce the file-stability requirement. The safe alternative (`from_persisted_file`)
is the answer for callers who cannot guarantee it.
