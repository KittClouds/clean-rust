# HISTORICAL-MECHANISM-INHERITANCE · `fpi-00-frozen-plastic-interface-v04`

**Campaign:** `fpi-00-frozen-plastic-interface-v04`  
**Stage:** `0A.2R v04 · Gate 00 (Custody & Mechanism Inheritance)`  
**Governing Sources Verified:** `note_3e6092446e4f413a`, `note_6a3add8e11884426`, `note_0ae2f6a96ee94528`, `art_4aaaf0efb3619bcc` (`ff-lfm3-07/REPORT.md`), `art_a2590aa22bb74320` (`ff-lfm3-09/REPORT.md`), `art_287eb07e13b9a10e` (`V03-SENSOR-DISPOSITION.json`).

---

## 1. Why `v02` and `v03` Failed on Cross-Syntax Role Swaps

In `v03` (`STAGE_0A2R_CONFIRMATION_INCOMPLETE_HOLD`), frozen mean-pooled `Sensor_L15Q` generalized across unseen vocabulary when syntax stayed fixed (`DEV_R_TUNE` `S1_PROSE` binary swap = `0.9583`; `Sensor_L14O_L15Q = 1.0000`) and preserved:
- `observed_presence = 1.0000`
- `observed_value = 0.9333`
- `same_address_key = 0.8800`
- `MISMATCH` recall = `1.00` across all 3 unseen clusters.

However, under completely unseen `DEV_R_CONFIRM` syntax (`S5_SLASH`, `S6_ARROW`, `R_C3_CROSS`), `bin_role_swap` collapsed to `0.4833` and `correspondence_3cls` to `0.5889` (`SWAP` recall `0.00` on `SLASH`/`ARROW`, `0.10` on `CROSS`). Averaging over `Observation:` or `Query:` collapsed word-order & operand-slot bindings into a syntax-sensitive bag representation.

---

## 2. Structural Mechanisms Inherited Without Naive Weight Transfer

| Precedent | Empirical Mechanism Observed in Source Artifacts | FPI v04 Role-Indexed Semantic Compiler (`RISC`) Adaptation |
|---|---|---|
| **FF-LFM3-05** (`art_b2f3612d38ac7a84`) | Separating argument coordinates from relational scoring lifted `FF05` active/entrust/assigned swap robustness over flat `12k` linear and `262k` MLP baselines. | Strictly decouple **operand span localization** from **exact lexical identity comparison** and **relational record validation**. |
| **FF-LFM3-06** (`art_7ebdc647e70e14c6`) | Fixed first/last endpoint heuristics fail (`0%–50%`) when prefix/suffix modifiers move operands; canonical BPE IDs avoid digit/substring aliasing. | Zero hard-coded first/last noun position heuristics; use `CanonicalTokCache(" " + span_str)` BPE tuples (within explicit lexical scope, not open-world coref). |
| **FF-LFM3-07** (`art_4aaaf0efb3619bcc`) | `SpanPointerHead` (`w_start`, `w_end`, `len_bias`, `pos_scale`, contiguous span up to `max_span_words`) with training-time **auxiliary span supervision (`0.25`)** reached `79/80` `FF02`, `54/60` `FF06C`, and `0.0%` false-support rate, whereas weak-only supervision scored `0/80` `FF02`. Gold spans in `step07a_oracle_diagnosis.py` remained diagnostic only (`oracle_*`). | `R2_DirectRole_RISC`: learn `4` span pointers (`obs_ctx`, `obs_ent`, `qry_ctx`, `qry_ent`) from raw ordered L14+L15 word vectors with training-only span supervision; compare `matched weak` control. |
| **FF-LFM3-09** (`art_a2590aa22bb74320`) | Dual-depth `L14_conv + L15_global` normalized word vectors solved single-depth `L15`-only multiword/syntax dilution; `OrderedPredVoiceArbiter` (`167,045` params) and `QueryAnchoredAntisymArbiter` (`psi(a,b,cues) - psi(b,a,cues')`) achieved `13/13` GREEN (`0.9810` `TERMINAL_09`, `0.0000` unsafe with abstention). **Gap identified by FF09/FPI review:** FF09 pooled only intervening `mid_w` between `arg1` and `arg2`, missing prefix/key-value/slash outer role cues. | `R3_OrderedRouter_RISC`: predict unordered `obs_arg1, obs_arg2` + route roles using **preceding + intervening + following** role cues `[h_pre, h_a1, h_mid, h_a2, h_post]`. `R4_Antisym_RISC`: shared query-anchored antisymmetric directional difference only for asymmetric candidate orientation, keeping `MATCH/SWAP/MISMATCH/NO_OBS/AMBIGUOUS` gates separate. |
| **LFM2.5 P6 / NEON / Claudia / FIREFLY** (`note_3e6092446e4f413a`) | Unmatched role deletion / modulo phase locks (`FF09 % 3` bug) / unconsumed slot heads (`NEON`) / wrong-address writes (`FIREFLY`) create silent shortcuts. | Independently verify `syntax × label × identity × role × marker × cand_order`; test predicate-deletion & correspondence-destruction; enforce Organ E (`SemanticObservation` consistency + wrong-address rejection). |

---

## 3. Reconciliation of `v03` Model-Loading Resource Exception

In `v03` `EXP03-EXTRACT-RECEIPT.json`:
- Pre-load host state: `avail = 7,831.22 MiB`, `rss_mib = 578.72 MiB`.
- During `AutoModelForCausalLM.from_pretrained(..., dtype=torch.bfloat16)` + `.to("cuda")`: host `peak_rss_mib = 4,120.61 MiB` -> **incremental host loading spike = `3,541.89 MiB`** (`> 2,048 MiB` Gate 00 probe budget by `1,493.89 MiB`), settling post-load to `rss_mib = 745.35 MiB` (`.to("cuda")` moves `~3,297 MiB` weights onto RTX 3080 VRAM, leaving `2.374 GiB` free VRAM pre-extraction and `2.120 GiB` free post-extraction).
- **Locked `v04` Two-Phase Resource Accounting:**
  1. **Phase A (Bounded Model Loading ONLY):** requires **`host_avail_mib >= 7,168 MiB` (`7 GiB`) BEFORE start**, explicit Owner-approved **`5,120 MiB` incremental process-tree RSS cap**, GPU `reserved <= 10 GiB`, `free >= 1 GiB`.
  2. **Phase B (Post-Load Extraction & All CPU Observer Fitting):** declared post-load baseline after weights settle / CPU workers spawn; strict **`2,048 MiB` incremental process-tree RSS ceiling**, `host_avail_mib >= 2,048 MiB` (`2 GiB`) throughout, `2` CPU threads (`0x4000`), `<= 7,200 s` cum CPU, `<= 1,800 s` wall/phase.
