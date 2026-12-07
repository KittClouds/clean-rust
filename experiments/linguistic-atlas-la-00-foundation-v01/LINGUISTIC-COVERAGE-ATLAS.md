# Linguistic Coverage Atlas (Phase D8.1 & D8.2)

**Population:** `Atlas-A` (`175,791` documents, `4,583,181` tokens, `513,564` native observations)  
**Partitions:** `acquisition = 128,367`, `calibration = 22,546`, `developmental_evaluation = 24,878`, `qualification = 0 (HOLD)`

## 1. Per-Corpus & Register Inventory

| Corpus | Docs | Sentences | Tokens | Total Obs | `ENTITY_TYPED` | `OUT_OF_ONTO` | `UNKNOWN` | `UNANNOTATED` | Nested Inner | No-Entity Docs |
|---|---|---|---|---|---|---|---|---|---|---|
| **Few-NERD** | `150,591` | `150,591` | `3,690,777` | `389,157` | `332,635` | `56,522` | `0` | `0` | `0` | `20,220` |
| **GUM V12.2.0** | `227` | `12,889` | `228,342` | `64,461` | `9,834` | `5,203` | `0` | `49,424` | `24,901` | `0` |
| **WNUT 2017** | `4,403` | `4,403` | `78,463` | `2,811` | `2,811` | `0` | `0` | `0` | `0` | `2,547` |
| **LitBank** | `100` | `8,562` | `210,532` | `13,912` | `5,890` | `0` | `0` | `8,022` | `2,143` | `0` |
| **CrossNER** | `2,821` | `2,821` | `108,733` | `16,478` | `10,803` | `4,234` | `1,441` | `0` | `0` | `0` |
| **MultiCoNER V2 EN** | `17,649` | `17,649` | `266,334` | `26,745` | `24,298` | `2,447` | `0` | `0` | `0` | `0` |
| **Total** | **`175,791`** | **`196,915`** | **`4,583,181`** | **`513,564`** | **`386,271`** | **`68,406`** | **`1,441`** | **`57,446`** | **`27,044`** | **`22,767`** |

## 2. Coverage Dimensions (`D8.1`)

- **Genres (`24` distinct):** Encyclopedia Wikipedia (`150,591`), Noisy Fine-grained EN (`17,649`), Social UGC (`4,403`), CrossNER domains (`domain_politics: 741`, `domain_science: 650`, `domain_literature: 500`, `domain_music: 480`, `domain_ai: 450`), LitBank fiction (`100` docs), and `15` GUM genres (`news: 22`, `bio: 18`, `fiction: 17`, `interview: 17`, `whow: 17`, `academic: 16`, `letter: 16`, `voyage: 16`, `conversation: 13`, `speech: 13`, `textbook: 13`, `vlog: 13`, `court: 12`, `essay: 12`, `podcast: 12`).
- **Span Lengths (`513,564` total):** `len_1 = 216,877` (`42.23%`), `len_2 = 167,868` (`32.69%`), `len_3 = 67,487` (`13.14%`), `len_4_to_6 = 49,220` (`9.58%`), `len_gt_6 = 12,112` (`2.36%`, of which `4,959` are `ENTITY_TYPED`).
- **Orthography (`513,564` total):** `capitalized = 338,087` (`65.83%`), `all_lowercase = 88,943` (`17.32%`; `27,268` `ENTITY_TYPED`), `mixed_case = 56,285` (`10.96%`), `all_uppercase = 27,666` (`5.39%`), `numeric_punct = 2,583` (`0.50%`).
- **Vocabulary Frequency (`264,553` distinct lowercase surfaces):** `singleton_1 = 201,276` (`76.08%`), `rare_2_to_9 = 59,445` (`22.47%`), `common_ge_10 = 3,832` (`1.45%`).
- **Context & Document Length:** `327` extended multi-paragraph documents (`GUM = 227`, `LitBank = 100`) vs. `175,464` single-sentence documents.

## 3. Generalization Matrix (`D8.2`, `developmental_evaluation` `ENTITY_TYPED` = `57,828`)

| Cohort | Surface (`acquisition`) | Context (`left-2/right-2`) | Count | Share |
|---|---|---|---|---|
| **`G00`** | Familiar | Familiar | `7,386` | `12.77%` |
| **`G01`** | Familiar | Unfamiliar | `22,442` | `38.81%` |
| **`G10`** | Unfamiliar | Familiar | `7,414` | `12.82%` |
| **`G11`** | Unfamiliar | Unfamiliar | `20,586` | `35.60%` |

**Operational Measure Limitation:** Context familiarity uses exact `(left_2_words, right_2_words)` surface tuples (`DV-GENERALIZATION-COHORTS.json`). Matching high-frequency function-word frames (`in the`, `of the`) overestimates semantic context familiarity, while rare content frames underestimate structural similarity.
