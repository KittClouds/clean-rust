# GR-03 · Closeout Addendum 01 (Owner Decision & Bound Clarification)

- **Authorization:** `OWNER_DECISION__GRIMOIRE__GR03__SCOPED_QUALIFICATION`
- **Disposition retained:** `QUALIFIED` within the demonstrated experimental envelope (`0a9dbcd8`, `RESULTS.md`, `GR03-CLOSEOUT.md`, `manifests/terminal/*`, and all receipts preserved unchanged).
- **Pre-freeze amendment accepted:** `GR03-AMENDMENT-01-PRE-FREEZE.md` (predicate carrier overlay, filtered primary `base_bank`, separate `full_bank` coexistence diagnostic, and declared representational restrictions).

## 1. Recorded Limitations

1. **Supplied interface in P0:** The `Property` result category is supplied by the `P0` condition rather than induced.
2. **Carrier adapter:** Native GR-01 application uses the declared per-candidate `Carrier` overlay (`grammar::overlay`).
3. **Experimental separation of banks:** Primary transfer (`base_bank`, `Category::Predicate`-free) and full-registry coexistence (`full_bank`) are separate experimental conditions.
4. **Unseen-family coverage:** Five expressible held-out families (`F05`, `F07`, `F08`, `F11`, `F12`) account for the `33 / 33` successful unseen-family trials (`F09` verb-initial and `F14` ternary remain non-expressible under `P0` and binary captures).
5. **Unsupported representations:** Repeated-variable (`F13`) and ternary (`F14`) publication remain unsupported.
6. **Out-of-space mimicry:** World-indistinguishable out-of-space `mimic` predicates (`8 / 16`, 95% CI `[0.247, 0.753]`) remain unresolved by observational falsification.
7. **Memory boundary:** Measured whole-process peak working set (`973,479,936` bytes, `~928.4 MiB`) includes the experimental oracle and its 256 trial world stores.

## 2. Clarification of the Information-Theoretic Observation Bound

Original terminal summaries (`RESULTS.md` §3.2, `GR03-TERMINAL-RUN-SUMMARY.md` line 24) reported pooled `mean 2.33` (max `10`) observations to first singleton alongside `ceil(log4 32) = 3` without modifying which underlying bounds apply to each regime. The exact per-regime bounds and observed terminal distributions from `receipts/terminal-a001/GR03-TERMINAL-RUN.json` (`160` `IDENTIFIED` trials) are:

| Stratum / Regime | Hypothesis space `n` | Minimax 4-valued lower bound `ceil(log4 n)` | Observed first-singleton `n_trials` | Observed mean | Observed max |
|---|---|---|---|---|---|
| `GR03-S` (all strata, program supervision) | `1`-step structural | N/A (program label directly supplied) | `76` | `1.00` | `1` |
| `binding` `D` (`1` predicate x `2` orientations) | `2` | `1` | `24` | `1.33` | `3` |
| `pattern` `D` (`1` predicate x `2` orientations) | `2` | `1` | `12` | `1.17` | `2` |
| `joint` `D` plain (`16` predicates x `2` orientations) | `32` | `3` | `18` | `4.00` | `6` |
| `joint` `D` operators (`Atom`/`Not`/`And`/`Or`) | `1,120` canonical / surface | `6` | `8` | `6.75` | `10` |
| `spurious` `D` (`late` split after demo 5) | `32` | `3` (passive split at #6) | `16` | `6.00` | `6` |
| `out-of-space` `D` (`mimic`) | `32` | `3` | `8` | `3.88` | `8` |

Key clarifications:
- `ceil(log4 n)` is a worst-case active-identification lower bound for 4-valued (`UNKNOWN`/`SUPPORTED`/`REFUTED`/`BOTH`) denotation queries over `n` distinct candidates; passive random worlds need more queries on average (`4.00` for `n = 32`; `6.75` for `n = 1,120`).
- `ceil(log4 32) = 3` applies specifically to plain `joint` (`D`, `n = 32`), whereas `joint/operators` has `1,120` canonical templates (`ceil(log4 1120) = 6`, accounting for the `max = 10` tail) and `binding`/`pattern` have `n = 2` (`ceil(log4 2) = 1`).
- `GR03-S` supplies full canonical programs in each demonstration (`mean = 1.00`) and is not bounded by 2-bit denotation entropy; `Applicability` observations (`45` total) are boolean (`1` bit) and excluded from demonstration generalization.

## 3. Freeze & Authorization Boundary

- **Frozen dependencies:** `GR-00` through `GR-03` (`0a9dbcd8`, `GR03-SOURCE-MANIFEST.sha256`) are preserved unchanged as frozen dependencies.
- **GR-04 status:** GR-04 scientific research and mathematical design may proceed; any GR-04 implementation requires its own prospective design and explicit Owner GO.
- **Repository boundary:** No reopening, optimization, additional qualification cycle, push, merge, or tag is performed.
