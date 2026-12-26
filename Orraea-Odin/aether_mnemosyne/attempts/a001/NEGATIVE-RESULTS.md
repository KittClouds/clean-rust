# AETHER-MNEMOSYNE · `aether-mnemosyne-a001` Negative Results & Boundaries

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

1. **Charter `AM-G4` Dual-Hop threshold (`480/720/720`) narrowly missed `>= 122/128` on Odin `SplitMix64`:**
   - Exact charter result: **`120/128` (`93.75%`) valid** (vs Python `numpy` `123/128`) and **`128/128` (`100.00%`) bogus refused**. On fresh `128`-seed held-out (`seeds 20000..20127`): charter scored **`475/512` (`92.77%`)** valid and `508/512` (`99.22%`) refused. Logged verbatim; calibrated `tri_hop` (`500/640/800`) cured this to `124/128` (`96.88%`) / `487/512` (`95.12%`) while retaining `128/128` (`100.00%`) / `507/512` (`99.02%`) bogus refusal.
2. **Hebbian cancellation & `Σ2` factorized conflict collapse (`AM-G1`, `V2-II`):**
   - Contradictory overwrite (`8/24` flipped to `-v`): `Σ1` Hebbian dropped to **`48.82%` (`3,999/8,192`)** and naive `Σ2` dropped to **`49.62%`**.
   - At `N = 48` (past `R = 32` cap), naive `Σ2` dropped to `78.33%` (`38,502/49,152`) and `Σ0` KV dropped to `83.26%` (`40,924/49,152`).
3. **`Σ3` WHT diagonal fails on unstructured random pairs (`AM-G2`):**
   - On random `(k, v)` recall, `128 B` `Σ3` scored **`66.72%` (`2,733/4,096`)** vs `8,192 B` `Σ1+` dense **`100.00%` (`4,096/4,096`)**, confirming basis compression is structure-gated, not universal magic.
4. **Ungoverned recurrent field hallucinates `100%` of bogus cues (`AM-G4`):**
   - `ungoverned_recurrent`: `0/128` bogus abstentions; `s0_1shot_kv`: `0/128` 3-hop valid and `0/256` compositional `Σ4A`.
5. **Single-scalar coherence threshold (`V2-I` v1/v2) misclassified `5–6/16` structured tasks:**
   - `coh_q8 >= 1280` (`10/16` struct, `16/16` rand, `86.55%`) and `coh_q8 >= 1180` (`11/16` struct, `15/16` rand, `86.51%`) were strictly inferior to 4-fold `LOO` cross-validation (`16/16`, `16/16`, `91.61%`).
6. **`V2-II` exact-key overwrite caveat:**
   - `Σ2+` (`512 B`, `100.00%` overwrite) performs exact-key slot lookup (`fk_p[j] == ks[i]`) and nearest-neighbor Hamming recall, so it assumes keys are clean on write (noisy write-time keys would require fuzzy-merge or dense `Σ1+` fallback).
7. **Scope boundary:** `Vitalis` remains quarantined untouched behind glass; `Aether-Ω` `V2-III` implements a standalone BFS accessibility audit over `AM_Fast_Op_16` rather than mutating or linking `prism/src/` directly.
