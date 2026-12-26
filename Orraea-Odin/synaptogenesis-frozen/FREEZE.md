# `synaptogenesis-frozen` — Frozen Best `SYNAPTOGENESIS` Tile (`Tile-Tech #081`)

- **Status:** **`FROZEN`** (cryptographically sealed via `FREEZE.json` SHA-256 manifest + ORRÆNIX Workbench R02 record; `proposed` / `HOLD` / `ai_only_self_audit`)
- **Boundary:** **Standalone `SYNAPTOGENESIS` (physically sparse SoA GDA2 + Catch-3 cryostasis invariance + `GDA2_TRI_PLASTIC` 3-plasticity bank) only.** Zero `CAP`, zero `ALKAHEST`, zero `sg2_residual.odin`.
- **Lineage:** Extracted cleanly from best `SYNAPTOGENESIS` run `synaptogenesis-a002` (`research:run:ginger-kitsune-odin-lab-v01:synaptogenesis-a002:4b229297f3deab77e263`); builds on `synaptogenesis-a001` (`research:run:ginger-kitsune-odin-lab-v01:synaptogenesis-a001:4ffc5f55a8319c1c19a8`).
- **Live Donors (read-only):** `attention/src` (`attn_gda2_step_q20`), `credit/src` (`crd_clamp`, `crd_rshift_sym`), `homeostasis/src` (`hm_isqrt_u128`), `qst/v2` + `qst/src` (`one_hot_receipt_step`), `liquid_transducer-a003/src` (`Lst_Cell_640`, `lst_tick`). *(Note: per `a002` Great Debate X notes, `lst_mon`/`q_sel` outputs are retained unmodified from `a002` for exact baseline fidelity; future `synaptogenesis` revisions should wire or drop them.)*
- **Verified Frozen Contract:**
  - `STATIC_SCAN`: `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`
  - `odin test src`: `3/3` in `8.5019ms` (`0` leaks, `0` bad frees, `0` warm allocs / `10,000` ops)
  - Catch 1: `dense_B=4096`, `sp32_B=360` (`11.38×`), `sp64_B=712` (`5.75×`), `parity_mm=0`
  - Catch 3: `b=w=0, α<1` `drift100=1,247,214`; `b=w=0, α=ATTN_Q20_ONE` `drift1000=0`
  - `run1 == run2` SHA-256: `e2b87309336f00f5b4ced87955b7d717f15372775c1b34423d3c968d78e361d3` (`receipt_root=0x8838f662ecd21440`)
  - Oracle: `SG_FROZEN_ORACLE_OK=True`, `no_cap_or_residual_section=True`, `failed=[]`
  - `GDA2_TRI_PLASTIC` (`8` seeds × `5` phases, `ctx=0`): `A1=100.00%`, `B1_10%=99.02%`, `Ret1_A=79.69%`, `Ret_B2=73.70%`, `Ret2_A=79.95%`, `PhysB=2,848 B` (`4 × 712 B` crystal slots excl. metadata).
- **Policy:** Do not modify files in `synaptogenesis-frozen/`. Develop future experiments in new sibling directories (e.g., `synaptogenesis-next/`).
