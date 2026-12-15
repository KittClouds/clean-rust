# Cross-Lab Inheritance Matrix (`DV-00A.3b-M`)

**Campaign:** `discovery-virus-dv-00a-03b-mechanism-v01`  
**Inherited Artifacts Read:** `art_38f415038381ab8b` (SBP-06), `art_eb8d83f2f5164ab7` (CA-3), `art_a3d8009e5fa2c09d` & `art_9033674b89f5e757` (CA-4), `art_9673877e5f408b08` (FPI-SEAM-01G), `art_2e742dcba004698b` (Kestrel R13 Phase 0 Audit)

## 1. Operational Translation into `DV-00A.3b-M` Mechanisms

| External Lab Finding | Empirical Constraint | Translated Mechanism in `DV-00A.3b-M` |
|---|---|---|
| **FIREFLY `CA-3`** (`art_eb8d83f2f5164ab7`) | Independent informative observations rescue rank in `120/120` cases vs `0/120` redundant; ordinary batch solver ties under equal information | **Stage M5 (`SG0..SG5` + `+8/+16/+32` paid ladder):** directly tests whether diverse/uncertainty-selected observations outperform redundant/random at identical label budgets, benchmarked against ordinary batch L2-logistic |
| **FIREFLY `CA-4`** (`art_a3d8009e5fa2c09d`, `art_9033674b89f5e757`) | Recipient alignment gave `47.03%` MSE drop on anisotropic regime, `0%` on isotropic, `-40.35%` *harm* under noisy calibration, and exact system-ID tie | Tests counterfactual & group-balanced alignment cleanly against ordinary pooled supervised fit (`M1`/`M2`); refuses to claim novelty where pooled/batch ties, and tests noisy/ambiguous regimes honestly (`GM10`) |
| **FIREFLY `SBP-06`** (`art_38f415038381ab8b`) | Observationally identical public twins (`.4921` access) cannot resolve hidden states without additional evidence | **`GM10` Ambiguous Public Twins (`Stage M7/M9`):** measures entity admission (`q(x)` succeeds), explicit type abstention (`ENTITY_TYPE_UNKNOWN`), and post-disambiguation recovery when context is supplied |
| **FPI `SEAM-01G`** (`art_9673877e5f408b08`) | Acquisition method & execution kernel are distinct; ordinary exact 30B incumbent can dominate specialized geometry | **Stage M2 (`K0..K4`):** physically separates training method from unified single-traversal sparse `5`-channel execution `[w_e^T; W_t] x + b` (`K3`/`K4`), verifying exact numerical/decision parity |
| **Kestrel `Phase 0` Audit** (`art_2e742dcba004698b`) | `180/360` gold rejected as `NonEntity` yet `157/180` had right argmax type (`median -3.03` vs `-17.49` distractor margin) | **Stages M0/M1/M7:** reconstructs full exact vs distractor margin distributions (`M0.2`), separates admission threshold from conditional typing (`M2`), and refuses to import Kestrel's pretrained weights |
