# Project Nullarbor `NB-a01` (Camp 2 · Dark Cartography & Noise Immunity) — Results

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Attempt:** `nullarbor-nb-a01` (parent: frozen `nullarbor-nb-a00`)
- **Status:** `completed` · **Authority:** `proposed` · **Scientific Qualification:** `HOLD`
- **Additive Erratum:** [NB-A00-CUSTODY-ERRATUM.json](NB-A00-CUSTODY-ERRATUM.json) (documents `0/28` → `28/28` key fix without touching `attempts/nb-a00/`)

## Adopted Hard Laws Verification

| Hard Law | Status | Verified Result |
|---|---|---|
| Freeze `NB-a00` + additive erratum only | **PASS** | `NB-A00-ARTIFACT-MANIFEST.json` SHA-256 unchanged (`84157e74…`); erratum written strictly under `attempts/nb-a01/` |
| Kill simulator undo stack (Physical Retreat only) | **PASS** | `camp2_cave.odin` has zero snapshot undo; `camp2_physical_retreat` leaves scars (`scars=4`) and surfaces `retreat_interruptions=1` |
| Handle-Permutation `π₁, π₂ ∈ S₂₅₆` & reuse invariance (`NB2-G1`) | **PASS** | `s1 == s2 == s3` across two random bijections + cross-epoch reuse (`0x07` remapped, `epoch_offset=77`) |
| Zero-alloc Epistemic Silk Gland (Quotient Graph) | **PASS** | Fixed-stack `Silk_Gland` (`Quotient_Cell`, `Silk_Thread` Belnap 4-val, `Split_Witness`); `0` warm allocations across `256` cycles |
| Four locked geometries | **PASS** | Physical move graph, Informational cones, Viability safe kernel (`0` trips), Recoverability (`Lawvere_ALT` / asymmetric `retreat_cost` + `Irreversibility_Radius`) |

## Camp 2 Math & Cartography Metrics

- `aliased_splits=1` · `contested_belnap_threads=1` · `pitons_dropped=2` · `pitons_recovered=2` · `pitons_fused=0`
- `scars_accumulated=4` · `retreat_interruptions=1` · `physical_trips=0`
- `affine_storm_canceled=true` (`z'_{m+k} - z_{m+k} == S^k b` exact `i128`)
- `gauss_closed_conserved=true` · `gauss_leak_caught=true`
- `three_chain_cycle_refused=true` · `catalogue_ball_exact=true`
- `sector_11_injective=true` (`-2a+3b mod 16`) · `charge_3_injective=true` (`{0,1,-3} mod 8`)
- **Bedrock Custody:** `cbwa-v2` `a007` `28/28` (`0` bad); `mnemosyne-bc01` `a007` `45/45` src + `42/42` art (`0` bad); `rust/`/`rust-native/` clean
- **Determinism:** `5/5` tests passed (`79.9499ms`), `0` leaks, `0` warm allocs; `run-01 == run-02` (`1bc7f01413f5ac0cc8e208cf22755d8c060b34793d8f5b8a8f6bd0841d2da809`)

