# GR-03 · Closeout Addendum 02 (Architectural Caveats & Reporting Corrections)

- **Authorization:** `OWNER_DECISION__GRIMOIRE__GR03__SCOPED_QUALIFICATION`
- **Append-only relation:** Supplements [GR03-CLOSEOUT-ADDENDUM-01.md](./GR03-CLOSEOUT-ADDENDUM-01.md) (`db6930ff`) while preserving commit `0a9dbcd8`, `db6930ff`, `RESULTS.md`, `GR03-CLOSEOUT.md`, [GR03-SOURCE-MANIFEST.sha256](./manifests/terminal/GR03-SOURCE-MANIFEST.sha256), and all registered receipts unmodified.

## 1. Preserved Architectural Caveats

| Limitation | Preserved Interpretation |
|---|---|
| Predicate carrier overlay | Acquired constructions require an adapter (`grammar::Carrier` + `grammar::overlay`) to bind induced predicate keys into GR-01's existing `Category::Predicate` slots. |
| Filtered `base_bank` | Primary transfer runs exclude GR-01's original `Category::Predicate`-slot constructions (`vp.active`, `vp.passive`, `s.passive.inverse`, `s.wide-exists`). Full-registry coexistence (`full_bank`) was tested as a separate diagnostic condition. |
| Adapter reuse vs full-registry integration | Native construction reuse with the declared carrier adapter over filtered `base_bank` is explicitly distinguished from unrestricted integration into the complete existing GR-01 construction registry. |
| Repeated variables | Retained as hypotheses (`Prepared::Unregistrable`) during surface alignment and observational restriction so split readings are not falsely published, but cannot currently be registered into GR-01 (`UNSUPPORTED_TARGET`). |
| Ternary constructions | Outside the current binary-capture representational envelope (`captures_over_two`, `F14`). |
| Induced verb form | `Construction::form` is left unspecified (`None`), matching GR-01's unspecified-form compatibility rule; it is not acquired morphology. |
| Peak memory | Approximately `928.4 MiB` (`973,479,936` bytes) for the entire experimental process including the experimental oracle and its 256 trial world stores — not standalone learner memory. |

## 2. Explicit Append-Only Reporting Corrections

1. **Unseen-family denominator (`33 / 33`):** The reported `33 / 33` unseen-family result counts `33` eligible evaluation **trials** distributed across **five** held-out expressible construction families (`F05`: `9`, `F07`: `8`, `F08`: `8`, `F11`: `4`, `F12`: `4`), **not** `33` distinct families. The two remaining held-out families (`F09` verb-initial under `P0`, `F14` ternary) lie outside the `P0` binary representational envelope.
2. **Information-theoretic bound (`ceil(log4 32) = 3`):** The cited `\lceil\log_4 32\rceil = 3` is a **lower bound** on optimal worst-case identification depth for 4-valued active queries over `32` hypotheses under suitable assumptions, **not** a guaranteed upper bound for passive random-world sampling (or for `joint/operators` with `1,120` canonical templates where `\lceil\log_4 1120\rceil = 6`), which explains observed `first_singleton` means/maxima above `3` (`joint` plain `D`: mean `4.00`, max `6`; `joint` operators `D`: mean `6.75`, max `10`; pooled max `10`).

## 3. Freeze Confirmation

- `GR-00` through `GR-03` remain frozen dependencies. No engineering reopening, optimization, additional qualification cycle, push, merge, or tag is performed.
- GR-04 scientific research and mathematical design may proceed under their own separate design and Owner GO.
