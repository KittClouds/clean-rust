# Basecamp I · DMO-00A Charter

- **Campaign:** `developmental-memory-observatory-v01`
- **Instrument:** `DMO-00A` (Developmental Memory Observatory, exact integer reference)
- **Scientific Lead:** Green One · Luz
- **Engineering:** Maeris / Kitsune Forge
- **Authority:** `OWNER GO` · `proposed`
- **Scientific Qualification:** `HOLD`
- **Review Class:** `ai_only_self_audit`
- **Source Root:** `C:\code land\clean-rust\Orraea-Odin\developmental-memory-observatory-v01\`
- **Target Root:** `C:\orraea-odin-target\developmental-memory-observatory-v01\`
- **Boundary / Silo:** Standalone zero-float native Odin (`core:*` only). **Zero Lacey material.** Zero GPU/ML/external dependencies. Zero writes to `G:`. Zero mutations to frozen donors or peer campaigns.

## Scientific Questions (`Q1`–`Q5`)

| ID | Question | Crucibles |
|---|---|---|
| Q1 | Can acquired competence survive processor replacement without decoding the substrate? | `M5`, `M6` |
| Q2 | Can a system retain present competence while losing future capacity to learn? | `M2`, `M7` |
| Q3 | Can information be individually accessible yet not jointly extractable (or order-sensitive)? | `M3`, `M4` |
| Q4 | Can developmental capacity recover without restoring the original memory state? | `M8` |
| Q5 | Can modifying developmental memory improve future adaptation without changing present competence (beneficial forgetting)? | `M9` |

## Gates (`G0`–`G7`)

- **G0 (Frozen Contracts):** Zero floats, zero `do`, zero hardware `/` or `%` inside `src/*.odin`; explicit resource cap (`DMO_MAX_STATES = 4096`); zero Lacey material.
- **G1 (Oracle Parity):** Independent Python exact-rational / entropy oracle agrees on `M0`–`M9` (`all_oracle_checks_pass = true`).
- **G2 (Negative Controls):** Unreachable unique-output states (`M0`), reset-to-constant (`M2`), expressivity mismatch (`M6`), destructive loss (`M4`), absorbing loss (`M8`), and threshold-blind detector (`M9` `D5`) all surfaced honestly.
- **G3 (Determinism):** Byte-exact dual-run equality (`run1 == run2` excluding `elapsed_ms`, chained root `996fa0c19210ea70`).
- **G4 (Replacement Isolation):** `M5` virgin/alternate processors achieve `64/64` with `recon_len = 0`, `proc_bytes = 0`.
- **G5 (Held-Out Preservation):** `M6` held-out `n = 4` (`16/16`) and `M9` held-out `E_HELDOUT_MIX` never tuned on.
- **G6 (Witnesses with Bounds):** Shortest distinguishing witnesses (`M2`) and bounded counterexample search (`512` 6-state FSMs, `256` 2-bit probe tables).
- **G7 (Negative Results Retained):** Full negative/partial findings preserved in `NEGATIVE-RESULTS.md`.
