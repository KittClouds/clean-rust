# SCIENTIST-HANDOFF · `fpi-00-frozen-plastic-interface-v03` (`Stage 0A.2R`)

**To:** Scientist 1 & Owner  
**From:** Antigravity (Operator)  
**Campaign:** `fpi-00-frozen-plastic-interface-v03`  
**Disposition:** **`STAGE_0A2R_CONFIRMATION_INCOMPLETE_HOLD`** (`Qualification = HOLD`, zero Stage `0A.3` execution or packaging authorized)

## 1. Executive Scientific Conclusion

Stage `0A.2R` (`Exp 01`–`Exp 05`) cleanly executed under all Gate `00` resource bounds (`734.32 MiB <= 2,048 MiB` tree inc RSS; `528 <= 600` frozen GPU forwards with `repro_diff = 0.0`, `hook_diff = 0.0`, `gpu_wall_s = 48.74 s`), and **scientifically isolated the exact frozen LFM3 binding ceiling**:

1. **Hypotheses Disproved as Sole Root Causes:**
   - **Not a value-readout defect:** Existing `v02` `observed_value` decoders score `0.9315` (`L14Q_L15Q`) and `0.9789` (`M_final`) on clean visible `DEV_SENSOR_TEST`, and fresh `Sensor_L15Q` scores **`0.9333`** (`observed_value`) and **`0.8800`** (`same_address_key`) on unseen `DEV_R_CONFIRM`.
   - **Not merely missing `L14O`/`L15O` or nonlinear bilinear heads on pooled spans:** Neither explicit `L14O`/`L15O` concatenation, nor `|z_O - z_Q|`, Hadamard `z_O * z_Q`, `hybrid_4096`, `128`-ReLU MLP, nor `6144`-dim `L14O+L15O+L15Q` outperformed `2048`-dim `Sensor_L15Q::surface_concat::lin` on `DEV_R_TUNE`.
   - **Not vocabulary generalization failure:** When syntax was held to seen `S1_PROSE` with 100% unseen `DEV_R_TUNE` words, `Sensor_L15Q` (`0.9583`), `Sensor_L14O_L15Q` (`1.0000`), and `Sensor_L14Q` (`1.0000`) generalized cleanly on `MATCH vs SWAP`.
2. **True Empirical Bottleneck Localized (`L14`/`L15` Mean-Pooled Frozen Spans):**
   - Frozen mean-pooled `L15Q` behaves as a **bag-of-entities & value detector** across unseen syntaxes (`MISMATCH recall = 1.00` across all 3 confirmation clusters, `observed_value = 0.9333`, `same_key = 0.8800`), while **`MATCH` vs `SWAP` (exact token-multiset role exchange) collapses to chance (`0.4833` binary; `0.00–0.10` `SWAP` recall in `correspondence_3cls = 0.5889`) under completely unseen confirmation syntaxes (`S5_SLASH`, `S6_ARROW`, `S5<->S6`)**.
   - Additionally, no single frozen mean-pooled surface satisfied both `relation_role >= 0.90` (`M_final = 1.000` yet `same_key = 0.530 < 0.60`) and `same_key >= 0.60` (`L14`/`L15` = `0.653–0.667` yet `relation_role = 0.789–0.875`) simultaneously on `DEV_R_TUNE`.
   - Contrast: Separate deterministic public-grammar symbolic comparator hits `1.0000` on `bin_role_swap` and `correspondence_3cls` (`DEV_R_TRAIN/TUNE/CONFIRM`) using explicit syntax rules.

## 2. Recommended Next Options for Scientist 1 Review (`DESIGN_ONLY`, Blocked on `HOLD`)

Because Stage `0A.2R` did **not** confirm syntax-invariant neural role binding at `>= 0.60` minimum (`0.4833` binary / `0.5889` 3-class on `DEV_R_CONFIRM`), **Stage `0A.3` is withheld**. Future design options for Scientist 1:
1. **Per-slot / syntactic token localization vs span-mean pooling:** Span-mean averaging over `Observation:` discards ordered word-position cues between `slot0` and `slot1`; probing *relative position / slot-head / attention-sink or multi-layer directional offsets* rather than bag-of-tokens span means may isolate directional binding if present in frozen LFM3.
2. **Multi-layer complementary readout (`E0` architecture split):** Decoupling `relation_role` (`M_final = 1.000`) from `same_key` (`L14`/`L15`) — vs single-surface `E0` — should be evaluated only if directional slot binding is first recovered.
3. **Explicit neuro-symbolic / learned adapter boundary (post-`0A.2R` revision):** Treating frozen LFM3 as an associative state/value/lexicon encoder while requiring an explicit learned parser/adapter or grammar exposure curriculum if cross-syntax role invariance is outside linear span readouts of L14–L15.

All `v01`, `v02`, `v03 Gate 00`, `DEV_BASELINE_TEST`, and `QUAL/EVAL` partitions remain untouched. Ready for Scientist 1 disposition.
