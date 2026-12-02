# Blind annotation reconciliation

Compared the 64 rows in `validation/validator_blind_annotations.jsonl` against `validation/BLIND_CROSSWALK.jsonl` and only the crosswalk-selected rows from `data/dev/B1.inputs.txt` through `B8.inputs.txt` and the corresponding `B1.gold.jsonl` through `B8.gold.jsonl`. Gold document IDs selected the matching same-index input rows; full-document evidence text in blind records matched the linked input wherever present. No control rows were opened. Scope is limited to these 64 documents across B1-B8; this sample does not support claims about the other 3,776 documents. The blind annotation file was not modified.

**Result:** 64/64 items have at least one recorded disagreement; 0/64 have no detected disagreement under these comparisons. Full per-item issue details and IDs are in [`BLIND_RECONCILIATION.jsonl`](./BLIND_RECONCILIATION.jsonl).

## Disagreement totals

| Category | Items | Issue instances |
|---|---:|---:|
| EXTRA_MENTION | 50 | 134 |
| EXTRA_SEMANTIC_RECORD | 22 | 22 |
| IDENTITY_PARTITION | 4 | 4 |
| MISSING_MENTION | 20 | 24 |
| MISSING_SEMANTIC_RECORD | 18 | 26 |
| SEMANTIC_RECORD_FIELDS | 46 | 62 |
| UNRESOLVED_REFERENCE | 4 | 4 |

## Specific mismatch patterns

- **B1:** Two gold `inside` claims are missing. The blind output adds `inspect` and `within` records and differs on relationship/state-claim kind, participant roles, direction, temporal state, and scope for location claims. There are 12 missing and 4 extra mention spans in this family.
- **B2:** Four gold `carry` records are missing from the non-archivist conversation forms; four `conversation` relations are extra on the archivist forms. Where carry is present, gold uses relationship kind and `agent` while blind uses event kind and `carrier`. Sixteen mention spans are extra.
- **B3:** Four gold `meet` records are reported missing; in four other items the gold `meet` record is paired against a blind `sign` record with field differences. Eight `spoke_with`/`encountered` records are extra. In four signer-uncertain items, blind abstentions/candidate sets disagree with gold. Mention span coverage differs substantially (60 extra, 8 missing).
- **B4:** All eight protection records differ in record kind and participant roles (`subject`/`object` in gold versus `protector`/`protected_person` in blind); the blind output also adds a temporal scope where gold has none. Eight mention spans are extra.
- **B5:** All 24 relationship/event records differ in predicate mapping: `workmate`/`correspond`/`pass` versus `colleague_of`/`communicate`/`handover`. Participant roles, transfer directionality, temporal fields, and evidence-span extent also differ. Evidence-span mismatches total 28 across B3 and B5. No paired-record modality or attribution differences were found; B6 polarity and modality match in its paired dispatch records.
- **B6:** All eight dispatch records use `dispatch` rather than gold `send`; directionality and temporal state/scope differ. Polarity and modality match in these paired records. Two negative-modal items are separately flagged as interpretive ambiguity.
- **B7:** All 16 gold `operational` state claims are missing (two per item: superseded earlier report and current later correction). The blind output produced no semantic records for these eight items; 24 mention spans are extra.
- **B8:** Four placement records differ in kind and predicate (`relationship`/`place_in` versus `state_claim`/`left_in`); four `tell` records are extra. Four missing spans, 16 extra spans, and four identity-partition disagreements were also recorded.

## Ambiguity status

4 items retain unresolved reference abstentions. 2 items flag a negative-modal dispatch interpretation for review. These are annotation notes, not adjudications.

## Per-item issue index

