# PANTHEON-LACEY-a002 — ASCENSION: From Alchemy to Biochemistry

- **Status:** `partial` (`11/11` admitted live frozen zero-float donors incl. `homeostasis`; `ACULEUS` & `CRYOSTASIS` `UNAVAILABLE_ON_DISK`) · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** AI-only self-audit (zero creatures).
- **Predecessor (immutable):** [lacey-a001](../lacey-a001/README.md) (`research:run:pantheon-lacey:a001:5edbb3a15a1171538e33`)
- **Charter:** [PANTHEON-LACEY-a002.md](../../charters/PANTHEON-LACEY-a002.md)
- **Output Root:** [runs/lacey-a002/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a002/)
- **Manifest:** `ARTIFACT-MANIFEST.json` (`7,586` B, SHA-256 `24029da6695bb74c623b3b2f28a8e8898488165cf237b5a21c8dd222e456f29c`, `38` artifacts + `8` source files)
- **Progression Gates:** `ALCHEMIST = REACHED` · `CHEMIST = REACHED` · `BIOCHEMIST = PARTIAL_REACHED` (`G8_SHELTER_HOMEO` wins `4,096`-seed unseen `err_post`, `unres_oblig`, both dropouts, `metabol>=200`, and `1M`/`10M`-tick lifetime at flat `256 B` growth; loses tight `metabol_cap=100` and incurs higher `false_mods` than locked controls).

## Key Results

- **Scale:** `1,252,339` real-donor episodes · `572,276,064` ticks in `12.76 s` total runtime (`101,061 eps/s` peak @ `12T`, `det=true` across `1..12T`, `float_hits=0`, `do_hits=0`, `123` locked donor files immutable).
- **Verifier:** `16/16` PASS (`0` mismatches); `17` non-dominated finalists on 6D Pareto frontier.
- **4,096 Sealed Unseen Seeds (`E32..E39`):** `A002_G8_SHELTER_HM` (`1,577,039`, `unres=449,146`, `fm=666,593`) < `BEST_100K_SEARCH` (`1,593,607`) < `CTRL_LOCAL_T2` (`1,662,950`) < `CONV_BERNOULLI_CUSUM` (`1,800,958`, `fm=1,053,187`) < `A002_META_UNLOCK` (`1,872,111`) < `A001_META_LOCKED` (`1,896,706`) < `CTRL_FULL_RELEARN` (`2,087,314`) < `CTRL_FROZEN` (`2,306,544`).
- **10M-Tick Lifetime:** `G8_SHELTER_HOMEO` (`11,156`, `rec=133`, `repr_g=256 B`) < `CTRL_LOCAL_T2` (`14,500`) < `META_UNLOCK_A002` (`15,540`) < `META_LOCKED_A001` (`21,715`) < `CONV_BERNOULLI_CUSUM` (`325,501`).
- **Equivalence & Counterexamples (`CE-01..CE-11`):** All `a001` `Serial_Rev` compounds collapsed to `LOCAL_T1_ONLY` (`bhash=c4ebb70d86cc04a5`); clean `META_REV_CLEAN_T3 == LOCAL_T3_ONLY` (`3e4fade416e4d7a5`); `G8_NO_NOESIS == G8_NO_SYZYGY == GRAND8_COND_T3` (`c648be0c5d93cea5`); `Glasswing` exact `e_val=2` silent / `e_val=3` fires (still silent on `12.5%` `E03` shift); `E30_Simult_Gauge_Op` row-Hamming obstruction (`tr=0`).
