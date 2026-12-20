# Frozen Experimental Design v1.0 — FIREFLY XVII · CA-2

- **Frozen At (UTC):** `2026-12-03T19:16:40Z`
- **Priority Verified:** `{'platform': 'windows', 'set_ok': True, 'priority_class_hex': '0x4000', 'priority_verified': True}`
- **DEV Selected Tuning (`d=4`):** `ridge_alpha_mult=0.0001`, `tsvd_cutoff=1e-12`, `F4_thresh=10.0`
- **DEV Selected Tuning (`d=8`):** `ridge_alpha_mult=1e-06`, `tsvd_cutoff=1e-12`
- **SciPy Fallback Note:** Local Python environment lacks `scipy`; exact `mpmath.gammainc` bisection provides 15+ digit `chi2.ppf` and exact analytic-Jacobian Levenberg-Marquardt (`max_nfev=80, tol=1e-9`) implements `R9`.

## Frozen Source SHA-256 Registry

- `src/ca02_closeout.py`: `40e478df653cd715ca2e4ca97bb2b3979d3b75d6fa563d0ea8c7a9fd20ffb9f1`
- `src/ca02_common.py`: `663a8dfdfcb873c74a5d2ddbb5984cf10d9e7ebcc9eef4fc5c0639d5abc24794`
- `src/ca02_freeze_and_run.py`: `669da868fd7710cb5c399daa8a2a3bc634a10c40b1089ae0014c859d77551a3f`
- `src/ca02_worker_abi.py`: `cf0156fbe3c89e2704ce704e6ba4b7634a945cf83d4b3a4f1b86d33d6e08e48d`
- `src/stage_0_instrument.py`: `9f2197cf0295c5aea3af6291174bef41c74f50a75689ef95680707beca22b815`
- `src/stage_a_math_atlas.py`: `f545f431d59933049214b3780e52fd5797e36123ee2804aa2518c6ee4074a65e`
- `src/stage_b_continuous.py`: `cdebacb983a05c2f49d79e116c5b644aa337913541a4d599c7f46f096f030e75`
- `src/stage_c_uncertainty.py`: `a75b5fd64ce6f7b92173ff247b961aff93747e6f1286f45833b7db2fadb917ef`
- `src/stage_d_audits.py`: `1378a32f1a11f918340ff07782c6302e9907ee55cca695b8f2659ff05ca1e2e9`
- `src/stage_e_teaching.py`: `c1acb7e3215fcf5dbd65d579e5666890a499e7d2ec67ed0725a53d58d8dad52e`
- `src/stage_f_integration.py`: `0b5af7e5fdb3735c7385f9d047e73e07899580186ba04344b4b22d27be4b9122`
