# PANTHEON-SYNKRASIS-a002 — Earned Dispatch

- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Source:** [attempts/synkrasis-a002/](../../attempts/synkrasis-a002/)
- **Artifacts:** [runs/synkrasis-a002/](file:///C:/orraea-odin-target/pantheon/runs/synkrasis-a002/)
- **Seams Closed:** **`12/12` (`S01..S12`)** · **Custody:** `76/76` (`a001` + `6` donor trees, `0` changed)
- **Native Hygiene:** `float_hits=0`, `do_hits=0`, `3/3` tests (`246.1 µs`, `0` leaks), `det_replay=true`, **`4/4` mutation faults caught**
- **Cold-H `CBWA_ABI_V2_5`:** Complete `84 B` `Syn2_Diag_State` continuation `verified=true` (`restore_exact=true`, `cont_parity=true`)
- **Key Corrections & Findings:**
  - **Pass B exact parity (`Py == Odin`):** `v=(7,7,-7)` → **`Bv=(0,0,14)`** (fixing `a001`'s `7`!), exact inverse `v_hat=(7,7,-7)`, witness `B^T λ = q` verified (`λ=(1/2,1/2,1/2)`).
  - **Honest reversal vs `a001`:** On tiny `d=4` (`3`-source) blocks, `Full_E_RowScan` (`1,536` op calls) is **`2×` cheaper** than `Species_D` sign probes (`3,072` calls) — both `100%` exact / `0` FA!
  - **32-arm executed factorial (`512` black-box worlds):** `WP = +52.15` synergy; `W/P/E` each `-72.85` false certs; full-5 `WSPKE` `DOMINATED`.
  - `ARTIFACT-MANIFEST.json`: `22` artifacts · SHA-256 `06d37cd89d336f6513db8e774fba79da737f1caefc9f95042c89b4bcd7603835`.
