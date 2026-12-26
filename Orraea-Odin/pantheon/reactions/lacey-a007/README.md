# PANTHEON-LACEY-a007 · KINETICA

**Campaign:** `pantheon-lacey` · **Attempt:** `a007` · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
**Status:** `partial` (`9 PASS / 5 PARTIAL / 0 MISS` across `G01..G14`) · **Incumbent:** **`A003_ENZYME_INH_RES` RETAINED**

## Summary

- **Live Frozen Donors:** `19/19` verified (inherits `11` `a005` + `zeta-a001` + `zeta-a002` [3 independent kernel contracts preserved separately] + `forage` + `chronocyte` + `chronospindle` + `spectre` + `phantomwing` + `axon_tile`; zero bright-eye deps; `ACULEUS`/`CRYOSTASIS`/`Gematria` `UNAVAILABLE_ON_DISK`; `ANAMNESIS`/`KODIKOMORPHIA` bundled).
- **Custody & Hygiene:** `145/145` locked files unchanged (`0` modified), `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `2/2` Odin tests (`693.5 µs`), deterministic replay byte-exact on `K01/K02/K05/K06`, Cold-H `CBWA_ABI_V2_5` (`0x00020500`) verified byte-exact between Odin and Python (`seal=Ok`, `ok=Ok`, `tamper=Digest_Mismatch`, `broken_chain=Broken_Chain`).
- **Headline Findings:**
  - `K01` (`TIMING-ATLAS.json`): naive `obs_delay/dwell >= 0.025 -> immediate` hit `40.0%` on holdout (`38` counterexamples); `Sparse_Rev_Q4` won `62/81` conditions (dampening fast-switching + delayed/noisy thrash).
  - `K02` (`RELIABILITY-ATLAS.json`): `Fixed_R2` & `Forage_Bounded` tied at **`93.21%` (`dmg=4,643`)** vs `Opt_Sym` `92.46%` (`dmg=33,326`); no adaptive policy beat `Fixed_R2`.
  - `K03` (`REACTION-EQUIVALENCE-ATLAS.json`): `Hier_Safe_Intersect` cut `N=16,384` queries `706 (max 36) → 319 (max 5)` and decision ops **`71.0×`** (`57.1M → 803K`), `0` unsafe wrong, `70/70` `adv97`, honest empty-intersection refusal (`loss=5`).
  - `K04` (`NOVELTY-FACTORIAL.json`): `mean_delta_struct_vs_recur = -0.0420` (no overall advantage over recurrence-matched control), `M01` overlapping cue-dropout audit dropped accuracy **`16.99 pp`** (`100.00% → 83.01%`).
  - `K05` (`REVERSAL-ACCOUNTING.json`): `Write_Rollback` & `MV4_MultiVersion` tied at `18,260` (`0` opp_loss, `0` stale); `Sparse_Rev_Q4` `20,837` (`15,306` opp_loss, `11` stale); `Deferred_Commit` `21,555` (`168` stale).
  - `K06` (`ARBITRATION-ATLAS.json`): **`CE-M6-06` repaired** (all 5 non-evidence somatic modes emit nonzero `collat_forget`: `81,955..962,328`; `Evid_Directed = 0`). `A_Central_Script_A003` (`17,745`) edged `F_Coop_Selective_Abstain` (`18,314`, `0` collat_forget, `0` abstentions).
  - `K07` (`K07-SEARCH-RAW.json`): `524,288` candidates (`131,072` = 25% exploratory) × `16` = **`8,388,608` live-donor eps (`3,015,757,120` donor calls, `216.7 s`)**. **Clean-vs-noisy sign flip:** `Adaptive_Timing` best on clean (`29.33`), `Membrana_1Slot` best on noisy (`23.60`, `-38.97%` vs `Write_Rollback 38.67`). Dev winner `id=132204` (`Sparse_Rev_Q4`, `437`) overfit `TERM65K` (`441,644` vs `A003 396,391`).
  - `K08` (`LIFETIME-RECEIPTS.json`): `CKPT_EXACT=true`, `ov=0`, **`A003_ENZYME_INH_RES` retained** on both `1B` schedules (`prop_2000`: **`9,843`**, `fixed_500`: **`31,316,911`**, `8,256 B`).
  - `K09` (`PREDICTIVE-REACTION-LAWS.json`): pure Q10 integer `pairwise_o2` holdout `R²=0.6898` (`train=0.8782`, `top1_acc=0.0` due to coarse `is_q` grouping), `LORO=+0.900` on immediate modes vs `-8.2437` on `Deferred_Commit`, joint `Sparse_Rev_Q4` `R²=-0.4685`.

## Paths

- Source: [attempts/lacey-a007/](file:///C:/code%20land/clean-rust/Orraea-Odin/pantheon/attempts/lacey-a007/)
- Run outputs & manifest: [runs/lacey-a007/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a007/)
- Results: [RESULTS.md](file:///C:/orraea-odin-target/pantheon/runs/lacey-a007/RESULTS.md)
- Counterexamples: [COUNTEREXAMPLES.md](file:///C:/orraea-odin-target/pantheon/runs/lacey-a007/COUNTEREXAMPLES.md)
- Manifest: [ARTIFACT-MANIFEST.json](file:///C:/orraea-odin-target/pantheon/runs/lacey-a007/ARTIFACT-MANIFEST.json)
