# GR-04R checkpoint v1: record

| Item | Value |
|---|---|
| Archive | `out/GR04R-CHECKPOINT-v1.zip` (not committed to git) |
| Bytes | 5,441,832 |
| SHA-256 | `1bc26a63e52cc6b20018bcd39f3ecdfad61157939275501337e15314b81a0608` |
| Files | 1,327 |
| Source commit | `200e350c` |
| Frozen identities | K0 = `2106f34e`; GR-04 workspace = `818cd610` |
| Toolchain | rustc and cargo 1.96.0, Windows 11 x86_64 |

Rebuild: check out `200e350c`, then `python -I -B build_checkpoint.py <new-staging-dir>`. A second build on the same machine gave identical bytes.

## Checked before release

The archive was extracted into an empty directory and `reproduce.py --full` was run with an empty Cargo home:

- 1,326 files matched the manifest; no crate was downloaded.
- All tests passed; the mathematics check reported no failures.
- 54,304 receipt rows were regenerated: none missing, none different in any non-timing field.
- A one-byte edit was detected by `verify_checkpoint.py`.
- No user name, e-mail address, local path or key outside `vendor/` (checked by the builder).

This shows the checkpoint reproduces on the originating machine from a clean copy. It has **not** been run on another machine or operating system.

No licence file is included: the repository has none, so terms for the receiving lab are the owner's to state.
