# DV-BANKV2-00 · Append-Only Reconciliation & Hardening Addendum (`V01.1`)

**Parent Bank Run:** `research:run:dv-bankv2-00:dv-bankv2-00-v01:a001` (`100%` immutable; zero tables/views/receipts modified in place)  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research bank  
**Independent Replay:** `5 / 5` `ALL_REPLAY_CHECKS_PASS` ([ADVERSARIAL-REPLAY-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/ADVERSARIAL-REPLAY-RECEIPT.json))

## 1. Population vs. Admission Stratification (Section 8)

`DV-BANKV2-00` is a **collection of separated scientific responsibilities**, not a single homogeneous training or evaluation population. Downstream consumers must select explicit strata from [CONSUMER-RESPONSIBILITY-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/CONSUMER-RESPONSIBILITY-MANIFEST.json) and `D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00\views\operational\stratified\`:

| Stratum | Source (`Authority`) | Capabilities | `DA-ACQ` | `DA-CAL` | `DA-SELECT` | `DA-FRESH` |
|---|---|---|---:|---:|---:|---:|
| `joint_general_domain` | `Re-DocRED` (`H2`, `PARTIALLY_ANNOTATED`) | `K=4` typing + `IDENTITY` + `SEMANTIC_RELATION` | `459` | `152` | `158` | `133` |
| `typed_recognition_only` | `UNER_English-EWT` (`H1`, `PARTIALLY_ANNOTATED`) | `PER`/`ORG`/`LOC` typing only (`0` coref) | `256` | `111` | `77` | `256` |
| `identity_only_literary` | `FantasyCoref` (`H1`, `COMPLETE_WITHIN_DECLARED_SCOPE`) | Literary `IDENTITY` (`OMNISCIENT_WRITER_GOLD` vs causal audit) | `107` | `32` | `32` | `20` |
| `biomedical_ooo_plus_identity` | `CRAFT v5` (`H1`, `COMPLETE_WITHIN_DECLARED_SCOPE`) | Biomedical `OOO` + `IDENTITY` + `APPOSITION` + `CONTAINMENT` (`type_sup=false`) | `17` | `20` | `8` | `22` |
| **Cleared Operational Total** | — | — | **`839`** | **`315`** | **`275`** | **`431`** |
| *Excluded (`LA2-X`)* | `SciER` (`H1`, paper text clearance pending) | Excluded from cleared operational views | `52` | `20` | `8` | `10` |

## 2. Independent Audit Seam Reconciliations (Section 9)

Every discrepancy surfaced in the independent review was verified directly against physical Parquet tables and raw source files on Drive D: (`R05` in [ADVERSARIAL-REPLAY-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/ADVERSARIAL-REPLAY-RECEIPT.json)):

1. **`LA-02` Occurrence & Historical Edge Deltas (`229,553` vs `229,239`; `168,458` vs `167,649`):**
   - `da_reg_occurrences.parquet` (`327` docs = `227` GUM + `100` LitBank) contains `94,471` occurrences and `168,458` relationships (`LA2-G3`/`LA2-G6`).
   - `atlas:document:gum:GUM_court_mental` (`la02_partition = "DA-REG-EXCLUDED"`, `la01r_strict_admitted = false`) carries exactly **`314` occurrences** and **`809` relationships**.
   - Excluding `GUM_court_mental` leaves **`326` active `DA-REG` docs** with `94,471 - 314 = 94,157` occurrences (`229,553 - 314 = 229,239`) and `168,458 - 809 = 167,649` relationships (`LA2-H`).
2. **`LA-02` Registration Gate (`LA2-G13` `false` vs `REGISTRATION-READBACK.json` `true`):**
   - `la-02-discourse-v01/manifests/GATE-DISPOSITION.json` was frozen at Stage `LA2-8` *before* Stage `LA2-9` registration ran (`"Pending Stage LA2-9..."`), and Stage `LA2-9` subsequently wrote `REGISTRATION-READBACK.json` without mutating the frozen Stage `LA2-8` receipt.
3. **`Re-DocRED` Screening (`LA-02` vs `DV-BANKV2-00` both retaining `902` docs):**
   - Exact document-ID symmetric difference between `LA-02` and `DV-BANKV2-00` is **`0`** (`902 == 902`).
   - Both filtered the same `3,553` (`3,053 train_revised + 500 dev_revised`) input docs; intermediate rejection bucket counts shifted solely because `LA-02` checked 6-gram overlap (`2,248`) *before* `short/sparse` (`352`), whereas `DV-BANKV2-00` checked `short/sparse` (`868`) *before* `screen_fresh` (`43` sentence + `1,730` 6-gram), with `10` GUM title exclusions in both.
4. **`FantasyCoref` Story Count (`171 + 10` prose vs `191` materialized):**
   - `SOURCE-ROSTER-AND-LANES.json` copied `"10 stories"` from `emorynlp/FantasyCoref`'s `README.md` prose, whereas the pinned `data/GFT_split1/dev.english.v4_gold_conll` on disk contains **`20`** `#begin document` stories (`171 train + 20 dev = 191` admitted, `0` excluded).
