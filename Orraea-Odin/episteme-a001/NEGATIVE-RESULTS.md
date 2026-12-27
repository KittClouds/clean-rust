# EPISTEME-A001 · Negative Results, Failures & Honest Boundaries

Every limitation and negative control observed during development, debugging, and adversarial audit is recorded explicitly below.

---

## 1. Real Failures Observed During Live Integration (Preserved Evidence)

1. **`Mahoraga Wheel` `ctx3` domain trap (runtime trap caught immediately):** Passing `t & 3` (`0..3`) into `mw.mw_step_stream` triggered an out-of-range trap (`Index 3 is out of range 0..<3`) inside `mw_wheel.odin:333`. Fixed at caller boundary (`ctx3 = t & 1`, strictly in `0..2`); frozen donor left untouched.
2. **`FORAGE-LAW` strict duplicate-coordinate refusal (`E07`, `E08`):** `run_forage_session_v3` silently refuses any pool containing two pins with identical `(x0, x1, ctx)` (`ST_INVALID = 6`), causing initial `E07` (`forage_saved = 0`) and `E08` (`quar = 0`, `act_l1 = 192`). Resolved by ensuring strict 3-tuple uniqueness and setting explicit `use_costs = true` (`E07`) and `allow_quarantine = true` + reading `frame.quar` (`E08`).
3. **`ANAMNESIS-KODI` `ERASED_MAX = 12` ceiling (`E03`):** Any erasure mask with `> 12` bits set returns `.REFUSED_OVERFLOW` (`fiber.count = 0`). Open-fiber retrodiction requires erasing `<= 12` bits inside the forward light cone of `VAULT_MASK = 0x0F0F` (at `steps = 1`, erasing 3 bits `0x0301` yields an exact 8-origin open fiber cleanly).
4. **`ACT-LAW` single-law vs simultaneous two-law bending (`E01`):** On `E01`'s V-shaped `x1` world (`-3*x1 + 4` for `x1 < 0`, `2*x1 + 2` for `x1 >= 0`), `al.step_regime` + 1-at-a-time `al.refine` consistently stalled at residual `3..32` because the first greedily fitted law bent across the `x1 = 0` cut. Calling `ACT-LAW`'s native simultaneous two-law `al.refine_pairs` snapped the residual from `224 → 0` exact.
5. **Even-grid cut ambiguity (`E08`):** Training `ACT-LAW` on step-2 even `x0` values (`-14, -12, ..., +16`) leaves cuts `x0 < 0` and `x0 < -1` observationally equivalent on training data, producing `112` L1 error on unseen odd `x0` points. Unit-step sampling (`-8..+7`) across `x0 = 0` eliminates the ambiguity (`unseen_l1 = 0`).

---

## 2. Structural & Scientific Boundaries (Unresolved / Inherent Limits)

1. **Pure self-witness Echo cannot distinguish poisoning from a genuine persistent regime shift on the same input domain (`E02`, `E08`):** In `E02` and `E08`, Jester Echo's 32-step shadow rollout rejects any candidate update that degrades the organism's pre-shock calm self-witness. Under poisoning this saves `100%` of accuracy (`1000pm` vs `500pm`), **but** if the world undergoes a legitimate persistent inversion on the same input space, pure Echo alone would refuse to adapt! Resolving that tension requires coupling Echo with `E06`'s Temporal Jurisdiction (shelving Law A as `retained=1, authorized=0` while allocating a fresh Law B slot).
2. **`APATE SHIELD` improves but does NOT defeat wealthy adaptive deception (`E04`, `E08`):** Under the 20-tick 6-sign-per-tick `toward` attack (`120` corrupted signs), `2× QST` (`SHIELD_KNOWN`) reduces wrong die-sides from `3,840/7,680` (`50.0%`) to `3,472/7,680` (`45.2%`, `+47 pm` accuracy gain), confirming APATE's own finding that randomized shielding buys bounded resistance rather than immunity against high-budget adversaries.
3. **World L2 unidentifiability is irreducible without a new observation channel (`E04`, `E08`):** Under `APATE four_ways(5, 11)`, keys `{4, 5, 10, 11}` are mathematically equidistant (`d = 4`) from the observation; no memory size or classifier can legitimately pick a unique winner. The `N1_MINIMAL` failure (`l2_false_cert = true`) and `N2_MULTI_TILE` honest abstention (`Belnap CONTESTED = 3`, `l2_tied_worlds_seen = 4`) demonstrate why epistemic doubt is non-optional.
4. **Equal-byte commutative `Gauge_Z256` loses temporal order completely (`E05`):** At identical `2,048 B` memory footprint to `Gauge_Q8`, commutative `Z_256` holonomy cannot distinguish `AB` from `BA` (`comm_ctrl_lost_order = true`).
5. **Cross-campaign modularity vs single-tick unified loop:** `E01`–`E07` isolate individual epistemic reactions; `E08` combines the full `N2` stack (`FORAGE` → `ACT`, `Glasswing` + `Echo`, `Mahoraga` + `JE2 Lease` + `HOMEO`, `2× QST-V3`, `ANAMNESIS` + `2× CBWA`, `Jester` doubt) across World L1 and World L2, though each subsystem operates on its own world modality (spatial pins, Boolean stream, scalar temporal stream, Walsh signs, 8×8 lattice) rather than one single unified physical sensor tensor. Coupling all modalities into a single shared physical substrate remains open for `EPISTEME-A002`.
6. **Standing & Qualification:** All results are `proposed` · `HOLD` · `ai_only_self_audit`. Zero human adjudication, zero production certification.
