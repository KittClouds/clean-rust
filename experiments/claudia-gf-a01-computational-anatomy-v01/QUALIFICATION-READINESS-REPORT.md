# QUALIFICATION-READINESS-REPORT · `CLAUDIA-GF-A01`

**Qualification Disposition:** **`HOLD`**  
**Scope Status:** Authorized Exploration Complete (`Expedition 00` through `Expedition 05`). Zero protected splits (`TRANSFER`, `IID_AUDIT`, `MECHANISM_TRANSFER`, `JOINT_TRANSFER`, `BANK-06`, `SEALED`) accessed.

---

## 1. Six Independent Readiness Dispositions

| Assessment Dimension | Disposition | Primary Evidence Anchors |
|---|---|---|
| **1. Demonstrated Capability** | `HIGH (CURRICULUM) / BOUNDED (BANK)` | [CAPABILITY-REPORT.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/CAPABILITY-REPORT.md): `e1`, `rgcn_v3`, `tp_v3`, `e4` reach `0.9756–0.9922` `DEV_IN` root and `1.0000` `DEPTH`/`SIZE`; `BANK-v4/v5` bounded by `Sokoban` (`0.5957`) & `PZU` (`0.8125`). |
| **2. Developmental Opportunity** | `HIGH` | [DEVELOPMENT-REPORT.md](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/DEVELOPMENT-REPORT.md): Replacing `E1`'s `TPv2` core with `TPv3`, addressing `Sokoban` `next_state` & `PZU` `ACT` over-prediction, fixing `R=12` `DEV_IN` drift (`0.961`), and eliminating entity-insertion sensitivity (`0.0996`). |
| **3. Qualification Readiness** | **`HOLD`** | No retraining or protected-split evaluation authorized in A01. `BANK-v4` `Sokoban`, `BANK-v5` `PZU`, and multi-arch unification remain open pre-qualification items. |
| **4. Computational Economics** | `FAVORABLE` | `e1` (`7.313 ms/root`), `rgcn_v3` (`5.658`), `tp_v3` (`4.441`), extracted `ORG-01..03` (`7.645`), `gf_oracle` (`1.454`) all run comfortably on CPU 2-threads `< 1.3 GiB` incremental RSS. `ORG-01` needs only `4,901` params (`0.45%` of `E1`). |
| **5. Extraction Readiness** | `READY (E1 / TPv3 / RGCNv3) | BLOCKED (E4)` | [NATIVE-EXTRACTION-RECEIPTS.json](file:///C:/code%20land/clean-rust/experiments/claudia-gf-a01-computational-anatomy-v01/NATIVE-EXTRACTION-RECEIPTS.json): `E1 -> ORG-01/02/03` verified at `0.000000` round-trip delta across `1,536` DEV roots; `E4` documented as `LIMITED_TIGHTLY_COUPLED_NEGATIVE`. |
| **6. Transplantation Readiness (`A02`)** | `READY_FOR_SCOPED_DESIGN (NOT EXECUTED)` | `A02` cross-host transplantation was out of scope; `ORG-01` (`TPSeamOutput [B, N, 67], [B, N, N, 26]`) and `ORG-02` (`ReasoningState`) provide concrete candidate interfaces for a future gated `A02` proposal. |

---

## 2. Gate & Control Compliance Summary

- **Custody & Mirror Integrity:** `368/368` C: mirror SHA-256 verified against D: preservation receipt; `SEALED.json` and `claudia-gf-v01` untouched.
- **Scorer & Instrumentation Controls:** `NC-A01..NC-A08` all passed; raw-logit tie checks caught spurious `argmax==0` inflation on weak `BANK` models (`23`/`27`/`18` on V4).
- **Evidence Hierarchy Separation:** `CA03` (accessibility) rigorously separated from `CA04` (causal control, e.g. `E4` `q_tp`: `0.9783` MLP vs `0.0000` causal flip) and `CA06` (native extraction).
- **Mandatory Post-A01 Holds Before Qualification:** (a) Owner `A02` authorization if transplanting `ORG-01`/`ORG-02` across non-curriculum hosts; (b) `BANK-v5` `PZU` & `BANK-v4` `Sokoban` failure repairs validated on `DEV`; (c) zero Oracle-router leakage (`NON-ROUTABLE` union ceilings cannot be promoted).
