# PHYSIS-A004 · Negative Results & Physical Tradeoffs

**Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `physis-a004` · **Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

---

## 1. Latency vs. Steady-State Amplitude Duality (`peak_u_12p` Is Higher in `COLD` Than `A_THEN_B`)

- **Observed Result:** While `A_THEN_B` strictly won **first-arrival latency** on both the diagonal (`5p` vs `6p` cold / `6p` A_aged / `7p` B_only) and L-turn (`4p` vs `6p` / `6p` / `6p`), its **12-pulse steady peak** (`pk = 10`) was *lower* than `COLD` (`pk = 17`).
- **Physical Cause:** High permeability ($K_h, K_v \gg K_{\min}$) acts simultaneously as a faster conduit *and* a stronger 2D diffusive sink that drains source energy outward in all 4 directions, whereas cold stiff walls (`K = 4`) confine energy locally until pulse 12. Even so, the 2×2 interaction on `peak_u_12p` remained strictly positive (`I_AB = +2` on both Diagonal and L-Turn).

## 2. Single-History Diagonal Penalty (`A_ONLY_FRESH = 7p`, `B_ONLY = 7p` Slower Than `COLD = 6p`)

- Conditioning a single axis *slowed* diagonal arrival from `6p → 7p` because the pre-carved 1D corridor siphoned flux parallel to its own axis away from the diagonal target. Only the **collision** of both orthogonal scars broke this trap (`7p → 5p`).

## 3. Intersection Power-Splitting Tax (`STR_V: 2p → 3p`, `STR_H peak: 18 → 13`)

- Confirmed pre-registered tradeoff: adding History B after History A penalized straight-line vertical latency (`2p → 3p` vs `B_ONLY`) and straight-line horizontal peak (`18 → 13`, `-5` vs `A_ONLY_AGED`) because the X-intersection splits flux across 4 open exits instead of 2.

## 4. Minimum-Decrement Floor Cap (First-Run Trap, Caught & Fixed)

- In our initial run, applying `if rx == 0 { rx = 1 }` on every tick capped medium memory at `<= 108` ticks regardless of `s_relax`, completely erasing `A_ONLY_AGED` (`dK = 0`) before History B finished. Moving relaxation onto a 4-tick slow clock (`(clk & 3) == 0`) restored genuine multi-history overlap (`A_ONLY_AGED dK = +674`) without changing the CFL bound.
