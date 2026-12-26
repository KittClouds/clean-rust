# PROTEUS-A002 · Inspection and Cleanup Receipt

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `proteus-a002`  
**Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

---

## 1. What Was Inspected

### A. Preflight Inspection
- Inspected `Orraea-Odin/proteus-a001/` (`pr_types.odin`, `pr_arena_cpu_ref.odin`, `proteus_a001.comp`, `cli/main.odin`, `build_and_run.ps1`) before creating isolated `Orraea-Odin/proteus-a002/`.
- Confirmed zero modifications to `proteus-a001/` or any frozen donor directory under `Orraea-Odin/`.
- Audited all 6 Methodological Traps (non-coprime striding, weak oracles, serialization drift, split-hash blinding, proxy metrics, missing cheap rivals) before implementation.

### B. Full Implementation & Verification Inspection
- `Orraea-Odin/proteus-a002/src/pr2_types.odin` (`4,152 B`)
- `Orraea-Odin/proteus-a002/src/pr2_arena_cpu_ref.odin` (`23,897 B`)
- `Orraea-Odin/proteus-a002/shaders/proteus_a002.comp` (`28,558 B`)
- `Orraea-Odin/proteus-a002/cli/main.odin` (`22,060 B`)
- `Orraea-Odin/proteus-a002/oracles/verify_pr2.py` (`2,740 B`)
- `Orraea-Odin/proteus-a002/build_and_run.ps1` (`2,314 B`)

---

## 2. Defects Discovered & Repaired

| # | Defect Discovered | Where | Resolution | Re-Verified? |
|---|---|---|---|---|
| 1 | **No-op 2-window confirmation in `g.walsh == 3`:** Initial draft set `wv_signal = wv_confirm >= 1`, making 2-window confirmation identical to 1-window `pass_now`. | `src/pr2_arena_cpu_ref.odin`, `shaders/proteus_a002.comp` | Fixed to `wv_confirm >= 2` in both CPU and Vulkan kernels prior to first run. | Yes (`0 / 5,120` parity) |
| 2 | **Comment false-positives in static hygiene regex:** Initial `build_and_run.ps1` regex matched `do` and `%` inside `//` comments. | `build_and_run.ps1` | Stripped `//.*$` comments before scanning code lines; confirmed `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`. | Yes |

---

## 3. Adversarial Self-Review & Verification Checks

- **Zero Oracle / Ground-Truth Leakage:** Confirmed all 20 finalists score `12.4%–12.5%` on `H5` pure white noise across both `T = 128` and `T = 1,024`; mitosis (`g.topo == 3`) and adaptive thermostat (`g.hyst == 2`) read strictly `y_pred == y_obs` (observable feedback), never `y_true`.
- **Train / Test Seed Separation:** Stage 0 used `0x1000_0000+`, Stage 1–2 Hill-Climb used `0x2000_0000+`, Stage 3 Held-Out Short used `0xA000_0000+`, Stage 3 Held-Out Long used `0xB000_0000+`. Dense enumeration across all habitats, noise regimes, and episodes (zero non-coprime striding).
- **Exact Baseline Reproduction:** `A001_EXACT_A4` reproduced `proteus-a001` cleanly (`80.00%` `[79.97%, 80.02%]` on held-out `S128`, matching `proteus-a001`'s `79.97%` `[79.94%, 80.00%]`).
- **Complete Op Accounting:** Every slab eval, airlock eval, Walsh correlation step, star-leader scan, and twin vote is billed identically to `work_ops` on CPU and GPU.
- **Bit-Exact GPU ↔ CPU Parity:** **`0 / 5,120`** mismatches across all 20 finalists at both `T = 128` and `T = 1,024`.
- **Dual-Pass Determinism:** **`true`** (`short_root = 0xfedd9e5a8b8a3ed7`, `long_root = 0x12e906705efd9fb7`).
- **Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`. Strict Odin `-vet -warnings-as-errors` + `spirv-val --target-env vulkan1.3` passed.
- **Oracle Verdict:** `PROTEUS_A002_ORACLE_OK=True`.

---

## 4. Unresolved Limitations (Explicitly Open)

1. **Residual `H5` Morphs in Top Accuracy Champions:** `CHAMP_A2_BRK0` (`11.59/ep`) and `CHAMP_B4_FULL` (`16.52/ep`) still prefer `T16_9` over `LAZY10`, leaving `t < 16` unshielded against white noise. Designing a zero-latency `t < 16` variance/entropy pre-filter that preserves `T16_9`'s speed while matching `DAEDALUS_THEORY_PRIOR`'s `1.93/ep` quiescence remains open.
2. **Conjecture #1 Under Reversible Mitosis or Larger Slab Counts (`N = 16..64`):** `MITOSIS_STAR_TO_Y` failed here because `OUROBOROS_Y` split-half voting hurt `H3` on 8 slabs and mitosis was irreversible. Testing `STAR → FANO21` or reversible mitosis at `N = 16..32` slabs remains open.
3. **Qualification Status:** `proposed` / `HOLD` / `ai_only_self_audit` pending independent human or peer review.
