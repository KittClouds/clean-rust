# BANK-06 · BONSAI-BANK-06 / DSA-01
## Experiment Identity Resolution, Ancestry & Residual Audit Inheritance

**Preparation Package Status:** **`BANK_INSTRUMENT_PREPARATION_ONLY`** (`BANK_EXECUTION_NOT_AUTHORIZED`)  
**Science Experiment ID:** **`BANK-06`** (`BONSAI-BANK-06 · DSA-01` — *Defeater-Aware Operational State-Action Prediction*)  
**Separate Engineering Study ID:** **`ENG-IDX-01`** (*Persistent Revision-Aware Documentary Section-Index Engineering Study*)  
**Date:** `2026-11-25`

---

### 1. Formal Experiment Identity Resolution (`BANK` & `JEV` Lineage)

An exhaustive read-only survey of `experiments/` and `docs/` established every prior `BANK`, `JEV`, and `BONSAI-05 / OSG` allocation:

| Program / Lineage | Existing IDs in Repository | Disposition & Relationship to `BANK-06` |
|---|---|---|
| **`FF-S15-BANK` (`01`–`05`)** | `ff-s15-bank-01` (`BANK-v1`, postmortem 2026-09-30), `ff-s15-bank-02` (`BANK-v2`, v0.7 sealed), `ff-s15-bank-03` (`BANK-v3`, v0.1 scaffold), `ff-s15-bank-04` (`BANK-v4`, audited in `OSG-00-ANCESTRY-AND-DELTA.md`), `ff-s15-bank-05` (`BANK-v5-bounded-inquiry-20261118-v01`), plus `ff-s15-bank-expanded-01`, `frizz-bank-v4-engine-v01`. | **Occupied `01`–`05` (`100%` untouched).** `BANK-06` advances cleanly past `05`, inheriting `BANK-v4`/`BANK-v5` lessons on public-vs-hidden firewalls, deterministic permission vs physical legality separation, and dependency clustering without importing prior split rows. |
| **`JEV-*` Series** | `jev-decision-world-v01/02`, `jev-corpus-bridge-v01`, `jev-frozen-readout-v01`, `jev-frozen-saturation-v04`, `jev-frozen-scaling-v05/06`, `jev-information-density-v08*`, `jev-l1-stage-*`, `jev-lfm-variable-v07`, `jev-semantic-stress-v03`, `jev-zero-training-recon-v01`. | **Parallel frozen-representation substrate (`100%` untouched).** Provides explicit `WorldTemplate -> SampledWorld -> EvidenceState -> DecisionState -> GoldDistribution` layering rule (`sampled truth != gold probability`, `docs/jev-like-latent-decision-world-schema-v0.1.md`). |
| **`BONSAI-05 / OSG`** | `OSG-00`, `OSG-01`, `OSG-02`, `OSG-02-R1`, `OSG-03`, `OSG-03-G9` (`osg-03-g9`), `bank-design-draft`. | **Immediate empirical parent (`100%` untouched).** `OSG-03-G9` established `BBT-G9-01`–`BBT-G9-05`, motivating state-action consequence prediction after `G9` failed static qualification. Reserved tracks `OSG-04`, `G9-R1`, `WTNS-009`, `OSG-02-R2` remain closed/unopened. |

**Resolution Ruling:** Allocate **`BANK-06`** (`BONSAI-BANK-06 · DSA-01`) for the predictive science instrument under `experiments/bonsai-05-osg/experiments/bank-06-dsa-01/`, and allocate a strictly separate engineering study ID **`ENG-IDX-01`** for the supporting section-index design (`section-index-design/`) so engineering benchmarks and predictive qualification remain independently governed.

---

### 2. Cryptographic Parent Bindings (Verified Intact Pre-Preparation)

- `OSG-03-G9-CLOSEOUT-MANIFEST.json`: `f275492d5951f8dc6be5e55db8e82eee4457949378751a74d2c2b4ee3355c6ca` (`ACCEPT_NEGATIVE_QUALIFICATION_RESULT`, permanently frozen)
- `OSG-03-G9-HANDOFF-RECEIPT.json`: `2767eb567a1c4a377c0e1cf2e5e9c1b41fec2db13594a312c7d963ec829a50d0`
- `BANK-PRELIMINARY-DESIGN-AND-INDEXING-MEMO.md`: `1e7873fbeedb34e13b35bb499e93390351117415e1c08f18add2224fed07454e`
- `OSG-03-G9-CAPABILITY-AND-BBT-REGISTRY.json`: `8247ae5a93f1846e5f4e53501c601bc1da66c9b4ea2ff9ed4ae3bef480bd3b67`

---

### 3. Resolution of G9 Residual Audit Boundaries Carried Into `BANK-06`

1. **Wrapper Byte-Indexing Check (`AUDIT-01`):** Direct source inspection of `osg-03-g9/scripts/run_frozen_frizz_and_g9.py` (lines 76–78, 129) and `D:\wtns008\v01-freeze\source.zip:menu_v07.py` (lines 214, 260, 463) confirms `raw = {"before": b_bytes, "after": a_bytes}` uses **raw UTF-8 `bytes` byte-offset slicing** (`raw[side][bs:be]`), not Unicode character indexing. Forward invariant for `BANK-06` & `ENG-IDX-01`: every executable script—including Python orchestration and adapter glue—must be pre-committed before fresh evaluation exposure, and byte slices must decode cleanly under strict UTF-8 validation (`errors="strict"`).
2. **Statistical Dependency Clustering (`AUDIT-02`, `AUDIT-05`):** Reused evidence blobs, shared revision ancestry, and paired budget slices must never enter hypothesis tests as independent samples. `BANK-06` assigns one immutable `dependency_cluster_id` per generative world family and enforces cluster-bootstrap / family-level sequential evaluation.
3. **Complete Machine-Readable Exposure Ledger (`AUDIT-03`, `AUDIT-04`, `AUDIT-06`):** Every surveyed, generated, or rejected artifact records separate `enumerated` vs `content_inspected` ledger states with canonical SHA-256 hashes, strict separation of genuine task completion from non-closure (`ABSTAIN`/`Unresolved`), and uncollapsed multi-dimensional resource ledgers.
