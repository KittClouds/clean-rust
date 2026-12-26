# CHRONOGENESIS-a004 · ANAMORPHOSIS — Inspection & Cleanup Receipt

## 1. What Was Inspected (Preflight & Post-Implementation)

- **Predecessor sources & errata:** Verified `chronogenesis-a003` `metabolia_suites.json` directly on disk:
  - Corrected HEPAR gain-recovery from `98.8%` to exact **`87.71%`** (`(68.54-64.97)/(69.04-64.97)`) / `87.83%` (3dp) via revisioned Evidence Ledger (`r-room-60d025bd65ee23861d355968d31d0458a066cc7135e39084247dee3a80050a4e`) and Discovery Atlas (`r-room-adafddf56f2e0b24a094d4279fabe51bea5e6d03e7efb77d79cf6fe823fc7255`).
  - Resolved `H8_FEVER` donor advantage on `H23_STRANGER`: `H8_FEVER/R0_SCARCE` learned `cf_depth=2` (`asym_up=6, curve_d=4`) vs `H18/R1` `cf_depth=1` (`asym_up=9, curve_d=6`).
- **Frozen donor source trees (zero edits to any donor):** `quantsugi-a003`, `liquitsugi-a003`, `palindromia`, `pal-mem-stack-a001`, `holotsugi`, `holotsugi-qst`, `hepar` Cold-H, `cbwa-v2`, `tilewires`, `hephaestus`, `heph-fano-mind-a001`.
- **A004 source files:** `src/ana_types.odin`, `src/ana_cpu_ref.odin`, `src/ana_test.odin`, `shaders/anamorphosis.comp`, `cli/ana_native_crucible.odin`, `cli/main.odin`, `oracles/verify_ana.py`, `build-and-run.ps1`.

## 2. Defects Discovered & Repaired

1. **Shadowed `H8_SLOW_EROSION` forgery branch** (`shaders/anamorphosis.comp` & `src/ana_cpu_ref.odin`): `else if (hab == 8 && ev_draw == 17)` was unreachable behind `else if (hab == 8)`. Moved inside the `hab == 8` block; verified live in `test_ana_determinism_and_forgery_fires` and Stage B (`3.7710` false resurrections/ep under `A2`).
2. **Free-energy overflow (Attempt 1):** `e_inflow={7,11,11,16}` was `2×–4×` above maintenance rent, collapsing all 4 regimes to identical scores. Replaced with real scarce-to-abundant regimes `{2,3,3,8}`.
3. **Stage D `tx_q_val` / `tx_policy` / `tx_theta` packing mismatch (Attempt 1):** `cli/main.odin` passed `out_recon_pk` nibbles as `tx_q_val` bytes, `osc_cnt` as `ctx_bonus`, and hardcoded `0x4142_4344` into `tx_theta`. Fixed to derive `tx_q_val` from donor `R_hat` bands, pass `out_policy_pk & 0xFFFF` (with explicit bit-31 guard for `ctx_bonus`), and pass real `obj_true` (`0x946F_4A25`).
4. **Optimistic prior `R_hat = 12` cannibalism (Attempt 2):** Replaced with frugal prior `R_hat = 4, P_hat = 2` (assume cheap until loss proves costly) and local energy gauge `E < 28`.
5. **Dormancy-biased reward scaling (Attempt 1):** Replaced cumulative `obj_pres_acc[i]` (which unfairly penalized rare `Obj 2`) with per-interval maintenance rent `cost_a << 1`.
6. **`G10` ablation bypass (Attempt 2):** `if (use_curio)` ignored `!fl_fix_exp`. Fixed to `if (use_curio && !fl_fix_exp)`.
7. **`holotsugi` `err11` contiguous-burst contract:** Corrected crucible test to record both `err11_contig_doubt_ok=false` and `err11_recog_ok=true` honestly.

## 3. Adversarial Self-Review & Verification Executed

- **Static arithmetic scan:** `floats=0 do=0 div=0 mod=0` across `src/*.odin` and `shaders/anamorphosis.comp`.
- **Vulkan 1.3 SPIR-V:** `glslc` + `spirv-val --target-env vulkan1.3` PASS.
- **Unit tests:** `5/5` Odin tests PASS (`68.8ms`, memory tracking enabled, `0` leaks).
- **Live GPU parity & validation:** `0/4,096` GPU↔CPU mismatches, `0` energy conservation violations, Vulkan validation layers **ON**.
- **Dual-run determinism:** `run1` (`12.28s`) and `run2` (`12.77s`) produced identical `stage_b_xor = 0x166e9e91` and **byte-identical SHA-256 across all 6 JSON outputs**.
- **Frozen donor custody:** Zero edits to `chronogenesis-a001`, `a002`, `a003`, or any donor tree. No writes to `G:`. No git commits/pushes.

## 4. What Remains Unresolved (Honestly Open)

- `G1` (`-6.76 pp` vs `A1` at `512`t; reversed by `T=16,384–65,536`t), `G6` (`T8` over-commits on unseen `H6_STRANGER`), `G9` (`A13` trails `A6` despite beating its own frozen control by `+1.23 pp`), and `G10` (`A14` saves only `1.4%` `C_X` at `512`t).
- Reduced GPU model (`anamorphosis.comp`) explicitly abstracts donor protection tiers rather than running `44 KiB` `liquitsugi-a003` or `GF(16)` `quantsugi-a003` inside every GPU lane; real-donor parity is verified separately in Stage A/E (`NATIVE-PARITY-RECEIPT.json`).
- Independent human / external review has not occurred (`ai_only_self_audit`, `proposed` / `HOLD`).
