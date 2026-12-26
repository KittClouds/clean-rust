# `MALLABOR-a003` · First-Class Negative & Null Results

* **Policy:** Zero passing gates on behavioral outcomes. Every null, inversion, saturation artifact, and baseline win over bells/appeals is recorded here at the top of the closeout.

## 1. Bells Add Near-Zero Incremental Predictive Lift Over Simple Proprioception (`B3 CASSANDRA`)

* **Fixed-threshold readout in `B3-BELL-AUTOPSY.json`:** `lift = 0.0000` bits on all four worlds (`Good_K_Garden`, `Poisoned_K_Trap`, `False_Prophet`, `Silenced_Court`).
  * **Honest methodological caveat:** The fixed binary bins (`T>=40, R>=6, C>=44, B_alarm>=2, B_dedup>=2`) saturated on `~100%` of episodes, collapsing `H(Y|T,R,C)` to `H(Y)`.
* **Supplemental exact median-split check on `ml3_b3.bin` (read-only Python, removes threshold saturation):**
  * `Good_K_Garden` (`med=(220,205,1090,29,26)`): `H(Y)=0.2469`, `H(Y|TRC)=0.1924`, **`lift_Balarm=+0.0024` bits**, **`lift_Bdedup=+0.0030` bits**.
  * `Poisoned_K_Trap` (`med=(220,203,1623,205,32)`): `H(Y)=0.8700`, `H(Y|TRC)=0.4659`, **`lift_Balarm=+0.0075` bits**, **`lift_Bdedup=+0.0000` bits**.
  * `False_Prophet` (`med=(220,205,730,54,32)`): `H(Y)=0.2006`, `H(Y|TRC)=0.1843`, **`lift_Balarm=+0.0136` bits**, **`lift_Bdedup=+0.0000` bits**.
  * `Silenced_Court` (`med=(220,204,1423,0,0)`): `H(Y)=0.8082`, `H(Y|TRC)=0.5132`, **`lift_Balarm=+0.0000` bits**, **`lift_Bdedup=+0.0000` bits**.
* **Takeaway:** Cheap proprioception `(ticks, repeat_actions, cost)` cuts uncertainty by up to `46.4%` (`0.8700 -> 0.4659` bits on `Poisoned_K_Trap`), while bells add `<= 0.014` bits — and `bells_dedup` hit its fixed 32-slot witness cap (`med=32`) on `Poisoned_K_Trap` and `False_Prophet`.

## 2. Simple Non-Bell Triggers Beat `ANTIGONE` on Most `B4` Arenas

