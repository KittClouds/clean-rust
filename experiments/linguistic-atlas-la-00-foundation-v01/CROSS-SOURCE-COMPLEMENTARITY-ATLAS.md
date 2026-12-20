# Cross-Source Complementarity Atlas

**Hypothesis Tested:** `LA-H02` (*Multiple corpora provide complementary annotation information*)

## Observed Non-Redundant Contributions by Corpus

1. **Few-NERD (`389,157` obs):** Supplies `66` fine-grained Wikipedia entity subtypes (`332,635` DV-typed + `56,522` out-of-ontology) and `20,220` entity-free sentences, yet provides **zero** nested spans, **zero** common nominals, **zero** full multi-paragraph documents, and only `1,568` (`0.47%`) lowercase entities.
2. **GUM V12.2.0 (`64,461` obs across `227` full docs):** Uniquely provides `ORIGINAL_SOURCE_BYTES` full-document discourse/coreference/UD/Wiki layers, `24,901` nested inner mentions (`92.08%` of all nested Atlas spans), `49,424` `UNANNOTATED` common/pronominal referring expressions, and the **only** independently justified `NON_ENTITY` complement (`3,500` sampled non-referring spans) across `15` diverse spoken/written genres.
3. **WNUT 2017 (`4,403` docs, `2,811` obs):** Uniquely contributes informal social-media UGC (`57.85%` no-entity posts, `14.48%` lowercase entities, high singleton rate) absent from encyclopedic corpora.
4. **LitBank (`100` full docs, `13,912` obs):** Uniquely provides `19th/20th`-century literary fiction (`210,532` tokens), `2,143` nested ACE mentions (`[the cook]` inside `[the cook 's sister]`), and `8,022` common-nominal referring spans (`the boy`, `the streets`).
5. **CrossNER (`2,821` docs, `16,478` obs):** Uniquely provides specialized `ai` (`algorithm`, `programlang`, `task`, `metrics`) and `science` (`chemicalcompound`, `enzyme`, `protein`, `astronomicalobject`) technical vocabulary plus `1,441` explicit `ENTITY_TYPE_UNKNOWN` (`misc`) examples.
6. **MultiCoNER V2 EN (`17,649` docs, `26,745` obs):** Uniquely supplies **`24,178` lowercase `ENTITY_TYPED` spans (`88.67%` of all lowercase entities in the Atlas)** alongside noisy perturbations and `2,447` medical/consumable out-of-ontology spans.

**Conclusion:** No single corpus covers more than a fraction of Discovery Virus's required linguistic space; combining all six yields genuine structural, orthographic, register, and ontological complementarity.
