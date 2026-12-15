# V04-BINDING-RESCUE-CONTRACT · `fpi-00-frozen-plastic-interface-v04`

**Campaign:** `fpi-00-frozen-plastic-interface-v04`  
**Mandate:** `OWNER:GO · Stage 0A.2R v04 — The Binding Rescue Expedition (RISC)` (`Qualification: HOLD`)

---

## 1. Locked Architecture Ladder (No Combinatorial Search)

All learned candidate arms (`R2`–`R4`) consume the identical disk-sharded frozen `L14_conv + L15_global` word-sequence features (`TOKEN-OBSERVATION-ABI.json`), have **`<= 250,000` trainable parameters**, train for **`2` prospectively locked seeds (`20261202`, `20261203`)** with fixed `AdamW` (`lr = 2e-3`, `weight_decay = 1e-4`, `160` epochs, cosine schedule, batch size `32`), and receive **zero gold spans, role annotations, or hidden IDs at inference**.

| Arm ID | Type | Mechanism & Ontology | Max Params |
|---|---|---|---|
| **`R0_PooledRef`** | Linear + MLP (`v03`) | Frozen pooled `L15Q` (and `L14Q_L15Q` ref) refit on `DEV_B_TRAIN/TUNE` (+ transferred `v03` linear diagnostic) | Linear/MLP ref |
| **`R1_FullGrammar`** | Symbolic Ceiling (`non-E0`) | Complete public grammar parser across all declared `TRAIN`/`TUNE`/`CONFIRM` templates (ceiling only) | `0` (`non-learned`) |
| **`R1_TrainOnlyParser`** | Symbolic Floor (`non-E0`) | Deterministic public regex parser fitted ONLY on `DEV_B_TRAIN` templates (verifies unseen syntax cannot be solved without generalization) | `0` (`non-learned`) |
| **`R2_DirectRole_RISC`** | Learned RISC (`FF07` line) | Dual-depth (`4096`) direct `obs_ctx`, `obs_ent`, `qry_ctx`, `qry_ent` contiguous `SpanPointerHead` (`max_span_words=3`) + exact canonical BPE `E` matrix + pooled `rel`/`val`/`presence` heads + Organ E consistency compiler | `<= 250,000` |
| **`R3_OrderedRouter_RISC`** | Learned RISC (`FF09` line) | Dual-depth (`4096`) unordered `obs_arg1, obs_arg2` + `qry_arg1, qry_arg2` span pointers (`rank=24` shared projections) + **full-context ordered role router** consuming `[z_pre, z_a1, z_mid, z_a2, z_post]` (`Obs` + `Qry` outer & intervening tokens) + exact `E` + Organ E consistency | `<= 250,000` |
| **`R4_Antisym_RISC`** | Learned RISC (`FF09` antisym) | Query-anchored / dual-depth ordered operands with **antisymmetric orientation arbiter** $\Gamma(o; a, b) = g_\theta(o; a, b) - g_\theta(o; b, a)$ strictly for orientation between distinct candidate pairs, keeping `observed_presence`, `MISMATCH`, and `AMBIGUOUS_REPEATED` gates separate | `<= 250,000` |

## 2. Locked Auxiliary Loss Weights & Structural Controls

$$\mathcal{L} = 0.35\,\mathcal{L}_{\mathrm{span}} + 0.25\,\mathcal{L}_{\mathrm{role}} + 0.20\,\mathcal{L}_{\mathrm{direction}} + 0.15\,\mathcal{L}_{\mathrm{value}} + 0.05\,\mathcal{L}_{\mathrm{consistency}} + 0.05\,\mathcal{L}_{\mathrm{disjoint}}$$

- **`WeakSupervisionControl`:** $\mathcal{L}_{\mathrm{span}} = 0$ on best structural arm (`R2`/`R3`).
- **`LexicalOnlyControl`:** Linear probe on raw bag-of-word embeddings / span token IDs without L14/L15 context.
- **`SingleDepthControl`:** Matched `R2`/`R3` trained on `L14_conv`-only (`2048`) and `L15_global`-only (`2048`) vs dual-depth (`4096`).
- **Destruction & Invariance Controls:** predicate/role deletion, label-permuted correspondence destruction (verifying chance floor), consistent renaming equivariance, meaning-changing role swap, `NC_06` query-only leakage on balanced `NO_OBS`.
- **Diagnostic Oracle Ladder (`D0`–`D5`, zero operational credit):** `D0` native predicted, `D1` gold obs spans only, `D2` gold qry spans only, `D3` gold unordered operand spans, `D4` gold role assignments, `D5` complete public grammar reference.

## 3. Selection, Confirmation Gates & Hard Stop Rules

**TUNE Prerequisite Gate (ALL must hold on `DEV_B_TUNE` to unlock single-shot `DEV_B_CONFIRM`; otherwise STOP with ZERO confirmation contact):**
1. `observed_value >= 0.90`
2. `relation_role >= 0.90`
3. `same_ctx >= 0.60`, `same_ent >= 0.60`, `same_key >= 0.60`
4. `bin_role_swap >= 0.60` (`desired >= 0.75`)
5. `correspondence_3cls >= 0.60` (`desired >= 0.75`)
6. **`swap_recall >= 0.60`** (`desired >= 0.75`, measured on both 3-class and binary `SWAP`!)
7. `NC_06` query-only forced-choice BA `<= 0.40` AND upper 95% cluster CI `<= 0.45` (`NO_OBS` truth)
8. Exact complete `SemanticObservation` record accuracy & wrong-address rejection (`0` erroneous wrong-key writes when `MISMATCH` or `NO_OBS`!).

**Confirmation Rule:** Evaluate the single `DEV_B_TUNE`-winning qualified arm (+ fixed `R0`, `R1_Full`, `R1_TrainOnly` comparators) **exactly once** on `DEV_B_CONFIRM` (counterfactual microinstrument + `STREAM_CONFIRM_SLICE`). No reselection, no threshold weakening, no Stage `0A.3` execution, no protected data access.
