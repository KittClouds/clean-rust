# ROB-03C Preregistration v01 (C1 instrument freeze)

Status: instrument frozen at C1. Scope: structural attention (NAMR) decision for the 18+6 allocation question, from C0 through scientific disposition. No canonical promotion. No change to native scoring, K_A, K_R, eligibility, packing, query rewriting, reserve-size sweeps, C128 adoption, or K_R/K_A/native-scoring changes. Parent `gen-engine-scale-w1` unchanged.

Contract for pre-depth observation: `ROB03C_PREDEPTH_CONTRACT_V01.md`. C0 gate: `ROB03C_C0_INTEGRITY_RESULTS_V01.md` (passed).

## 1. Instrument (frozen)

Builder: `analysis/rob03c_build_instrument.py` (seed 20261203; development controlled seed 20261204). Imports the frozen ROB-03A helper functions; does not modify them.

| Partition | Root kind | Roots | Queries | Source |
|---|---|---|---|---|
| development | controlled | 4 (`ctrl-development-01..04`) | 204 | synthetic, C1 generator, seed 20261204 |
| development | natural | 2 (`nat-development-rfc2000-const-generics`, `nat-development-arxiv-2409.15472v1`) | 52 | ROB-02B B1 development pilots D1 and D2 (exposed; mechanism verification only) |
| fresh-audit | controlled | 4 (`ctrl-fresh-audit-01..04`) | 204 | synthetic, C1 generator, seed 20261203 (never run before) |
| fresh-audit | natural | 4 (`pep0518`, `pep0621`, `python-whatsnew311`, `rfc3986`) | 208 | ROB-02B B1 Fresh utility-audit roots, seeded draw among the 10 unused |
| control | boundary | `boundary-width` (8 queries, reused unchanged from ROB-03A) | 8 | width and refusal controls |

Total: 676 queries, 15 worlds.

Freeze hashes (`instrument/rob03c_instrument_sha256_v01.json`):
- `rob03c_worlds_v01.json` `a87940943a086b2e2e34c194491fc0ba56a065fb11e9b02ea33a3ca3fc95dfb9`
- `rob03c_ledger_v01.json` `d5e6508e111652dafff83cab4e3be127ed0b83521650a6c637f597cfb782c574`
- `rob03c_exposure_v01.json` `513290ef95134949e16e0c86204a90d3cf1f2a9953143324a3942fb5ee1787a8`

Exposure check (`instrument/rob03c_exposure_v01.json`): none of the ten unused Fresh roots is referenced by any ROB-02A, ROB-01*, ROB-00A, ROB-03A or ROB-03B track file. ROB-03A used six Fresh audit roots (`arxiv-2107.03374`, `cargo-semver-compat`, `pep0594`, `pep0632`, `rfc1210-impl-specialization`, `rfc1598-gats`), which are excluded from fresh-audit natural. Grading exposure: B1 passage-level grades exist for all 16 Fresh roots (declared limitation).

## 2. Controlled-root design change (C1, before freeze)

The ROB-03A controlled generator produced roots where K_R = 24 bound in at most 1–2 queries per world (ROB-03A and the first C1 draft). ROB-03C requires controlled roots that bind K_R with more than 24 admitted candidates. The generator therefore adds 30 partial-term passages per root (each contains exactly one of the query terms A, B, qa; labelled context, grade 1, by construction). Judgments of strong passages are unchanged in kind. This is a declared deviation from the ROB-03A generator, not a change to the parent.

Binding evidence (`raw/ROB03C_C1_PROBE_OBSERVE_ON_V01.json`, observe-on build): controlled roots, 45–47 of 51 queries per world have admitted > 24 (max admitted 48–56).

## 3. Deviations (declared)

1. Development natural roots: 2, not 4. ROB-02B B1 has only two development pilots (D1, D2). No further development natural roots exist.
2. Fresh-audit natural roots: 4 of the 10 unused Fresh roots, drawn by a seeded draw. The draw changed after the controlled-generator change (the RNG state changed), so the first-draft set (`cargo-specifying-dependencies`, `pep0518`, `rfc3986`, `whatsnew312-deprecated`) was superseded. Exposure disclosure: the C1 binding probe ran the engine's admission stage (`acquire_score` only: admitted-candidate counts, no grades, no outcome metrics) on the queries of both the first-draft and the frozen fresh-audit natural roots. No judgment, score or delivered-set output was inspected for any fresh-audit root. The frozen draw is the one used for C2 onward.
3. Controlled-root generator changed (section 2).
4. Development controlled roots regenerated under the C1 generator (ROB-03A development controlled roots not reused, because they did not bind K_R).
5. Root count is 14 instrument roots plus the boundary world, not 16. The shortfall is item 1.
6. Grading exposure of the fresh natural roots (limitation, item in section 1).

## 4. Gates (preregistered; applied in C2 to C5)

- Continuation gate (C2 → C3): at least two development roots with positive oracle recovery under G_STRONG and bounded headroom U_BOUND.
- Observation gate (C3): at least two development roots with positive observable marginal contribution (pre-depth observation adds information beyond native scoring).
- NAMR gate (C4): proceed only if both gates pass on development roots. Fresh-audit results are reported with the same gates and do not change the gates.
- Disposition: if any gate fails, record the stop condition and do not implement NAMR.

## 5. Status at freeze

- C0: passed.
- C1: instrument frozen (this file and the instrument hashes above). Probe run complete.
- C2–C5: not yet executed.
