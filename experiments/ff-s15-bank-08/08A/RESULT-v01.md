# BANK-08 08A Exact Algebra — Result v01

**Disposition:** `PASS_REFERENCE_KERNEL`; 08A instrument checks pass. This does not qualify a learner or close later BANK-08 stages.

**Run identity:** `bank08-08a-reference-v01-attempt-02`  
**Date:** 2026-12-02  
**Source root:** `C:\code land\clean-rust\experiments\ff-s15-bank-08\08A`  
**Build target:** `D:\phoenix-target-overgraph\bank08-08a`  
**Toolchain:** Rust stable, offline, no third-party dependencies.

## Measured fixture

- Dimension: 8 latent Boolean coefficients.
- Support experiences: 16.
- Independent constraint rank: 4.
- Compatible latent rules under the stated uniform prior: 16.
- Uniform-query Bayes-optimal expected accuracy, including the zero query: 0.53125.
- Public twin probe before acquisition: 8 compatible rules predict 0 and 8 predict 1; exact attainable accuracy is 0.5.
- After revealing the probe's label: rank rises from 4 to 5, compatible rules fall from 16 to 8, and the probe becomes identifiable (8 compatible rules predict the observed label, 0 predict the alternative).

The twin contrast is an identifiability boundary: the public support history is shared, the hidden rules differ in a support-null direction, and the evaluator probe separates them. A learner that has only the public history cannot be expected to resolve this before the probe is observed.

## Verification

- `cargo test --locked --offline`: **8 passed, 0 failed**; includes exhaustive small-system comparisons, reference-case values, twin preservation/disagreement, acquisition witness, invalid-system rejection, and the 63-bit boundary.
- `cargo clippy --all-targets -- -D warnings`: passed.
- `cargo fmt -- --check`: passed.
- No model training, corpus build, benchmark selection, or protected evaluation access occurred.
- The first locked test invocation correctly failed closed because the new crate had no lockfile. A dependency-free lockfile was generated offline; attempt 02 then passed. The failed invocation is retained here rather than erased.
- Environment note: `G:` is not mounted in this session. The source remains in the `C:` workspace and test artifacts were written to the existing isolated target directory on `D:`. No drive mapping was created.

## Bound identities

SHA-256 values are lowercase-normalized for presentation.

| Artifact | SHA-256 |
|---|---|
| `CONTRACT-v01.md` | `df70b25d9c0610ed3c0ef16e1601de95f951dcf42d0703cd567772ee899564fb` |
| `Cargo.toml` | `4ea60fd51c63b39f221188e59b36840923f2474ef5bc57d62db30442a232f498` |
| `Cargo.lock` | `d8f2264930afb016600f0712e65d3183cc587ebc9352b7ed245a0c507ca26fb1` |
| `src/lib.rs` | `18d1d73e46aa3708e9b836588c17927115d348a2ebddf8e812bdadd2f3fc14b3` |
| `tests/exact_algebra.rs` | `4b08562ef8d6b21821e3ed6c37776936ab0995ebe99ab94b43723ae06d99c0c8` |
| Test executable `exact_algebra-ad72b8a8a49d1a4c.exe` | `b82d5924fc17d635ffe99490920583e2d6b1f22ab17f0b65d1401cd6407e0fb0` |

## Next stage gate

Proceed to 08B only by adding a fresh-seed procedural curriculum with exact rank controls, public/evaluator separation, disjoint support/query inputs, predeclared opportunity/neutral/adversarial/boundary families, and an independent enumerating oracle. No contender results may influence generation or admission.
