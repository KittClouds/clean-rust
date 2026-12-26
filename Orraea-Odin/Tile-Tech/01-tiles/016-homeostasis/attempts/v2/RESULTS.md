# HOMEOSTASIS · `homeostasis-omega-v2` + Shared CPR Coupling Report

- **Executable:** `C:/orraea-odin-target/homeostasis/v2/homeostasis_v2.exe` (`408,064` B, SHA-256 `bf4767268c640300a8779d4c0fd73fa9c1e1e3af9908a7569f876eee3d7265f1`)
- **Hygiene:** `float_hits=0 do_hits=0 bright_eye_hits=0` · **DET:** `HM-V2-RECEIPT.json` (`00d595a79f39f2f5371fed2f581aad44f2d35e24a7b299ba629895581b975c9f`)
- **Authority:** `proposed` · **Scientific qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

## Frontier & Shared CPR Results

- **`HΩ01` Selectivity-Preserving Homeostasis (`1,000` steps, `18` rare sentinel events):** uniform regulation fired **`293` false alarms** (`18/18` recall); role-corridor selective regulation fired **`0` false alarms** (`12/18` recall — honest precision-recall trade-off!).
- **`HΩ02` Certified Regulation Gate:** `admitted_safe = true`, `rejected_unsafe = true`.
- **`HΩ03` Exact Integer 2D Schur Stability (`J=[[0.5,c],[d,0.875]]`, Q10/Q20):** `c=d=0.1 → true` (stable), `c=d=1 → false` (unstable), `c=1, d=-1 → false` (unstable).
- **`HΩ04` Normalization-Free RMSNorm Predicate (`0` sqrt, `0` div):** **`256 / 256` exact**.
- **`RH-G00..RH-G03` Genuine Bidirectional Coupled `CROSSBAR <-> HOMEOSTASIS`:** `h2c_verified = true`, `c2h_verified = true`; uncoupled skewed load **`max=271, min=10`** → coupled **`max=30, min=25`, `theta_spread=12`**.
- **Live 5-Tile CPR Chain (`SYNAPSE -> ACT -> ATTENTION -> CROSSBAR -> HOMEOSTASIS`):** **`ok = true`** (`syn=125 → act_silu_q8=181 → gda2_out_q20=353,516 → cb_admitted=true → hm_rms0_q8=507`).
