# FPI-00 Stage 0B.2B-III-T0 — Negative Data, Limitations & Watchdog Ledger

## 1. Empirical Negative Results & Scope Boundaries (`FPI-00-0B2BIII-TRANSPLANT-V01`)

1. **`T4` Spectrum-Preserving Sham (`Q_L @ P_donor @ Q_R`) Remains at Chance:** Preserves singular values (`<= 1.43e-6` diff) yet collapses on `Q_disagree` across both seeds (`PK_Incompat`: `0.3227 / 0.3043`; `PG_Incompat_Novel`: `0.3133 / 0.3300`; donor margin `-0.0021 to -0.0001`), confirming learned fast-weight coordinate alignment—not matrix norm or singular spectrum—carries the acquired function.
2. **`T5` Donor `M-only` Matches `T1` Empty Bitwise (`0.0` Diff):** Expected under `K_M11`'s `C_omega(h, P)` query ABI; does not imply `M` was unused during support-time acquisition.
3. **`PK_Compat` `s20261205` Exceeded `+5 pp` Symmetric Threshold vs `T0` in the *Positive* Direction:** `T2 = 0.5683` vs `T0 = 0.5162` (`+5.21 pp` better than recipient's own `P-only` due to different redundant support geometry), so `|T2 - T0| <= 5 pp` flagged `False` (`passes_compat_near_T0_screen: false`) while CLL agreed cleanly (`0.8214 vs 0.8203`, `+0.0011` nats).
4. **Reverse Direction Dip on `s20261204 PG_Incompat_Novel`:** Unconditional `rev` direction (`0.4133` donor acc, `+0.0795` margin) lagged `fwd` (`0.6133`, `+0.2436`) because fewer `rev` donor instances achieved full 5-coefficient recovery (`6/28` overall exact in `s20261204` vs `13/28` in `s20261205`), confirming transfer remains bounded by upstream `K_M11` acquisition fidelity.
5. **Protected Second-Skill Boundary (`Gate 08`):** Inactive `ctx=1` sentinel storage isolation passed at `0.0` diff, but **coexistence of two real learned skills was NOT tested** (`C_omega` reads `ctx=0` only).
6. **`R-Hard` (`5 B`) Loss Explosion (`Gate 09`):** `R-Hard` spikes CLL to `9.79–13.11` nats on uncertain pairs, and neither `R-Soft` nor `R-Hard` preserves `H1+` learning/revision.
7. **Same-Checkpoint & Same-Frame Scope Only:** No cross-seed, cross-frame raw `P`, `H1+` learning, or `DEV_CONFIRM` execution was authorized (`Qualification: HOLD`).

## 2. Accounting & Watchdog Ledger ([RESOURCE-LEDGER.jsonl](file:///c:/code%20land/clean-rust/experiments/fpi-00-transplantation-0b2biii-v01/RESOURCE-LEDGER.jsonl))

- **Predecessor `0B.2B-II-S` Failed Setup Audit:** Reconciled `6` failed `run_0b2biis_gate00_02.py` invocations (`32 s` wall) + `1` post-run `python -c` `SyntaxError` vs `"3"` in `0B.2B-II-S` ledger; measured clean `17.2188 s` vs estimated failed `2.0 s` kept distinct (`SEPARATION-PREDECESSOR-RECONCILIATION.md`).
- **Stage `0B.2B-III-T0` Measured Execution:** `Gates 00–02` (`0.2344 s`) + `PreCheck` incl. `1` `TypeError` (`0.5 s` billed) + `Gates 03–10` (`9.5156 s`) = **`10.25 / 300.0 CPU-s`**, `max_inc_rss = 16.3047 MiB`, **`min_avail_ram = 8,302.60 MiB >= 2,048 MiB`** across `16` `0.25 s` periodic + boundary checks (`compliant: true`).
