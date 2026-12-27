# AUTOPHONIA-A001 · Negative Results, Failures & Honest Boundaries

Every failure observed during development, every confirmed theoretical limit, and every honest boundary of `AUTOPHONIA-A001` is recorded below.

---

## 1. Confirmed Physical Failure & Ignition Wall (`K_MIN = 2` Deadzone)

- **Observed failure in Run 1:** When virgin tissue started directly at cladding floor `K_MIN = 2` (`K/512 = 1/256`), `A1` and `A4` completely failed to ignite (`K_intra = 2`, `A1 acc = 375 pm`, `A4 AUTO = 433 pm`). At `K = 2`, a `4,096`-unit pulse drops to `16` at hop 1 and `0` at hop 2 via integer flux truncation — confirming the exact **Yukawa-Deadzone Carving Horizon** discovered in `MYCELIUM-SIGNAL-A001`.
- **Physical resolution:** Virgin living tissue must start isotropic at an intermediate pre-cladding permeability (`K_VIRGIN = 24`, still too weak for steady-state `E = 512` transmission at `d = 3`, and completely unable to cross the `d = 10` inter-cluster gap even at `E = 16,384`). Active conduits then carve *upward* (`24 → 92..111`) while unused/inter-cluster/decoy seams decay *downward* via metabolic energy rent into insulating **`K_MIN = 2` cladding**!

---

## 2. Confirmed Architectural & Scientific Boundaries

1. **Dense $K_8$ Decomposition Crossover (`A6` / `A-P6` — Confirmed Honest Strikeout):** Once the logical dependency graph $G_L$ closes cycles across a single giant component (`crossover_edges = 8` on 8 regions, peaking at `28` edges for full $K_8$), `AUTOPHONIA`'s combined lattice-wave transport + local propagation + exact cyclic join fallback costs **`747` ops vs `411` ops for `B0_MONOLITH` (`1.82×` slower)**. Distributed reasoning wins strictly on sparse/modular or locally shifting worlds (`3.55×` faster on `A1`, `6.45×` faster on `A2`), NOT dense monolithic cliques.
2. **Stateful Acyclic Control Succeeds Under Occlusion (`A4`):** Confirming Lacey's explicit theoretical correction, `B4_STATEFUL_ACYCLIC` (an acyclic chain granted a 1-bit internal state register) scores **`1000 pm`** on `A4`, equal to `AUTOPHONIA` and `B5_HANDWIRED_RECURRENT`. Thus acyclic graphs fail occlusion **only** when local regions are *stateless* (`B3_STATELESS_ACYCLIC = 433 pm`). Emergent wave-cycle memory is a *zero-register material memory mechanism*, not the only way to survive occlusion.
3. **Naive Local Arc Consistency Fails Cyclic Frustration (`A3`):** Without `AUTOPHONIA`'s explicit cycle-detection guard + billed exact component join fallback, local arc consistency converges to `{0, 1}` on every vertex of the 2-color triangle and falsely certifies `GLOBAL_PROVEN` (`naive_local_false_cert = true`). Local message passing alone is unsound on cyclic constraint graphs.
4. **Spatial Embedding Assumption:** In `A1` and `A4`, logical clusters are embedded within the lattice's cold ignition reach (`d = 3`) while unrelated clusters sit beyond the reach (`d = 10`). If two logically coupled regions start farther apart than the cold carving horizon without an intermediate relay region, no conduit can self-ignite without multi-hop relay scaffolding.
5. **Standing:** `proposed` · `HOLD` · `ai_only_self_audit`.
