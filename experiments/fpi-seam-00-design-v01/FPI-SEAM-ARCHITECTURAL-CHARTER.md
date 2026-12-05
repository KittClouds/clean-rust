# FPI-SEAM · Architectural Charter (`FPI-SEAM-00-DESIGN-V01`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD` · `New neural fits: 0`. This commission contains no executed training, evaluation, or sealed confirmation runs.

## 1. Purpose & Camp Transition

Camp III (`III-T0`, `III-G`, `III-H1`, `III-DYN`, `III-C`) completed the anatomical investigation of acquired plastic matrices `P in R^{16 x 16}` inside frozen `PlasticCTMFastPW64` (`W=64`, `~193,088 B` parameters). Those experiments isolated the exact boundary forcing **Camp IV (`FPI-SEAM`)**: asking one `256`-float matrix `P` to simultaneously hold immediate execution logits (`r = A p + c`), drive recipient `gru_obs` recurrence (`W_{R,P} P z_t`), and absorb bounded rank-1 plasticity updates (`||P||_F <= 4.0`) creates structural coupling that breaks cross-seed continuation (`0/4` panels in `III-DYN`, `72.2%` immediate step-0 clipping) and resists further cross-host alignment.

`FPI-SEAM-00` specifies clean mathematical and software seams decoupling:
1. **Execution representation (`e`)** — what the organ believes right now to answer queries;
2. **Developmental representation (`d`)** — compact additional memory required solely to support valid future updates, ambiguity tracking, and preservation;
3. **Host adapter** — typed translation between host-specific observables/frames and canonical organ inputs;
4. **Update operator (`U`)** — deterministic state transition `(e^+, d^+) = U(e, d, xi)` separable from query readout `Q(e, x)`;
5. **Preservation & resource contracts** — independent normative budgets and constraint preservation rather than global rescaling.

## 2. Scope Boundaries & Cross-Laboratory Discipline

- **Cross-referenced inputs (read-only):** FPI Stages `0B.2B-I` through `III-C`; `FIREFLY III–XVI` continuity/retraction/economics notes ([note_29449c070fe84da8](file:///c:/code%20land/clean-rust/AGENTS.md)); `Claudia` computational anatomy; `BANK` exact finite-information bounds. Zero execution is commissioned in external laboratories.
- **Honest Custody & Authority:** All design artifacts carry `record_role: "design_commission"`, `execution_authorized: false`, `authority_status: "proposed"`. `54 DEV_CONFIRM` remain sealed and unmaterialized; future staged gates (`SEAM-01..05`) each require separate Owner GO and prospective benchmark budgets.
