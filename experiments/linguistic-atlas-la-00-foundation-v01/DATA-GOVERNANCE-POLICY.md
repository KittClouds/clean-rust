# Data Governance & Annotation Authority Policies

## 1. Data Governance Policy (`DATA-GOVERNANCE-POLICY`)

- **Split Firewall:** Official test splits of public corpora (`Few-NERD test`, `GUM test/test2`, `WNUT17 emerging.test*`, `CrossNER test.txt`, `MultiCoNER v2 en_test.conll`) are never downloaded into `sources/raw/` or `normalized/`.
- **Sealed Lab Firewall:** Existing laboratory sealed holdouts and custody assets are never read, referenced, or linked into Atlas acquisition views.
- **Source Immutability:** Raw files in `sources/raw/` are pinned by exact Git commit SHA or Hugging Face revision SHA, SHA-256 checksummed, and marked read-only (`attrib +R`).
- **License & Privacy Separation:** Per-corpus and per-document licenses (`CC-BY-4.0`, `CC-BY-SA-3.0/4.0`, `CC-BY-NC-SA-3.0/4.0`, `SBC_RESEARCH`, `UGC_NON_REDISTRIBUTABLE`) are preserved on every normalized document. `GUM/reddit` (redacted text + Reddit TOS) and `CrossNER/conll2003` (Reuters RCV1) are strictly excluded.

## 2. Annotation Authority Policy (`ANNOTATION-AUTHORITY-POLICY`)

- **Grounded Authority:** Only human-adjudicated or independently authored corpus annotations (`source_corpus`) and explicitly documented deterministic contracts (`deterministic_contract_derived`) may enter `Atlas-A` and `Atlas-B`.
- **Teacher Prohibition:** `GLINER-multi-task-synthetic-data` (Llama-3-8B pre-annotated) is rejected (`REJECT_WITHIN_SCOPE`). Any future machine-assisted lane must be isolated in a separate ungrounded namespace.
- **Disposition Separation:** Every mapped Discovery Virus observation carries explicit supervision state (`ENTITY_TYPED`, `ENTITY_TYPE_UNKNOWN`, `ENTITY_OUT_OF_ONTOLOGY`, `NON_ENTITY`, `PARTIAL_BOUNDARY`, `UNANNOTATED`, `AMBIGUOUS`). Native labels are never overwritten by mapped DV labels.
- **Coverage Justification:** Derived negative intervals are emitted only inside documents whose contract coverage status is `COMPLETE_WITHIN_DECLARED_SCOPE` for the target mention category, and every negative carries its derivation rule and coverage justification.
