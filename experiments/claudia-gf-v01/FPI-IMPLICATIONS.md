# FPI-IMPLICATIONS · CLAUDIA-GF -> Frozen Plastic Interface (`FPI-00`)

Cross-lineage mechanistic implications connecting verified `Claudia` world-state findings with the `FPI-00` (`fpi-00-frozen-plastic-interface-v01`) expedition, grounded strictly in disk-verified artifacts.

---

## 1. Why Compression-Before-Binding Collapses (`slots`, `film`, `experts` vs `tp`/`graph`)

- In `Claudia`, `slots8/16/32`, `film`, and `experts` all fail (`cand_exact = 0.687–0.818`, `AT` ~`0.50`) because compressing variable-length relational tokens into unstructured latent slots before resolving entity pointers destroys identity binding under fresh random orthonormal IDs.
- **Implication for `FPI-00` (`A1–A4`):** In `FPI-00`, `FAS-S05` already showed that `mean_full` (`M`) vs `final_position` (`F`) pools separate context (`0.5654 -> 0.6722`) and entity (`0.8119 -> 0.6676`) subspaces at near-orthogonal angles (`79.6°–86.8°`). Just as `slots` failed when mixing tokens into capacity-limited latents, an FPI fast-weight / dual-store interface (`CMM` / `Plastic CTM`) cannot rely on undifferentiated global pooling or sink-token compute to track `K = C x E x R` key-value state — it needs **addressable outer-product / key-bound memory** (`M2`/`M1` or `W_fast = sum k (x) v`) analogous to `tp`'s role-binding tensors.

## 2. Shortcut Detection Beyond In-Distribution Accuracy

- `Claudia` demonstrated that `1.0000` in-distribution accuracy on `BANK-v3-expanded` completely masks whether a model learned declared-completeness algebra (`tp`: `deletion-A 0.888`) or a fact-presence shortcut (`graph`: `deletion-A 0.070`).
- **Implication for `FPI-00`:** Mirrors `FPI-00`'s non-negotiable falsifiers (`P^t = 0` inference ablation, sink-token/cross-store bypass logging, `CONTEXT_BOUND` unaffected-key retention, `CONTRADICTORY_NOISE` / `POISON_BURST`). In-distribution `Criterion(t)` alone is insufficient without causal interventions separating true memory update from surface shortcuts.

## 3. Encode-Once State Reuse vs Per-Query Re-Encoding

- `Claudia` quantified the exact compute asymmetry between encode-once world state (`tp`: `8.5 ms` CPU @ 83 cands, `8.5x` reuse speedup; `graph`: `12.4 ms`, `15.8x`) and per-candidate world re-encoding (`recurrent-cond`: `188.7 ms`, `2.2x` speedup).
- **Implication for `FPI-00` / `BANK-v5`:** When extending world-state architectures to multi-step `BANK-v5` bounded-inquiry trees (evaluating candidate requests/actions over sub-beliefs), maintaining an **encode-once / query-light** state representation (`tp` / `graph` / fast-weight state `B_t` or `P_t`) avoids combinatorial `O(|actions| x |steps|)` re-encoding overhead.

## 4. Separation of Algebraic Composition vs Learned World State

- `Claudia` proved `compose_legality` is exact deterministically (`100%` test pass) and `proof-ruler` proved `94.7%` of `ruler`'s errors came from failing to route candidate roles to atomic facts it already answered at `0.9992`.
- **Implication for `FPI-00`:** Keep deterministic rule composition / policy boundaries exact outside the neural substrate, and isolate the adaptive interface (`A1–A4`) to actual state tracking, multi-hop consequence, and belief updates under partial observation.

---

## 5. Direct Architectural Guidance from CLAUDIA-GF Expeditions (`TPv3`, `RGCNv3`, `E1–E4`, `BANK-v4/v5`)

1. **Prefer Bounded Composition & Sparse Clamping Over Sigmoid Row-Mixing (`RGCNv3` & `TPv3`):**
   - `rgcn_v2` collapsed at `N=24..48` entities (`0.5430`) strictly because unnormalized sigmoid gates scaled linearly with degree (`5.42 -> 11.86`). For `FPI-00` (`CMM` / `Plastic CTM`) when context/distractor length grows (`N` events or keys), **Frobenius / softmax / max-norm bounded updates** (like `RGCNv3`'s clamped normalization + max-pool and `TPv3`'s smooth $p=4$ headroom) are essential to prevent associative state dilution over long horizons.
2. **Order Matters in Neural State + Relational Propagation (`E1_TPToRGCN` > `E2_RGCNToTP`):**
   - Extracting clean role-bound epistemic state *first* (`TP` front-end) and running bounded relational inference over it (`R-GCN` back-end) gave our strongest overall system (`0.9922 DEV_IN`, `1.0000` DEPTH/SIZE, `1.0000` `BANK-v4`/`BANK-v5` exact grounding, **`16.18x` CUDA encode-once reuse**). For `FPI-00`, structured role/key-value binding (`B_t` / `P^t`) should feed downstream decision/inference heads rather than trying to compress graph reasoning backwards through a small fast-weight bottleneck.
3. **Partial-Zero-Unresolved (`PZU`) Validates Multi-Hop Belief Testing:**
   - On `BANK-v5`'s 512 DEV partial roots with zero `UNRESOLVED` grounding entries (`222` still requiring `ASK`), baselines scored near chance (`0.547–0.559`) while `e1`/`e4`/`rgcn_v3` hit `0.8305` (with `1.0000` optimal request choice). Downstream FPI probes must include cases where surface slot lookup is *locally unambiguous* yet global latent state (`C x E x R`) still demands epistemic inquiry or multi-hop inference.
4. **Where One-Shot Reactive Encoders Still Hit a Wall (`Sokoban` Lookahead):**
   - Even `100%` grounded `e1`/`e4` and `DIAGNOSTIC_GOLD_SUBSTITUTION` hit a `0.50–0.60` `BANK-v4` Sokoban action ceiling. When an `FPI-00` or subsequent agent task genuinely requires multi-step counterfactual rollout (planning irreversibility), fixed-depth representation refinement alone is not enough — pair an encode-once `E1`/`E4` world state with explicit test-time rollout/search when branching horizon exceeds reactive encoding.
