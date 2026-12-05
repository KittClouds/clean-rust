# BANK-08 — Developmental World Bank

**Status:** 08A–08E instrument build sequence completed at reference/contract level. No learner or cross-architecture result is claimed.

BANK-08 is a proposed common measurement instrument for computational development, not a common model architecture and not an extension of BANK-07 rows. Its focal object is an experience-dependent mechanism state `p_t` and the behavior it enables:

```text
public experience e_t -> mechanism update p_(t+1) -> task behavior F(x, p_(t+1))
```

The first implementation is deliberately an enumerable GF(2) rule-acquisition kernel. It tests identifiability and acquisition witnesses exactly before a curriculum factory or model comparison exists.

## Build sequence

| Stage | Responsibility | Status |
|---|---|---|
| 08A | Exact developmental algebra: finite GF(2) worlds, public twins, identifiability, acquisition witnesses | Passed reference-kernel checks; see `08A/RESULT-v01.md` |
| 08B | Procedural curriculum factory with fresh seeds and structural controls | Passed 48-family in-memory smoke; see `08B/RESULT-v01.md` |
| 08C | Causal freeze/reset/restore/exchange/reversal probes | Validator passed; no mechanism execution; see `08C/RESULT-v01.md` |
| 08D | Operational transition-world projection | 48-family in-memory smoke passed; this reuses 08B data and is not generalization evidence; see `08D/RESULT-v01.md` |
| 08E | Architecture-neutral participant interface and receipt contract | In-process conformance passed; no external architecture enrolled; see `08E/RESULT-v01.md` |

Each stage receives its own versioned contract, tests, and result receipt. Later stages do not rewrite earlier stage results. Every build used an isolated target directory on `D:` because `G:` was not mounted in this session; source remains on `C:`.

## Boundaries

- BANK-01 through BANK-07 remain read-only historical instruments.
- Bank-03 already proposed capability acquisition. BANK-08's distinct target is mechanism change under exposure, with causal trajectory interventions; it must not merely rename a decision curriculum.
- The 08A solver is an evaluator/reference, not a learner and not evidence of acquisition by a participant.
- No model is trained, no contender is tuned, and no claim of human or cross-architecture generalization is made by this kernel.
- Latent truth, public experience, predictions, and evaluator-only witnesses are separate types in the API and must remain separate in any serialized factory.

## Current verification

See each stage's versioned contract and result receipt. The sequence produced exact reference/instrument checks, not a model experiment or a BANK-08 qualification claim. Results and failures remain bounded to their declared stage fixtures.

## Library handoff

The current session exposes only read-only Library tools and has no managed Worker write connection in its process environment. No Library registration is claimed. `scripts/Register-Bank08Evidence.ps1` is a dry-run metadata inventory; `-Register` fails closed rather than using the legacy artifact-only CLI as a substitute for the Worker route.
