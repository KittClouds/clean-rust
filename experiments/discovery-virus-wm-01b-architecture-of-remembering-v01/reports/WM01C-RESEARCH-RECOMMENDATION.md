# WM-01C Research Recommendation (`Continuum Phase III Proposal — Not Authorized`)

- **Campaign Origin:** `discovery-virus-wm-01b-architecture-of-remembering-v01` (`Qualification: HOLD`)
- **Explicit Boundary:** Zero Phase C work, persistent learning, `P6` redesign, or Memory Ascent coupling is authorized by Phase B completion.

## 1. What Phase B Established as Settled Foundation

1. **Deterministic Target-Blind Exact Memory Works Safely (`DR7_SP7_RG3`):** Real target-blind discourse memory improves clean `DA-SELECT` (`+0.78 pp [+0.32, +1.28]`) and `DA-REG` (`+0.84 pp`), strictly beats enlarged local context (`DR1_W3`), cuts naive intervention damage `7.7x` (`D=24` vs `184`), and requires only sparse modification (`rho=0.21%`) plus bounded per-key retention (`k_read=4, R=4, COMPETING_PRESERVING`).
2. **Evidence Acquisition & Unproposed `P6` Spans Are the True Ceiling:** Deterministic `AQ0..AQ7` rules saturate around `+0.78..+1.39 pp` (`P(>= 2.0 pp) = 0.000`). The remaining gap to `WM-01A` oracle bounds (`+3.90..+4.55 pp`) splits cleanly between:
   - `1,715` witnessed `FN_UNPROPOSED` mentions invisible to post-`P6` type repair; and
   - non-surface coreference / bridging / semantic discourse links (`>30%` of `Re-DocRED`/`GUM` failures lacking `AQ0..AQ7` surface/alias anchors).
3. **Naive Unlearned Associative Matrices (`AM0..AM5`) Do Not Beat Exact Slots on Accuracy:** Orthogonal preservation & directional erasure hold algebraically (`<= 3e-16`), and `AM3_D128` (`4,384 B`, `46.49 ms` p50) reaches a strong compact/speed envelope, **but linear superposition of unlearned hashed features leaks non-orthogonal interference onto unlinked spans (`4.6x–11.7x` higher damage `D`)**.

## 2. What WM-01C Should Investigate

1. **Two-Part Context-Modulated Fast Recognition / Context-Conditioned Scoring (Under Future Commission Only):** Test whether a learned context-modulated scoring adapter trained on **grouped out-of-fold frozen errors** (as converged before Phase B, `note_c419490211714c66`) can turn compressed `AM3/AM4` directional state or `DR7` retrieved witness keys into low-damage disambiguation without linear outer-product cross-talk.
2. **Controlled Admission Conditioning (`RESCUE` Protected Against `CRAFT`/OOO):** Investigate observable `RG3`-coupled admission rescue only under explicit domain-shift/OOO suppression so `Re-DocRED` gain (`38.10%` under `alpha_e=1.25`) does not leak false positives (`+17`) into OOO strata like `CRAFT`.
3. **Non-Surface Discourse Linking Without Gold Clusters:** Test lightweight syntactic/pronominal coreference or context-similarity witness linking *conditioned on `DR7_SP7_RG3`'s conflict guard* to narrow the acquisition gap between `+0.78 pp` and `+2.0 pp`.
4. **Latency Engineering on the Fast `DR7` Path:** Profile why `OpDocBuild` (`10.52 ms`), `Acq` (`12.91 ms`), and `Reg W/R` (`11.15 ms`) add `~40 ms` over `RV_E3` (`37.32 ms`) on `W1_shortrun`, targeting zero-copy pre-tokenized string slices (`u32` span handles instead of heap `String` bucket keys) to pull `DR7` under `50 ms p50` on quiet (`<=15%` CPU) hardware.

## 3. What WM-01C Should OMIT

- **Omit global unkeyed document priors (`DR2`):** Proven harmful (`-0.38 pp [-0.55, -0.22]`).
- **Omit un-gated associative writes (`AM0/AM1/AM2`):** Strictly dominated by directional gating (`AM3/AM4`) and exact `DR7`.
- **Omit hard document/section resets (`AM5` / `HARD_SECTION_RESET`) as default:** Destroys legitimate cross-section coreference (`-0.61 pp` vs `DR7` on `DA-REG`, `0.00%` on `4A_SECTION_SAME_ENTITY`); use key-level competing hypotheses (`DR6/DR7`) + scope tags only on conflict.
- **Omit unbounded witness retention (`DR_UNRESTRICTED_REF`) and `AQ5/AQ6` complexity by default:** `DR7` `(k_read=4, R=4)` + `AQ0..2/7` captures equal or higher precision at bounded per-key memory (`1,089 KB` `DA-REG` peak, `511` evictions).
