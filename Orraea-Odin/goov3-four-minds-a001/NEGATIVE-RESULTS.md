# GOOV3-FOUR-MINDS-A001 — Negative Results, Limits & Newly Discovered GOO V3 Seams

- **Campaign:** `goov3-four-minds-v01` · **Attempt:** `a001`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. Two Newly Discovered Architectural Seams in Frozen `tilewires-a003` (GOO V3)

Stress-testing unmodified frozen `tilewires-a003` with multi-packet streams from the four minds exposed two genuine, reproducible physical/protocol seams (verified in `C15` and independently confirmed by the Python oracle):

1. **`W5 · GOO_CLAD_LANE` 18-Packet Stealth Evaporation Horizon (`18/64` delivered):**
   - In `tilewires-a003/src/tw3_goo_bus.odin`, `tw3_goo_bus_transit` runs `for t in u32(0) ..< 28` and passes `t` to `gmn.pool_step_2d(p, rx_idx, t)`.
   - On every packet, `t == 0` satisfies `(t & p.relax_mask) == 0`, decrementing the carved `K = 104` lane by `-1` per packet. Because `STEALTH_FLAT` stays below `theta_write = 256` (`0` scars, zero write reinforcement), the lane relaxes past its 6-hop transmission floor after **18 consecutive stealth packets**, and packets `19..64` receive `e_rx == 0`!
   - *Implication:* Frozen `tilewires-a003` stealth lanes require either packed multi-bit framing (`<= 18` packets per unrefreshed burst, as used in `C01`–`C14`) or a future V3.1 continuous tick clock + periodic impulse refresh.
2. **`W6 · GOO_SELECTIVE_PORE` × `Axon_Fabric` RFC-1982 Sequence-Gap Stall (`52/64` delivered):**
   - In `tilewires-a003/src/tw3_endpoints_ablations.odin`, `tx_seq` is incremented *before* `tw3_goo_bus_transit` checks whether the physical medium delivers the packet, and `tw3_run` does not advance `tw_win_tick_gap`.
   - When `GOO_SELECTIVE_PORE` physically blocks a sub-threshold noise packet (e.g., `seq = 1`), the receiver's 64-sequence RFC-1982 window (`TW_WINDOW_W = 64`) freezes `base_seq` at the first blocked sequence number, capping delivery to `52/64` supra-threshold packets in an 80-packet interleaved burst (matched to the exact packet by the independent Python RFC-1982 simulator).

## 2. Four Mathematical Boundaries of the Four-Tile Diamond

1. **Raw Nonlinear `GW → SL` Gap (`C03`):** Without structuring or `MM` distillation, `SL`'s 1-layer SwiGLU learner refuses raw arbitrary-world `PHX_WingV3` majority-triple outputs (`ST_REFUSED_PURE_NOISE`, holdout L1 `1,216 / 2,304`).
2. **Stateless Law Ceiling (`C15 · W2`):** `MM` cracks a 4-state nonlinear Mealy automaton cleanly (`SURE`, `kind = MACHINE`, `0` mistakes), but stateless `SL` refuses to fit its trajectory (`st = 7`). Stateful circuits cannot be directly compiled into stateless `synapse_law` banks without explicit state wires or Feistel-recurrence lifting.
3. **2-Wire XOR Grammar Wall (`C05`, `C15 · W3`):** Both `PW` (`0` err) and `MM` (`SURE`) solve the degree-2 4-wire bent function `((a&b)^(c&d))` at 100%, yet `SL`'s `fit_2layer_xor_data_driven` refuses it (`st = 7`, `0 pm`) because its learner searches single pairs of linear cuts (`(a>=lo) != (b>=hi)`).
4. **Mimesis Literal-Cloning Behavior & `C09` Robustness Caveat:** In `C09`, skipping `PW` on a 1-bit-poisoned XOR causes `MM` to faithfully clone the poisoned bit (`no_pw_mm_mistakes = 1`), demonstrating `PW`'s exact algebraic denoising value; however, `SL`'s robust clipped-L1 holdout still absorbs that small `1/16` corruption and achieves `1,000 pm`, so single-bit poison alone does not break `SL` unless corruption density is higher (as in `C12`'s 25% corruption where `SL` refuses at `0 pm`).

## 3. Scope Limits

- Synthetic Boolean, oblique-linear, Mealy, and 8D routing workloads; single deterministic seed streams except `C13` (4 paired seeds).
- Frozen `tilewires-a003` was intentionally NOT modified to preserve zero-clobbering custody; `W5` and `W6` remain open defects for any future `tilewires-a004` successor.
- `ai_only_self_audit`, qualification `HOLD`, no human adjudication or production promotion.
