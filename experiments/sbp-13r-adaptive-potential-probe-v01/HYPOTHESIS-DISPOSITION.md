# HYPOTHESIS DISPOSITION (`FIREFLY XV-R · SBP-13R`)

1. **Valid Repaired Instrument (`Gate R-A`):** `True` (`0` stability failures across `480` R3/R4 cell-episodes, finite-diff `<1e-6`, Adam 2-step scalar exact, pre-EVAL freeze intact=`True`).
2. **Learning-Age Impairment (`Gate R-B`):** `relu_sgd`: `INCONCLUSIVE` (`diff=-0.024162`), `relu_adam`: `NO_MEANINGFUL_TERMINAL_DEGRADATION`, `tanh_sgd`: `NO_MEANINGFUL_TERMINAL_DEGRADATION`, `tanh_adam`: `NO_MEANINGFUL_TERMINAL_DEGRADATION`.
3. **Causal Restoration (`Gate R-C`):** `{'relu_adam': False, 'relu_sgd': False, 'tanh_adam': False, 'tanh_sgd': False}` (SGD optimizer reset confirmed exact no-op; Adam reset alters dynamics with `D_old=0.0`).
4. **Shared-Trunk Continuity (`Gate R-D`):** Shared `0.0000` (`target=False`) vs Frozen `0.0000` (`target=False`).