5. **`Re²-DocRED` Added Relation Counts (`22,116` vs `7,056`):**
   - In `stage_02_normalize_and_firewall.py`, `stats_acc["re2_llm_added_relations"]` (`22,116`) incremented inside `parse_redocred_and_re2()` across `2,632` `Re-DocRED` documents *before* `screen_fresh()` rejected `1,730` overlapping Wikipedia documents. Only **`7,056`** LLM-assisted triples belong to the `902` admitted `Re-DocRED` documents (`LA2-X`).
6. **Adversarial Perturbation-Invariance (`R04`):**
   - Injecting adversarial mutations into `70,299` `DA-FRESH`/`DA-SELECT` evaluator observations and `97,475` evaluator relationships produced **bit-for-bit identical SHA-256 digests across all `10/10` operational and stratified views** (`da_fresh_operational`: `d457a3103edcbad92cc55a79c86edaad57f18a285e713e7b9bca5f1644965e6b`, `da_select_operational`: `b7684b96bb077576f2bba068acf7b62b3058113c69436c02b4bf6c3ed76ddadd`).
7. **Physical Bank Integrity ([PHYSICAL-BANK-INTEGRITY-MANIFEST.json](file:///C:/code%20land/clean-rust/experiments/dv-bankv2-00/receipts/PHYSICAL-BANK-INTEGRITY-MANIFEST.json)):**
   - Exact byte sizes and 64-hex SHA-256 hashes recorded and re-verified (`0` mismatches across `39` physical files, `51,887,434` bytes of Parquet tables, partition refs, and views; `documents.parquet`: `051663476701e2da01fd199030a0cbbce62bbb8c6faae3b0a5b6b2cdd0ba2748`, `observations.parquet`: `c4dfe1d679b0a10e16fea4dacab2b2910966aeac0011a76971bbe06fa3c6059b`, `relationships.parquet`: `0fff13006680d1748a58022d2e70bdb1cd4294087c3f27d570455a1f5af2faac`, `geometry.parquet`: `7623b23e5abd559ce9195ba453e39d0dba5f56e6b741601b2f249ffd5afdb313`).
8. **Cross-Partition Replay (`R02`):**
   - Independent replay from `documents.parquet` confirmed `0` root overlap and `0` component overlap across all 5 active partitions. Tokenized boilerplate/idiom 6-word sentences (`4`–`12` per pair, e.g., CRAFT funding/manuscript statements, FantasyCoref stock dialogue, SciER split citation fragments) are logged transparently without cross-document root leaks.

## 3. FRAME Disposition (Section 10)

`FRAME` curated (`Zenodo 21981061`) remains `PENDING_MANUAL_DROP_ZENODO_TIMEOUT` (`agent:pain:dv-bankv2-00:zenodo-frame-fetch-timeout`). Its pure-stdlib UIMA XMI UTF-16→UTF-8 converter passed a synthetic non-BMP test, which does **not** certify processing of the actual FRAME population. `DV-BANKV2-00` will **not** be re-run in place; when `data.zip` is manually placed into `D:\Kinetic-Kammi\Research-Banks\DV-BANKV2-00\sources\manual_drop\frame_curated_21981061\`, it will be ingested into an **immutable successor (`DV-BANKV2-01`)** preserving `DV-BANKV2-00`'s cross-bank exposure assignments.
