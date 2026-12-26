# `glasswing-phoenix-a001` — Glasswing Phoenix V2 & V3

- **Campaign:** `glasswing-phoenix-v01` · **Attempt:** `phoenix-a001`
- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Lineage:** Standalone sibling importing frozen [`glasswing-tempest-a002/src`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-tempest-a002/src) directly read-only (`12/12` predecessor SHA-256 verified untouched).

## Architecture Overview

Pure-integer Odin (`0` floats, `0` `do` statements, `0` heap allocations inside learners, `0` raw example replay buffers, `0` oracle leakage):

| Module | File | Size / Role |
| --- | --- | --- |
| **V2 Feature Vault** | [`src/phx_vault.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src/phx_vault.odin) | Feature-only multi-world archive (preserved for Stage-1 V2 comparison) |
| **V3 Complete-World Vault** | [`src/phx_vault_v3.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src/phx_vault_v3.odin) | `3,920 B` — archives **both** `bank` and `model` (`432 B/world`, 8 worlds) with exact 32-tick bit-error verification (`<= 12.5%`) for instant resurrection & near-zero false recalls |
| **Polymorphic 3-Type Crystal (V2 / V3)** | [`src/phx_poly_crystal.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src/phx_poly_crystal.odin), [`src/phx_poly_v3.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src/phx_poly_v3.odin) | `8 B GW_Maj` + `26 B PHX_Plane` (L1-shrunk Polyak margin perceptron) + `202 B GW_SupportLut6` + evidence-driven anytime warmup |
| **PhoenixWing V2 / V3** | [`src/phx_wing.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src/phx_wing.odin), [`src/phx_wing_v3.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src/phx_wing_v3.odin) | `<= 56 KiB` L2-resident continual organism with True Frozen-Baseline Two-Speed CUSUM (`0` stationary FA, eliminates `gw_cusum_step` one-sided `mu_q8` ratchet), `lane`-split settle gate, `Complete-World Vault`, and `26 B` surgical per-output `fb_need` self-healer |
| **D = 64 Sparse Retina + Depth-2 Hier2** | [`src/phx_retina64.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/src/phx_retina64.odin) | `4,292 B PHX_Sketch64` projecting `D = 64 -> 24` with shifting-support continual re-focusing (`PHX_Retina64_V3`) + `1,204 B` Depth-2 `C2(C2)` `4-XOR` composer (replacing `1.27 MiB` `C(64,4)`) |
| **Verification** | [`tests/phx_test.odin`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/tests/phx_test.odin), [`oracles/check_phoenix.py`](file:///C:/code%20land/clean-rust/Orraea-Odin/glasswing-phoenix-a001/oracles/check_phoenix.py) | `6/6` Odin unit tests (`4,000` complement label-flip checks) + independent Python oracle + dual-run SHA-256 determinism |

## Reproduce

```powershell
& "C:\code land\clean-rust\Orraea-Odin\glasswing-phoenix-a001\build-phoenix.ps1"
```
