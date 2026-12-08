# GR-01 · Implementation checkpoint 01 (2026-12-08)

**Scope:** A1 (construction registry, typed templates), and a first implementation of A2 and A3 (transduction, composition, scope, ambiguity). Development only. No hypothesis is evaluated and no terminal population exists.

**Entry boundary:** GR-00 `GR00_SISA_K0_ENGINEERING_QUALIFIED`, kernel frozen at `2106f34e`, consumed unchanged.

## State

| Item | Where |
|---|---|
| Crate | `grimoire-construction/` (dependencies: `grimoire-k0`, `serde`, `serde_json`) |
| Construction bank, 21 constructions | `GR01-CONSTRUCTION-REGISTRY.json` |
| Development tests | `grimoire-construction/tests/bridge.rs`, 8 tests pass; clippy and fmt clean |

Reproduce, from `grimoire-construction/`: `cargo test --release`.

## Differences from the A0 contracts

1. Templates name their lambda variables (`give`, `var`) instead of the fixed `Subject` and `Bound(i)` terms. Binders are unique numbers renewed on every copy, not de Bruijn indices. They are still named only by the renderer.
2. `opt` supports only the "no effect" case. Named template switches are not implemented; no construction in the bank needs one.
3. Declared guards are `role_type` and `concept_exists`. Predicate existence and domain existence are checked by K0 validation, capture completeness by the matcher, generation by the entry point.
4. A construction's `support` is a list of example sentences; author and date are in version control.
5. A predicate occurrence carries its form tag in `anchor`.

## Not yet done

- Fixtures from section 12.2 not yet covered: a `FIND` or quantifier case for every limit, the program-node, depth, chart and final-candidate limits.
- Execution in evidence worlds (conformance harness).
- A4: baselines, defect injection D01 to D10, ablations.
- A5 and A6: generator, gold, scorer, freeze, terminal run, measurements, consumer guide.

The 8 tests passed on their first run after one dependency-feature build error. They were written by the same agent as the code, so they show that the code does what its author intended.
