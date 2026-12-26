# DO-CALC-Ω-v2 — Frontier Hillclimb & Native Odin Verification

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `docalc-omega-v2`
- **Parent:** `docalc-a001` (preserved unchanged)
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0`
- **Hygiene:** `DCL_V2_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`
- **Binary:** `C:/orraea-odin-target/docalc/v2/docalc_omega_v2.exe` (`410,112` B, SHA-256 `58143c7770dff6c8c9aa3de17a9db9abfad7f3b9f689b9ea3125e7bd2443f353`)
- **Determinism:** `DCL_V2_DET_OK` (`DCL-V2-RECEIPT.json`, SHA-256 `99113c94a92de39cf89928c5f4c2c38a1f1d600779d067670021b5f0be0f50d6`)

## Python Hillclimb Lineage (`python_hillclimb/docalc_hc.py`)

- **AST watchdog:** `DoCalcFrontier: zero_float=0 | zero_div=0`.
- **HC1 Rung-3 mediation:** additive `TE=48/64 == NDE(32) + NIE(16)`; synergy `(X^M)&u1` with `M=X` gives `TE=0/64`, `NDE=32`, `NIE_rev=32`, `INT=0` (exact cancelling paths invisible to Rung-2 total effect).
- **HC2 8-SCM Balke-Pearl narrowing:** all 8 SCMs `PN=[0/16, 16/16]`; after `do(X=1, M=1)` (`sig=32/64`, `mask=0b1110011`, 6/8 survive), bounds honestly remain `[0/16, 16/16]`.
- **HC3 ANF vs Scalar (Python):** causal 5 gates (`ANF_terms=[1,1,7,2,3]`): `124.94ms -> 4.45ms` (`28.1x`); random dense 5 LUTs (`[35,32,28,33,34]`): `129.21ms -> 40.81ms` (`3.2x`).
- **HC4 Backdoor validity (`N=10` DAG):** `Z={6}` safe=`True`, mediator `M={8}` safe=`False`.
- **HC5 Hamming-shell flip parity:** `mm=0/256` random LUTs.

## Native Odin Results (`DCL-V2-RECEIPT.json`)

- **`omega01_mediation`:** `add_te=48 == 32+16`; `syn_te=0, syn_nde=32, syn_nie_rev=32, syn_int=0`.
- **`omega02_balke_pearl_8scm`:** `all8=[0,16,16,16]`, `filt_mask=115` (`0b1110011`), `after_xm=[0,16,16,16]`.
- **`omega03_eval_parity`:** `true` (Scalar == Shannon-63mux == Sparse ANF).
- **`omega04_backdoor_and_taint`:** `bd_z_safe=true`, `bd_m_safe=false`, `dreams=100`, `tainted=1`, `actual_roots=1`, `dup_hits=1`.

## Native Evaluator Tournament (`DCL-V2-BENCH.csv`, `8192` evals, single-host wall-time)

| Workload | `scalar_ns` | `shannon_ns` (63-mux) | `anf_ns` (Sparse Mobius) | Winner |
| --- | ---: | ---: | ---: | --- |
| `causal5_8192` (`ID,AND,OR3,XOR,MUX`) | `328,100` | `103,800` | **`91,300`** | **ANF** (`3.6x` vs scalar) |
| `dense5_8192` (5 random 64-bit LUTs) | `331,600` | **`100,100`** | `848,700` | **Shannon** (`3.3x` vs scalar; ANF `8.5x` slower!) |

*(Run 2 printed `causal_ns=393300/132100/107700`, `dense_ns=389900/131700/772800` — same exact ranking.)*

## Scientific Discovery & Honest Negative Finding

- **Python-to-native inversion:** In Python, Sparse ANF beat scalar even on random dense LUTs (`3.2x`) because CPython loop overhead dominates. In native `-o:speed` Odin, Sparse ANF **loses badly** on random dense LUTs (`2.0-2.6x` slower than scalar, `5.9-8.5x` slower than Shannon 63-mux) while edging out Shannon on sparse causal gates (`<= 7` ANF terms). Therefore, an optimal dispatcher should route `popcnt(anf) <= 8` to ANF and dense gates to branchless Shannon 63-mux.
- Exploratory single-host AI-only self-audit; qualification remains `HOLD`.
