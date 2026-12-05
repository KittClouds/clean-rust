# SBP-02 Closure & Instrument Audit (`Stage A`)

**Parent SHA-256 Verification:** `9` core parent files verified untouched under `SBP-00`, `SBP-01`, `SBP-02`.

| Seam ID | Exposed Finding in SBP-02 | Verified Root Cause | Remediation / Stage Gate |
|---|---|---|---|
| `A1` (`D4 G08 0.4755`) | `final_target_err=0, noop_err=0, protected_drift=0.4755` | `V_cur` mutated in-place by `G01..G06` before `G08` ran; `D4` ran `50` steps not `100` | Reset state cleanly per mechanism; distinguish zero-increment vs unchanged-value replacement |
| `A2` (`1024 B 0.3500` & missing `8192 B`) | `0.3500` > `6/20=0.3000`; `8192 B` absent; hybrid exceeded `1024 B` | `np.argmax(cb @ np.zeros(16))` returned index `0` (`+0.05` hit); hybrid allocated `1504 B` | Remove tie-break hit (`0.3000` verified); charge full bytes + symmetric `1280 B` codebook; run `8192 B` |
| `A3` (`CE-09 0.9899`) | Midpoint cosine `0.9899` vs orthonormal `0.7071` | `e0, e1` were `rho=0.96` keys (`sqrt(0.98)=0.989949`) | Clarify notation; verify genuine zero-TV twin-history Bayes forced error (`0.50`) |
| `A4` (Source & Design) | Source snippets/hashes absent in Library; `CE-04` 40 trials vs 72 declared | Added `SOURCE-AND-INSTRUMENT-RECEIPTS.json` & frozen design compliance | Dispositions gated cleanly in `STAGE-A-DISPOSITION.json` |
