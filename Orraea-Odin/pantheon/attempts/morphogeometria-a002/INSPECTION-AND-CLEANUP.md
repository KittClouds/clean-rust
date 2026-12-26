# INSPECTION-AND-CLEANUP · `PANTHEON · MORPHOGEOMETRIA-a002`

**Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit`

## Every `a001` Defect Repaired & Verified
1. **`R01` (`target_tt` substitute → actual `pw_res.tt`):** Repaired; discovered all `53/64` `a001` compilation misses were caused by passing `mask = ~u32(0)` over `944` unobserved truth-table entries. With exact `obs_mask`, **`64/64` (`100%`)** compile cleanly even at `width=6`.
2. **`R02` (standalone CS → real serial `CS → GW`):** Live `CS_Echo` discovers unknown lag `1..8`, builds `[x_t, x_{t-tau*}]` bus, and feeds live `GW`. Fixed the `±1`/`{0,1}` polarity flip (`if s1 > 0 { pr1 ~= 1 }`). Corrupting lag drops accuracy from `1000‰ → 561‰`.
3. **`R03` (known support → blind concealed support):** Searches `C(6,4)=15` candidates, bills every unique environment query 1-for-1 (`2,098` total across `64` seeds), zero precomputed truth table, feeds discovered feature into live `GW_SupportLut6`. Removing feature collapses accuracy to chance.
4. **`R04` (independent synthetic CAP → shared factor `C_i = P_i F + E_i`):** Projects shared factor `F` into 3 overlapping leaves with local exceptions, `0` drifts, reverse & wake verified.
5. **`R05` (random vectors → real acquired GW feature wires):** Encodes actual discovered `pair_wires`, destroys leaf copy, reconstructs into virgin slot purely via HOLO unbinding (`exact_state_restore=false` reported explicitly).
6. **Infrastructure (`base_hit` deleted + bit-order fixed):** All `8/8` clean arms score real `1000‰` with exact `A{axon}{dendrite}{tubulina}` labels; blocking AXON (`749‰`), pruning DENDRITE (`749‰`), and blocking TUBULINA (`0‰`) all verified.
7. **Cold-H (`400 B`):** Serializes real trained `Mg2_Trained_Lattice` + `Mg2_Ledger`, rejects malformed magic & bad ledger, and verifies exact prediction parity on 1,024 untouched samples.

## Honest Remaining Scope Boundary
- This verified deterministic matrix ran in **`1.704 s`**. The extended `4,200 s` (70-minute) flag is implemented (`morphogeometria_a002.exe --principal 4200`) but was **not** executed in this turn, so R02 registration is honestly marked **`status: "partial"`**.
