# Track B (`0B.2B-Meta`) Specification — `E2-OP` Support/Query Acquisition ABI

- **Campaign:** `fpi-00-acquisition-witness-0b2bi-v01` (`FPI-00-0B2B-I-INSTRUMENT-V01`)
- **Posture:** Prospective interface specification for future **separate** offline training (`DEV_TRAIN_0B2B` / `DEV_TUNE_0B2B` / `DEV_CONFIRM_0B2B`). **Never presented as zero-retraining transfer from Stage `0B.1`.**

---

## 1. Public Observation & Immediate Feedback Vectors (`d_in = 32`, `3` Classes)

Notice that choosing a clean `d_in = 32`, `d_out = 3`, `d_fb = 20` layout preserves Stage `0B.1`'s exact hidden layer tensor dimensions (`W64`) and **exact fast-weight update law (`apply_P_delta_update`)** while replacing entity/relation bindings with lossless public `GF(3)^4` support/query semantics:

| Slice in `x_t in R^{32}` | Width | Public Semantics in `E2-OP` | Disjoint / Anti-Leak Lock |
|---|---:|---|---|
| `[0:12]` | `12` | Current operand `x_t = (x_0, x_1, x_2, x_3) in {0,1,2}^4` as `4 x 3` exact one-hot trits | Zero lexical dependence on `w, b` |
| `[12:14]` | `2` | Phase indicator `[is_support, is_query]` (`[1,0]` for `t < k_supp`; `[0,1]` for queries) | No terminal support flush during queries |
| `[14:16]` | `2` | Operation slot / context register selector (`0` during primary single-rule acquisition) | Future multi-op context ready (`P_blocks[2,16,16]`) |
| `[16:32]` | `16` | Reserved zero padding (`0.0`) under primary immediate-feedback `E2-OP` | Prevents order/metadata shortcut bits |

- **Immediate Support Feedback Vector (`fb_vec in R^{20}`):** Delivered at the end of every support step `t < k_supp` (`due_step = t`): `[0:12]` encodes `x_t` (source operand `4 x 3` one-hot), `[12:15]` encodes `y_t = (w . x_t + b) mod 3` (`3`-class one-hot), `[15:20]` encodes `[age=0, is_auth=1, block_id=0, 0, 0]`.
- **Evaluator/Participant Separation (`PUBLIC-ONLY`):** The participant receives ONLY `(x_t, phase_bits)` at inference and `fb_vec` after each support prediction. `(w, b)` and true query targets never enter any participant structure.

---

## 2. Preserved `PlasticCTM_FastP_T4` Core & Declared ABI Adapter Changes

| Component | Preserved from Stage `0B.1`? | Declared Difference in `E2-OP` |
|---|---|---|
| Normalized delta fast-weight law `apply_P_delta_update` | **100% Preserved** (`P_MAX=4.0`, `LAMBDA_P=0.02`, `E_MAX=4.0`, `ETA_0_DEFAULT=0.90`, `Z_MIN_RAW=0.25`, `Z_SKIP_TOL=1e-4`, `2 x 16 x 16` blocks) | None — identical CTM inner loop & update equations |
| Query scoring freeze lock | Enhanced per Gate 07 | All `Delta P`, `lambda_P` decay, and authoritative feedback updates **strictly bypassed during `is_query == 1` steps** |
| Slow checkpoints & `DEV_*` populations | **Strictly Fresh & Independent** | Trained strictly from fresh random seeds on `DEV_TRAIN_0B2B`; never mixed with Stage `0B.1` `.pt` weights |
