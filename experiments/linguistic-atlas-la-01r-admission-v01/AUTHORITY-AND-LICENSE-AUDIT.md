# Authority Tiers, Licensing & Native Scope Audit (`LA-01R`)

**Receipt:** [AUTHORITY-LICENSE-AUDIT.json](file:///D:/Kinetic-Kammi/Research-Banks/Linguistic-Atlas/overlays/la-01r-v01.1/receipts/AUTHORITY-LICENSE-AUDIT.json)  
**Overlay Parquets:** `document_admission_overlay.parquet` (`175,791` rows) · `observation_mask_overlay.parquet` (`513,564` rows)

## 1. Six-Tier Supervision Authority Reclassification

V01 tagged all `513,564` observations uniformly as `"source_corpus"`. `LA-01R` cleanly decouples supervision authority across six tiers:

| Tier | Sources / Scope | Admitted Docs (`Acq / Cal / Dev`) | Policy in `V01.1` |
|---|---|---:|---|
| **`H1`** | `gum`, `litbank`, `wnut17` | `3,122 / 542 / 1,049` (`17` excl.) | Strict primary eligible (`wnut17` internal Drive D: only) |
| **`H2`** | `few-nerd`, `crossner` | `110,209 / 19,303 / 22,942` (`958` excl.) | Strict primary eligible |
| **`K1`** | **`multiconer-v2` (EN)** | `13,859 / 2,552 / 887` (`351` excl.) | **Quarantined from strict primary** (`kb_weak_lane` only; EMNLP 2023 App. B.1–B.6 automated Wikipedia/Wikidata labeling) |
| **`D1`** | `gum_grounded_non_entities` (`3,500`) + `exact_vs_partial_boundary` (`1,952` adm.) | `40` GUM acq docs (`2,751` adm. rows) | Contract-derived deterministic; opt-in justified `D1` only |
| **`U1`** | `428` `unresolved_mention` rows | — | Masked out (`entity_sup = false`, `type_sup = false`) |
| **`M1`** | Model-generated / LLM labels | `0` | Hard fail-closed rejection |

## 2. Per-Document License Gates & Reconciliation

- **`PERMISSIVE_OPEN`:** `gum` (`106` docs), `litbank` (`100` docs).
- **`SHAREALIKE_OPEN`:** `few-nerd` (`150,591`), `crossner` (`2,821`), `gum` (`34`).
- **`SHAREALIKE_KB_WEAK_LANE`:** `multiconer-v2` (`17,649`) — conservatively reconciled from HF card `CC-BY-4.0` to **`CC-BY-SA-4.0`** per the EMNLP 2023 paper.
- **`NONCOMMERCIAL_RESEARCH_ONLY`:** `gum` (`87` docs: essays, fiction, letters, podcasts, wikihow, conversation).
- **`INTERNAL_RESTRICTED_NO_REDIST`:** `wnut17` (`4,403` UGC docs — Drive D: internal only).

## 3. Orthogonal Native-Scope & DV Mask Reclassification (`513,564` Observations)

| V01.1 `native_scope_status` | Count | `entity_sup` | `type_sup` | Clarification |
|---|---:|:---:|:---:|---|
| `SUPPORTED_ENTITY_TYPED` | `386,062` | `true` | `true` | Named entities mapped cleanly into `K=4` (`dv-ont-k4-v1`) |
| `SUPPORTED_ENTITY_OUT_OF_ONTOLOGY` | `68,187` | `true` | `false` | Valid entity admission; `ontology_supported = false` |
| `KNOWN_OUT_OF_TASK_NATIVE_NOMINAL` | `41,200` | `false` | `false` | Reclassified from V01 `"UNANNOTATED"`; never silent negative |
| `KNOWN_OUT_OF_TASK_NATIVE_PRONOMINAL` | `16,246` | `false` | `false` | Reclassified from V01 `"UNANNOTATED"`; never silent negative |
| `NATIVE_MISC_CATCHALL_NOT_EPISTEMIC_UNKNOWN` | `1,441` | `true` | `false` | `CrossNER:misc` catchall, NOT verified epistemic ambiguity |
| `UNRESOLVED_NATIVE_MENTION_MASKED` | `428` | `false` | `false` | Masked under `U1` (`209` typed + `219` OOO in V01) |