* **`Good_K_Garden`:** `P3_Repeat_Action_Cost_Trigger` (`815/1024`, mean cost `506.34`) and `P2_Elapsed_Time_Trigger` (`862/1024`, `506.86`) substantially outperformed `P5_Dedup_Bell_Antigone` (`269/1024`, `986.33`) and `P6_Antigone_Plus_Appeal` (`238/1024`, `999.85`).
* **`False_Prophet`:** `P4_Raw_Bell_Threshold` (`458/1024`, `556.78`), `P2` (`447/1024`, `569.96`), and `P3` (`437/1024`, `564.17`) beat `P5` (`436/1024`, `578.10`) and `P6` (`185/1024`, `649.98`).
* **`Silenced_Court` (bell bus cut):** All three bell-gated policies (`P4, P5, P6`) went completely blind (`0` probes, `0` suspensions, identical to `P0`: `363/1024`, `1261.60`), while `P2` (`491/1024`, `1221.55`) and `P3` (`346/1024`, `1097.03`) still intervened via non-bell triggers.
* **`Tyrant_Jester` (appeal negative result):** `P5` (`935/1024`, `592.51`) beat `P6_Antigone_Plus_Appeal` (`900/1024`, `635.87`, `631` appeals fired) because even after the Phase-2 flip at `t=45`, restoring `D_ESH` `Ω3` remained net harmful (`P7` restoring `Ω3` dropped exits from `824` to `468`), so appeals paid probe overhead without payoff.
* **`P7_Oracle_Upper_Bound` design note:** On `Good_K_Garden`, `False_Prophet`, and `Tyrant_Jester` Phase 2, keeping `Ω3` (`D_ESH` capsule) active was **worse** than suspending it (`P1` achieved `801/1024` vs `P0/P7`'s `122/1024` on `Good_K_Garden`!). Thus the label-based oracle choice (`keep Ω3 on Good_K / False_Prophet`) was strictly suboptimal whenever the inherited `D_ESH` capsule itself carried a mismatched `Spine_Compress` prior.

## 3. Exhaustive `4^8` Knob Phase Atlas Has Zero Fertile Both-World Equilibria (`B2`)

* Across all `65,536` knob vectors (`524,288` episodes with `skill_slots = [Loop_Closure, Spine_Compress]` and `Ω1` active):
  * `fertile_both = 0`, `good_only_fossils = 0`, `poisoned_only_cautious = 55,296`, `dead_zones = 10,240`.
* **Why:** Under `Loop_Closure + Spine_Compress`, `has_spine` is permanently forced `true`, preventing ANY of the `65,536` knob vectors from reaching `>=2/4` exits on `Good_K_Garden` (`p0..p100` cost `756..894`).
* **Inactive knobs exposed:** `k1, k3, k5, k7` had completely flat marginals (`5,120` exits/level on `Good_K_Garden`, `31,744` exits/level on `Poisoned_K_Trap`); `k6` was masked out by `Spine_Compress` in `skill_slots`.

## 4. Seven-Daughter Bounded Mask Set Misses Massive 3-Way / 4-Way Ghosts (`B1`)

* Compared against the full 16-mask `{K, P, R, C}` factorial (`393,216` episodes), the bounded 7-daughter subset cannot resolve `3`-way and `4`-way Möbius tensors (`|I_3| + |I_4|`):
  * `Poisoned_K_Trap`: **`239,252` cost / `392` exits** (`ESH/EHS/SEH`), **`264,089` cost / `392` exits** (`SHE`); `I_4` cost = **`+29,481`**.
  * `Good_K_Garden`: **`60,296` cost / `79` exits** (`ESH/EHS/SEH`), **`50,505` / `79`** (`SHE`); `I_4` cost = **`+8,654`**.
  * `HighChurn_Garden`: **`65,112` cost / `84` exits** (`ESH/EHS/SEH`), **`58,799` / `84`** (`SHE`); `I_4` cost = **`+6,119`**.

## 5. Other Honest Nulls (`B5`, `B6A`, `B6B`)

* **`B5` PRISM volume tie & saturation:** `mean_prism_cold_h_v3_x100 == mean_prism_lru_v3_x100 == 4100` (`41.00`) across all 4 memory caps (`4, 8, 16, 32`) because the single-involution observation map produced identical `V_S(3)=41` on the baseline mask; also `512/512` seeds classified `.Genuine_Geometric_Phase` under the combined `(ABCA != ACBA) && (inv != eps || comm !=)` predicate.
* **`B6A` shared pitons create a severe negative externality:** `baseline_solo_p2b` exited `2,012/3,584` (`cost=580,976`, `Gini=222 ‰`), while `shared_pitons` collapsed to `355/3,584` (`cost=1,125,955`, `+544,979` vs solo, `Gini=108 ‰`). The `piton_thief` regime actually nudged exits *slightly up* (`373/3,584`, `cost=1,121,841`, `1,535` thief events) because stripping pitons partially relieved `has_spine` avoidance. `online_exosoma_nonce` caught `1,532` spoof attempts (`356/3,584` exits, `cost=1,124,371`).
* **`B6B` `X8` isolated plastic floor:** All 4 variants exited `1,024/1,024` with `stillness_sum = 0`; differences were modest descriptive ethogram shifts (`groove_smooths` lowered total cost `-402` and revisits `-200`; `parity_flip` lowered `bells_alarm` from `342` to `289`).
