# Project Nullarbor `NB-a04a` (Option A · Self-Contained 7-Ocelli ABI Harness)

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `nullarbor-nb-a04a`
- **Parent Attempt:** `nullarbor-nb-a04` (manifest `6e4cb89e08beb2ab4f6276f4d94a85bbc34a40951b58ad5586855820026617c6`, untouched)
- **Mode:** Option A — Self-contained exact 64-byte `Ocellus_Receipt` ABI (`size_of == 64`, `align_of == 64`, all 13 field offsets asserted) + 7 deterministic Ocelli adapters + 7 tailored adversarial mirages with **zero external `orraea-eyes/` imports**.
- **Status / Authority / Qualification:** `completed` / `proposed` / `HOLD`
- **Follow-on Swap Path (`NB-a04b`):** Live `Orraea-Odin/orraea-eyes/` producers swap directly into the exact 64 B `Local_Ocellus_Receipt` wire layout with **zero ABI change**.

## Verification

- **Tests:** `17/17` Odin tests passed (full Camp I–V + 7-Ocelli harness regression), `0` leaks, `0` warm allocations across 256 hot cycles.
- **Valid / Mirage Results:** `7/7` valid Ocelli accepted, `7/7` tailored adversarial mirages refused (`Folded_Motion` subnormal, `Horizon_Scale` `+Inf`, `Wavefront_Art` `NaN`, `Blind_Scout` causal smuggling, `Dialectic` zero-witness split, `Fiber_Time` reserved flags, `Physical_Page` missing contract), `Physical_Page` outward Q.16 rounding `[65536, 65537]`, `void_6` baffle dropped `1` (`Physical_Page`) and kept `6`, Belnap `True|False == Contested`, `0` `S_256` permutation mismatches.
- **Determinism (`RUN-01 == RUN-02`):** Receipt `e6157e58daaf1d6b4a421cec01c07c9e8686549b394393928a3741eb4a711100` | CLI `e3dcf24d7966b96523a6e613215ff410685de36403378538cc2ea013e57e885f` (`396288` B) | Timing sidecar: `14400` ns.
