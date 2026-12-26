# `cap-frozen` — Frozen Standalone CAP Tile (`Tile-Tech #080`)

- **Status:** **`FROZEN`** (cryptographically sealed via `FREEZE.json` SHA-256 manifest + ORRÆNIX Workbench R02 record; `proposed` / `HOLD` / `ai_only_self_audit`)
- **Boundary:** **Standalone Conservative Abstraction Plasticity (`C = F + E`) only.** Zero `SYNAPTOGENESIS`, zero `GDA2`, zero `attention`/`homeostasis`/`qst`/`lst` imports.
- **Lineage:** Extracted cleanly from `synaptogenesis-a003` (`research:run:ginger-kitsune-odin-lab-v01:synaptogenesis-a003:71b48ba3ceb3a95694a7`, `FINAL_RECEIPT_ROOT=0xca6cf4b413e39e9d` matched identically!).
- **Live Donor:** `credit/src.crd_clamp` (consumed on every update).
- **Verified Frozen Contract:**
  - `STATIC_SCAN`: `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
  - `odin test src`: `4/4` in `200.5071ms` (`0` leaks, `0` bad frees, `0` warm allocs / `10,000` ops)
  - Conservation: `780/780` checks, `0` drift
  - `run1 == run2` SHA-256: `b3e3e551b9f560a4cef1ee9ddf318e7031cbb1f2afac144a987c4565fb424408`
  - Oracle: `CAP_ORACLE_OK=True`, `failed=[]`
  - Headline (`16` paired seeds): `S1 UnMAE=0.000` (`PackB=76.0 B`, `8.13×`), `S2` noise `0` births (`224/224` refused), `S4 P2_Un=0.075`, `S5 P1=0.000 / P2=0.269` (`30` rev, `17` wak), `S6 P1=0.000 / P2=0.234 / P3=0.130` (`104` rev, `62` wak).
  - Honest limit: `S3_OVERLAPPING_RANK3` `1.756` vs un-gated batch `1.221`.
- **Policy:** Do not modify files in `cap-frozen/`. Develop future experiments in new sibling directories (e.g., `cap-a002/`).
