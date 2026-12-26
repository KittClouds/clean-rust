# PANTHEON-SYNKRASIS-a001 — The Combinatorial Crucible

- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Source:** [attempts/synkrasis-a001/](../../attempts/synkrasis-a001/)
- **Artifacts:** [runs/synkrasis-a001/](file:///C:/orraea-odin-target/pantheon/runs/synkrasis-a001/)
- **Custody:** `73/73` files (`WALSHVEIL`, `SYMPHONIA`, `PRISMATIC`, `ANAMNESIS-KODI`, `ECHOMANTIA`, `cbwa-v2`, `0` changed)
- **Native Hygiene:** `float_hits=0`, `do_hits=0`, `3/3` tests (`1.46 ms`, `0` leaks), `wv_fwht_ok=true`, `det_replay=true` (`1 ms`)
- **Cold-H `CBWA_ABI_V2_5`:** `32 B` epoch-fenced `Syn_Cert` roundtrip `verified=true` (`restore_exact=true`, `cont_parity=true`)
- **Key Findings:**
  - **32-arm factorial Pareto front (`6/32`):** `EMPTY`, `P`, `WSP`, `PK`, `WSPK`, `E` — **`WSPKE` (full 5) is `DOMINATED`!**
  - **Top Möbius interactions (`I(S)`):** `WP=+27.54` (synergy), `PK=+14.94`, `WK=+13.97`, `WPK=-13.97` (submodular redundancy), `WS=-3.0` (cost-saving synergy!).
  - **Native `Species D` conditional dispatch:** `100%` valid, `0` false cert, `2,802` op calls (`17,986` ops) vs `Full_5_WSPKE_AlwaysOn` `8,192` (`53,248` ops) — **`2.92×` fewer calls / `2.96×` fewer ops**.
  - **Cancellation & Bridge Proofs:** `v=(7,7,-7)` → `p0=p1=0`, `xor=7`; `v4=(7,-7,7,-7)` evades XOR plane (`0`); `M3` `v=(2,-2,2)` → `GF(2)=0` vs `Z=2`, `GF(257)=2`.
  - `ARTIFACT-MANIFEST.json`: `21` artifacts · SHA-256 `1f5e68835b0cc6f3b541f87b768abd5e4900ee33243317edc346c8f3f932dc83`.
