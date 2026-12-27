# SEVEN-LAW-MINDS-A002 — Inspection and Cleanup Receipt

- **Campaign:** `seven-law-minds-v01` · **Attempt:** `a002`
- **Standing:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`

## 1. What Was Inspected

- **Preflight audit (prompted by Red 1's review of `a001`):**
  - Inspected `forage_law/v02/src/session.odin` (`frame.trace`, `frame.observations`, `frame.quar`, `min_clean_coords`), `act_law-a004/src/law_ecology.odin` (`eco.active`, `step_regime`), `glasswing-phoenix-a001/src/phx_wing_v3.odin` (`views_committed`, `abrupt_thresh4`, `PHX_Vault_V3`), `mimesis/src/mask.odin` (`mask.terms`, `mask.from`), `credit_law/src/graph_blame.odin`, and `orraea-eyes/quantum_mind_ocellus/src/types.odin` (`Context_System_64`, `triage_context_system`).
- **Post-implementation execution trace:**
  - Verified ZERO externally synthesized observations for `ACT-LAW` (strictly `frame.trace` / `frame.observations`), ZERO hand-coded `CBWA-V2` parity equations (strictly parsed from `mask_gw_a.terms` / `mask_gw_b.terms`), ZERO hand-coded `CREDIT-LAW` target graphs (strictly converted from `eco.active`), and live serialized handoff into `slm2_eye_a002.exe`.
  - Verified `seven-law-minds-a001` and all 7 frozen donors remain untouched.

## 2. Real Defects Discovered & Repaired During Self-Audit

1. **Multi-threaded test race on global oracle pointers (`G_ACTIVE_WORLD`, `G_POST_REPAIR_GRAPH`):**
   - `odin test` runs 2 tests in parallel threads, causing `test_single_world_organism_determinism` to fail when globals raced.
   - Repaired with `@(thread_local)` -> 100% deterministic under multi-threaded `odin test`.
2. **`FORAGE-LAW` single-branch probe starvation of `ACT-LAW` (`A1_L1 = 150..369`):**
   - When hypotheses only competed on `x0 >= 2` and `min_clean_coords <= 40` on 48 pins, `ACT-LAW` lacked sufficient holdout points on `x0 < 2` to clear its 32-bit MDL gate.
   - Expanded sensor array to 64 pins (`8` lying = `12.5%`), added both-branch hypothesis competition, `min_clean_coords = 52`, and symmetric branch signal -> `A0` hits exact `0` unseen L1 while `A1_NO_FORAGE_QUAR` cascades to `381` L1 and breaks `CREDIT-LAW` graph construction.
3. **`PHX_WingV3` single-context Vault lockout & 8-bit swap sub-threshold (`B = 0, vh = 0`):**
   - `phx_wing_v3.odin` line 707 requires BOTH contexts (`view_n[0] >= 96 && view_n[1] >= 96`) to arm the Vault and `abrupt_thresh4 = 34` over 4 ticks.
   - Fixed stream to alternate `c = t & 1` over `2,048` ticks/regime with a 12-bit Regime-$B$ flip -> `A1 = 1,000 pm`, `B = 1,000 pm`, `A2 = 863 pm (vh = 1)` vs `A3_NO_GW_VAULT = 589 pm (vh = 0)` (`+27.4 pp`).
4. **Odin `dev-2026-12` `os.read_entire_file` allocator signature in `eye_cli/main.odin`:**
   - Supplied `context.allocator` -> clean build & `0.10 ms` execution.

## 3. Rerun & Verification Status

- Static scan (`src/*.odin`): `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0`
- `odin test`: **2/2 PASS** (`1.05 s`, `0` memory leaks)
- Independent pure-Python oracle: **`SEVEN_LAW_MINDS_A002_ORACLE_OK = true`**, bit-exact dual-run SHA-256 across `report.json`, `handoff_eqs.txt`, and `eye_report.json`, plus independent $2^3$ GF(2) brute-force and irreducible-core verification.
- Open unresolved items: `wave2_bedrock` duplicate package link boundary (requiring file-serialized handoff to `eye_cli`), and degree-$\ge 2$ nonlinear ANF linearization for `MIMESIS → CBWA`.
