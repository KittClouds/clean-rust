# INSPECTION-AND-CLEANUP · `SYNAPTOGENESIS-NEXT` & `CAP-a002`

- **Frozen custody preserved:** `Orraea-Odin/cap-frozen/` and `Orraea-Odin/synaptogenesis-frozen/` were **not modified**.
- **Defect caught & repaired from `synaptogenesis-frozen`:**
  - `lst.lst_tick` and `qv2.one_hot_receipt_step` outputs were discarded (`_, _ =` / `_ =`) in `sg_tri_plastic.odin`. In `synaptogenesis-next/src/sgn_engine.odin`, **`qst3.one_hot_step` genuinely recommends crystal switches (`qst_switches=732/669`)** and **`lst.lst_tick` genuinely drives the melt alarm** (`lst_melts`).
- **Defect caught & repaired in `cap-a002`:**
  - Initial MDL gate alone accepted random `±1` matrices due to small-matrix row-sign coincidence. Added exact integer coherence (`>= 75%` support agreement, `>= 50%` observed rows) AND residual L1 reduction (`l1_after * 5 < l1_before * 2`), preserving exact `0` drift and atomic overflow rollback (`float=0 do=0 div=0 mod=0`).
- **Honest remaining limitations:**
  - `SP_ONLY` (`712 B`, `712‰`) beat heavier multi-slot challengers (`VERNALIS_TRI` `693‰`, `PALINGENESIS_CAP` `692‰`) on aggregate 20-habitat accuracy because premature slot births during `H00` virgin acquisition hurt `H00` (`615‰` vs `780‰`).
  - `lst_melts=0` in the 64-seed confirmation run: the LST cell stayed below melt threshold under these 64-tick phase dwell lengths.
  - `WALSH_GF2` outputs 1-bit `{0,1}`, causing a genuine domain mismatch on 8-class habitats (`128‰` overall, `498‰` on binary `H17`).
  - `POLYMORPH_SELECT` suffered from that same 1-bit vs 8-class mismatch (`487‰`).
  - `HYGIENE-RECEIPT.json` for `synaptogenesis-next` reports `float_hits=0, do_hits=0, src_mod_hits=0, src_div_hits=4` (the 4 `/` operators are strictly post-loop summary reporting `tot_ok * 1000 / tot_n`).
