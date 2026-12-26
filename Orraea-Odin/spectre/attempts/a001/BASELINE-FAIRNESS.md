# SPECTRE · `spectre-a001` Baseline Fairness Audit

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

## 1. Exact Query-Matched Comparisons (`SP-A001-BASELINES.csv`)

Every comparator receives identical query count `q` and exact rational probability accounting (`fractions.Fraction` checked in `verify_sp.py`).

| Task | System | Queries `q` | Exact Fraction | Percent |
| --- | --- | ---: | --- | ---: |
| `bell_4state` | `spectre_vbell` (`H0 o CX01`) | 1 | `4/4` | `100.0000%` |
| `bell_4state` | `classical_z_only` | 1 | `2/4` | `50.0000%` |
| `grover_n3_it1` | `spectre` | 1 | `25/32` | `78.1250%` |
| `grover_n3_it2` | `spectre` | 2 | `121/128` | `94.5312%` |
| `grover_n3_it3` | `spectre` | 3 | `169/512` | `33.0078%` |
| `grover_n3_it2` | `classical_strict` | 2 | `1/4` | `25.0000%` |
| `grover_n3_it2` | `classical_plus_guess` | 2 | `3/8` | `37.5000%` |
| `grover_n4_it1` | `spectre` | 1 | `121/256` | `47.2656%` |
| `grover_n4_it2` | `spectre` | 2 | `3721/4096` | `90.8447%` |
| `grover_n4_it3` | `spectre` | 3 | `63001/65536` | `96.1319%` |
| `grover_n4_it4` | `spectre` | 4 | `609961/1048576` | `58.1704%` |
| `grover_n4_it3` | `classical_strict` | 3 | `3/16` | `18.7500%` |
| `grover_n4_it3` | `classical_plus_guess` | 3 | `1/4` | `25.0000%` |

## 2. Honest Physical Wall-Clock Split (`SP-A001-TIMING-SIDECAR.json`)

| Workload (`n=4`) | Measurement | Note |
| --- | ---: | --- |
| `n4_classical_cheap_oracle_ns` | `0 ns` | Below `1 ns` clock quantization (classical wins overwhelmingly) |
| `n4_spectre_grover_3it_ns` | `662 ns` | Full `16`-amp exact state evolution overhead |
| `n4_classical_expensive_1000_ns` | `21,607 ns` | Classical linear scan with `1,000`-iter synthetic oracle cost |
| `n4_spectre_expensive_1000_ns` | `6,019 ns` | `3.59×` faster **only** under synthetic expensive-oracle query dominance |

## 3. Scope & Fairness Guardrails

- `SPECTRE` executes classically on CPU; it establishes exact dyadic amplitude evolution and query-complexity reference fidelity, **not** physical quantum advantage.
- `V2-II` non-destructive copy probes (`probe := s`) exploit software cloning of the `64 B` register (valid for classical software simulation, explicitly disallowed as a physical no-cloning claim).
- All wall-clock timings live in isolated sidecars (`SP-A001-TIMING-SIDECAR.json`, `SP-V2-SCALING-SIDECAR.json`) and never contaminate deterministic functional receipts.
