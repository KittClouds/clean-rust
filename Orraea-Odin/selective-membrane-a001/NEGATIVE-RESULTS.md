# SELECTIVE-MEMBRANE-A001 · Negative Results, Trade-offs & Honest Boundaries

1. **Structure $\neq$ Relevance Confirmed Empirically (`ARM2_STRUCT_TRAP = 270 pm`, Late `230 pm`, Decoy Leak `885 pm`):**
   - Measuring real Markov regularity (lag-1 forbidden repeats + lag-2 excess $P(D_{t+2} = D_t) = 1/3$) caused `ARM2` to reliably lock onto the useless Luz Decoy (`1000 pm` leak in `R0`/`R1`) and even re-wire `5×` on `R3_CH_SWAP` to chase the decoy onto `ch0` after the swap, collapsing to random chance (`230 pm`).
2. **Unrestricted Flooding Suffers Real Context Fragmentation (`ARM1_FLOOD_4CH = 433 pm`, `E = 8,704`, `Eff = 49`):**
   - Without any artificial penalty, indexing Island B's causal predictor by all 4 incoming channels (`1,024` states over `256` ticks) diluted sample density and burned `4×` transmission energy (`1,488` vs `372` on the conserved `16×16` gel bridge).
3. **Exploration-vs-Redundancy Tax on `R2_BYZ_CH0` (`ARM5 = 821` vs `ARM4 = 977`):**
   - Because `ARM5_PLASTIC_MEM` pruned redundant `ch3` during clean operation to save energy (`1.00` ch vs `ARM4`'s `2.00` ch), when `ch0` turned Byzantine at `t = 96`, `ARM5` paid a real 24-tick re-probe cost before converging to `late = 1000 pm` (overall `821` vs `ARM4`'s `977`, which kept hot backup `ch3` open at `4,608` clean energy).
4. **B02 Shared-Blind-Spot Wall Holds Absolutely (`R5_B02_WALL = 214..263 pm` across ALL 6 arms):**
   - When both islands observe $x_R$ and neither observes $x_L$ ($\sim_A = \sim_B$), no membrane policy or flooding protocol can exceed chance. `ARM5` responds economically by closing its gates (`0.85` open ch, pulsing only briefly every 64 ticks to stay open to future environmental change).
5. **Zero-Cost Redundancy Retention (`econ5.csv`, `tx_cost = 0`):**
   - At `tx_cost = 0`, `ARM5` retains both `ch0` and redundant `ch3` (`2.00` open channels), demonstrating that acquired minimal modularity requires explicit transmission economy (`tx_cost > 0`).
6. **Honest Scope & Standing:**
   - The 4-channel 2-bit world tests discrete associative predictors over 256-tick episodes with a conserved `16×16` PHYSIS gel physical billing check; continuous high-dimensional sensory streams and multi-hop >2-island acquired membranes remain future work. Standing remains `proposed` / `HOLD` / `ai_only_self_audit` / `novelty: unassessed`.
