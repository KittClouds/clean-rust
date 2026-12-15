# THE LINGUISTIC ATLAS (`LA-00–LA-01`)

**Canonical Location:** `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\`  
**Campaign:** `linguistic-atlas-la-00-foundation-v01`  
**Authorization:** `OWNER_GO__CONSTRUCT_GROUNDED_LINGUISTIC_ACQUISITION_BANK`  
**Qualification:** `HOLD` | **Authority:** `proposed` exploratory research and dataset construction only

## Purpose

THE LINGUISTIC ATLAS is a reusable, independently governed linguistic acquisition bank for Kinetic Kammi. Its primary mission is to support the acquisition and investigation of generalizable computational linguistic competence using independently grounded observations across multiple source ontologies without destructive label flattening, hidden neural teachers, or protected evaluation leakage.

Its immediate consumer is `DV-00A.3b · Camp III-B.2 · The Generalization of Admission`, while remaining architecturally open to Alex, Chrysalis, Discovery Virus, GENESIS, Phoenix, Memory Ascent, FIREFLY, FPI, and Neural Armor.

## Directory Layout

- `governance/` — Charter, execution contract, data governance, Drive D: storage contract, annotation authority policy, qualification custody design, licenses, and provenance ledgers.
- `sources/` — Immutable revision-pinned raw sources (`raw/`), acquisition manifests (`manifests/`), and rejected/quarantined records (`rejected/`). Official test splits are excluded at acquisition.
- `normalized/` — Canonical UTF-8 byte-grounded documents (`documents/`), native + reconstructed annotations (`annotations/`), source-coordinate mappings (`source-mappings/`), and versioned ontology mappings (`ontology-mappings/`).
- `populations/` — Four separated populations: `atlas-a-natural/`, `atlas-b-contrastive/`, `atlas-c-mechanistic/`, and reserved `atlas-q-qualification/`.
- `views/` — Task-specific non-duplicating views (`discovery-virus/`).
- `partitions/` — Deterministic document/family/root-firewalled developmental splits (`acquisition/`, `qualification/`, `calibration/`, `developmental-evaluation/`).
- `tooling/` — Reproducible acquisition, normalization, validation, partitioning, and inspection scripts.
- `audits/`, `reports/`, `receipts/`, `registrations/`, `logs/`, `scratch/` — Scientific atlases, validation receipts, benchmarks, Kammi V3/Library registration artifacts, and Drive D:-confined scratch/cache directories.
