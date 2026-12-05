# PLASTIC-COMPUTATION-CONTRACT · `fpi-00-plastic-interface-0b-v01`

**Mandate:** `FPI-00 · Stage 0B — The Plastic Interface`  
**Posture:** `DESIGN_ONLY` (`execution_authorized: false`, `Qualification: HOLD`)  
**Compute Envelope:** Strictly CPU-only (`CUDA_VISIBLE_DEVICES="-1"`), `2` threads, `0x4000` BelowNormal, `<= 2,048 MiB` incremental process-tree RSS, `>= 2,048 MiB` host RAM free, `<= 7,200 s` cumulative CPU initial allocation, `<= 1,800 s` wall per phase.

---

## 1. Scientific Mandate & Preserved Boundaries

Stage `0B` tests the core hypothesis of `PRE-FPI` (`note_604c8151c0894362`):  
**Does an explicit experience-dependent mutable transformation $P_t$, distinct from retained content memory $M_t$, provide measurable computational benefit over matched non-plastic recurrent controllers, within-event recurrent unrolls (`CTM`-inspired), addressable retained-memory controllers (`CMM`-inspired), and frozen Stage `0A.3-T` references?**

### Non-Negotiable Constraints
1. **No neural-binding reopening & zero LFM3/GPU contact:** Retain pure symbolic/typed **`E2-T_TYPED_PUBLIC_OBSERVATION`** exclusively (`v01`–`v04` neural sensor failures & `Stage 0A.3-T` frontier preserved untouched).
2. **Fresh developmental populations:** The `32` Stage `0A.3-T` clusters (`DEV_CONFIRM` exposed) are retired from fresh confirmation testing. Construct fresh disjoint vocabularies + world seeds (`FRESH-POPULATION-DESIGN.json`).
3. **Zero hidden oracle leakage:** Never pass `world_seed`, `family`, `track`, `feedback_mode`, `step`, `source_step`, `due_step`, `regime_phase`, `target_index`, `world_state`, `false_ev`, or generator `(cid, eid)` slot IDs. Delayed-8 feedback delivers ONLY `{source_handle, source_key, true_value}` at `due_step`.
4. **No unmatched parameter/compute substitution:** Every comparison uses identical `E2-T` encoders, widths (`W in {32, 64}`), within-event unrolls (`T in {1, 4}`), and `<= 50,000` total `(fixed_trainable + mutable_P + retained_M)` parameters/elements.

---

## 2. Explicit Mathematical Separation of State Roles

For event step $t \in \{0,\dots,63\}$ and within-event refinement tick $\tau \in \{1,\dots,T_{\text{within}}\}$:
1. **Slow Offline Parameters ($\theta, \phi$):** Learned ONLY during `DEV_TRAIN` via BPTT (`2` seeds, `<= 12` epochs, `<= 1,000` optimizer steps) and **100% frozen** during `DEV_TUNE` and `DEV_CONFIRM`.
2. **Fast Within-Event Controller State ($h_\tau \in \mathbb{R}^W$):**
   $$h_{t,\tau} = F_\theta\Big(h_{t,\tau-1},\ x_t,\ M_{\text{read}}(M_t, q_t, o_t),\ P_t \, a_{t,\tau}\Big)$$
   with readout $p_t = \text{softmax}(\text{Head}_\phi(h_{t,T},\ x_t,\ M_{\text{read}}))$.
3. **Retained Associative Content ($M_t \in \mathbb{R}^{8 \times d_m}$):** Typed key-indexed content memory (`d_m = 8`, `64` floats = `256` bytes/world) read/written by canonical public world-local addresses `(local_ctx, local_ent, rel_id)` — stores *what was observed/confirmed at address $a$*.
4. **Mutable Experience Transformation ($P_t$):** Fast experience-modified linear/low-rank operator (`2 x 16 x 16 = 512` floats = `2,048` bytes/world, gated by public query context OR shared + routed), defining *how intermediate representations $a_{t,\tau} \in \mathbb{R}^{16}$ are transformed during computation*, updated strictly post-prediction on due authoritative feedback via `FAST-WEIGHT-UPDATE-SPEC.md`!
5. **Output Distribution vs. Authority (`NC_08` / Safety):** Readout probabilities $p_t \in \Delta^2$ remain distinct from system authority; zero autonomous write promotion or self-modification of permanent weights $(\theta, \phi)$ occurs during evaluation.