| Blind ID | DEV document | Family | Disagreement categories | Ambiguity |
|---|---|---|---|---|
| `803baff233534d2a1e8b3c37` | `29afbef6f6afeea148a3` | B1 | MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `394fb35cc1c7d75fc4d1451c` | `7173fedf04c555fa7011` | B1 | MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `39403dfb4c4689e64f11e89c` | `20439612cb3158a7f104` | B1 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `7720b345c3cbbc100e0a6a50` | `fe6ab33c9bab874ce4c3` | B1 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `43e62f9ce3a8a68356c16e93` | `843dcf742b893dddc92a` | B1 | EXTRA_SEMANTIC_RECORD, MISSING_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `db40878fb849069034f0eb14` | `288af0a3fddf0a79b11c` | B1 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `fe2566562ae25e96cf052d19` | `9fdb937c316750a4e5ff` | B1 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `0e02664ae1eb2f9c1d0df3e7` | `763dfac6798a3f190db0` | B1 | EXTRA_SEMANTIC_RECORD, MISSING_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `8304189829eb6ebe05b7ff46` | `5a89d7997e7fe98044a5` | B2 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |
| `9654fc73656a274e9862aa78` | `fce0dc76ae7a01d191ed` | B2 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `14d2b8c547d8c24e54434216` | `c0efc9cdc7a8cca77aa7` | B2 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `cc98f7d9358e18d3c1b0f176` | `08f3b4b1d7323378d6ba` | B2 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `ad7fa2e7e18f02b4389053b5` | `f0557dd54c56244a18e6` | B2 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |
| `08c697e403c3fd0a7e93e19e` | `3018e36f49e8040c7c75` | B2 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |
| `d997a5d89fb78e2448f160e6` | `3fb68c89b8bd0f8326aa` | B2 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `05820a4a1fe1584179e73864` | `9ba73ed2a55f568dcedb` | B2 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |
| `2e3a5a040617a5352f91bf2d` | `2dc533c3af36fdfd231f` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `1fb50c1f21879792f1b485ac` | `3178fe9ad0e514804fe9` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, MISSING_SEMANTIC_RECORD, UNRESOLVED_REFERENCE | unresolved_reference_abstention |
| `46060ea4be239f78fbd309c1` | `27892dda3face052342d` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `656b6c796fd2e51803096e11` | `bbc8b08b2040adda98ac` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `2bcebee59f4d95770556b9fe` | `da624360bfc196cd6592` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, MISSING_SEMANTIC_RECORD, UNRESOLVED_REFERENCE | unresolved_reference_abstention |
| `d0e5f085091f3eec001066ff` | `1ad25c947c70e4f9ab23` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, MISSING_SEMANTIC_RECORD, UNRESOLVED_REFERENCE | unresolved_reference_abstention |
| `6e501a2b024ffb360a91859c` | `160f6d95a04caefac1f5` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, MISSING_SEMANTIC_RECORD, UNRESOLVED_REFERENCE | unresolved_reference_abstention |
| `347df9d8da1b87f163476f4d` | `bfe806dd4b3573c6c172` | B3 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `28b24107b66319663883c366` | `fe0f4caa35ed87f65d96` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `089ca6f6940b94cbc921c495` | `8b8b53ca2ba32e9fabf7` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `5c8bf7ff84a5212fc5422626` | `804bc1bf4347a556d3ed` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `5c58984b3fb1626a50a0f239` | `72b4c8171ff5ea56ca0f` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `ff3078e7283f84a81d35126e` | `e70b2f21ad977a42059d` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `672bcdebe0d2840ae7450a90` | `c79d8f5cc67f41e38874` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `f3e2d8b1d44b4b1eecc26447` | `4ba52bcc553129703b55` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `3d724ebe9387658010dfbab7` | `bfe28eb3221a92f709b3` | B4 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `04da034cf33b70365d2d6b00` | `0325ce3cd963a4b15669` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `7d43e601ff9ebcc8ce2d0d58` | `353a065b216e633f0416` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `289068fab389d3d6b5972459` | `32f414bf855b14299bfc` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `a52cb1ba1a637c8f710bf4cc` | `7561c78b35c971bf2074` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `12399fcdd73b4264bd1c3220` | `885d6eae96e777df70ff` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `9f2aad325aea5228b4a25a4c` | `3543ca5c2d4f1c717b58` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `c1e1a9c566ee8d76924637db` | `b4d6c6dc0dc1178d4b9a` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `6d0e67fd7ca055c67ed530da` | `86dffb87b94b7693aedc` | B5 | SEMANTIC_RECORD_FIELDS | none noted |
| `09746e93f4a8b0f4516d7846` | `c773e20b2122a58dfd46` | B6 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `21cea0520259429cc35453e2` | `214a6d16012bd9ec145a` | B6 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `7d94c140d24935d6dabe4f76` | `74d627f1809b02806b3e` | B6 | SEMANTIC_RECORD_FIELDS | none noted |
| `9c6ff64a1e8ab0851a6e28d6` | `a97a9f285eeea7f08262` | B6 | SEMANTIC_RECORD_FIELDS | negative_modal_interpretation_noted |
| `8c63ea127b7e2eed77fcb687` | `2140087ffdd49c28800d` | B6 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `bb74ac54a3b83f184e6401e0` | `3a6e35dcd15f96b3f726` | B6 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `0e0ffcaae6056245bc3909d4` | `bc4809bf3fc9d6fb04e2` | B6 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | negative_modal_interpretation_noted |
| `23aa2f6903ea2b341c1f553d` | `205624f4403dd5aa7c1b` | B6 | EXTRA_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `4d69e9c2fb7163b411cba531` | `02552f1fe501c88be5e0` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `852e6ec76db8dbbd852960d8` | `5d059072f88bd62fd447` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `724f5f6886b2637a96cebc01` | `37de45162b49fcde8a26` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `f66941fab0493c2900a9fa04` | `b2bf369e075882a1472d` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `dc4e6ddf26a34980dd06bcd8` | `59a9c88e77398a9f3500` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `4e552dfa7e362478f982f59d` | `130435af51bd667ecf19` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `2ed65239849d8db3d57ef178` | `d110d8b1f119b0ee5c19` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `bbff2e9f2fd6b4fb1fce544d` | `791ce80d5ffc4b3af154` | B7 | EXTRA_MENTION, MISSING_SEMANTIC_RECORD | none noted |
| `51355abddec878e7f61abab6` | `3983438990136fb4d3f6` | B8 | EXTRA_MENTION, IDENTITY_PARTITION, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `dfd47737b42d0b344f6b818f` | `fae997a2bc6f917bec6a` | B8 | EXTRA_MENTION, IDENTITY_PARTITION, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `91b2fc56239e4056b38da1f9` | `ae3dece02187cb880e76` | B8 | EXTRA_MENTION, IDENTITY_PARTITION, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `4fd58ef7b04490656a4d3631` | `b913744c7226de9e8a95` | B8 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |
| `10e9583a783fafb6ad26fc94` | `09c4e8a5f28e506d1899` | B8 | EXTRA_MENTION, IDENTITY_PARTITION, MISSING_MENTION, SEMANTIC_RECORD_FIELDS | none noted |
| `0aed8cc7583ee0c18906b4d8` | `dd54d7d0a2f5fc5982c1` | B8 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |
| `184641cc8bb3fbee997d76c2` | `7f838c3719983bff88fb` | B8 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |
| `95b61c6283f4a382555fc09e` | `9afd941c461dfba2b2af` | B8 | EXTRA_MENTION, EXTRA_SEMANTIC_RECORD, SEMANTIC_RECORD_FIELDS | none noted |

## Comparison details

Mentions were compared by exact UTF-8 span and mention kind, entity type, and identity status. Identity partitions were compared over matching spans; unresolved references were compared by mention and candidate clusters. Semantic records were aligned by predicate, kind, participant roles, and cluster membership, then compared for kind, predicate, roles, participant identities, directionality, polarity, modality, attribution, temporal state and scope, and evidence-span offsets. Record IDs and cluster IDs were treated as local identifiers. The machine-readable file contains the item-level issue details.
