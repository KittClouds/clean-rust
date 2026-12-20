# GR-01 · Amendment 01: verb form on properties (2026-12-08)

Owner approval: "Yes, fix it", in reply to the A4 finding. Amends `GR01-CONSTRUCTION-CALCULUS.md` sections 1, 3 and 6. Made before any terminal freeze.

## Rule

- A property has a verb form: `finite`, `base` or unknown.
- A construction may declare the form it builds: `fixed`, or `of` a list of captures. Captures with different known forms do not match.
- A `sub` item may require a form. `s.wide-exists` also requires a finite predicate.
- An unknown form fits any requirement, so a recogniser that omits form tags gets the earlier, looser behaviour.

| Construction (now version 2) | Builds | Requires |
|---|---|---|
| `vp.active` | the predicate's form | |
| `vp.passive`, `vp.category`, `vp.neg.be` | finite | |
| `vp.neg` | finite | base |
| `vp.and`, `vp.or` | the common form | |
| `s.clause`, `act.find.who` | | finite |
| `act.ask.yn` | | base |
| `s.wide-exists` | | finite predicate |

## Result after the change (`runs/dev-a4-002/`)

- Construction method 211/211 on the same development cases, including the probe, previously 0/6. The probe motivated the fix, so this is regression evidence and not generalization.
- Baselines unchanged: lookup 53/211, positional 51/211.
- 11 tests pass; clippy clean; control passes and D01 to D10 are detected.
- The role-map ablation moves from 177 to 183 because the probe now passes there.
- `defects-attempt1-control-did-not-compile.json` is a failed attempt: one test lacked the new field. It detected nothing.
