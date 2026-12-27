# MAHORAGA-MIMESIS-A001 · Negative Results & Honest Boundaries

All standing `proposed` · Qualification **`HOLD`** · Review: `ai_only_self_audit`.

1. **The Strict-`SURE` vs. Stochastic-Noise Tradeoff (`S9 · C7_STOCHASTIC_12P`, `M2 = 510 pm` vs. `M1 = 760 pm`):**
   - When a **brand-new unseen curse** arrives already corrupted by `12.5%` random label flips, Mimesis's strict `doubt` verifier rightly refuses to label it `.SURE` (`sure_wires == 0`).
   - Because `M2` strictly requires `sure_wires == all_bits` before mounting a spoke, `M2` refuses to mount a noisy spoke (`ref = 1`, saving pokes: `2,325` vs `M1`'s `9,704`) and stays on its stale Spoke 0 (`510 pm`), whereas `M1_MIMESIS_NAIVE` mounts Mimesis's approximate non-`SURE` mask and scores **`760 pm` (`+25.0 pp` above `M2`)**!
   - *Design implication:* Exact `SURE`-only spoke mounting is optimal for deterministic worlds + white-noise defense (`15.35×` savings on `S8`), but **stochastic-but-learnable worlds require a separate Soft/Probabilistic Spoke tier** (e.g., `Glasswing-V3` or a `GUESS`-tier airlock promoted strictly on out-of-sample accuracy margin over the current spoke).
2. **Reset-on-Wake Synchronization Assumption for Stateful Spokes (`C2`, `C3`):**
   - Fast-lane zero-poke rotation for stateful `ODD_EVEN` (`C2`) and `MACHINE` (`C3`) spokes assumes episode boundaries issue a clean `wake` synchronization (resetting the curse and shadow spokes together without telling the Wheel *which* curse is active). Mid-stream asynchronous entry into a stateful automaton without reset requires a synchronizing homing sequence (`L*` / distinguishing prefix) not yet implemented here.
3. **Probe-Access Contract:**
   - Slow-lane Mimesis escalation (`mim.meet`) requires active query access to an opaque `mimesis.Box` handle (`2,736–20,102` pokes on first encounter of a new curse). Once mounted on the Wheel, all subsequent encounters (`S5`, `S6`, `S7`) are strictly passive (`0` active pokes).
