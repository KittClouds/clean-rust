# SBP-00 SOURCE ATTRIBUTION AUDIT & SCIENTIFIC RECONCILIATION (EXPEDITION 0)

**Scope:** Read-only code inspection of `sbp-00-selective-bounded-propagation-v01/src/*.py` and verified artifacts (`art_1cb446b9b1bfe9b8`, `art_b0b03b06f1bb4831`, `art_b17a4b815328fae9b`, `art_6dbd424ca15c3fc2`, `art_d30ff97a2701d8e9`, `art_8bf6e20efc98a7f9`).  
**Note on `note_3e210a4dda3347cb`:** Returned access error `-32003` (`private record` for caller `antigravity`); no bypass attempted.

## 1. Source-Level Input Classification (Section 2.1)

Classification taxonomy: **(1)** Directly observable, **(2)** Deterministically derived from public observations, **(3)** Learned/inferred, **(4)** Supplied by experimental oracle, **(5)** Otherwise privileged.

| Computational Input | Mechanism / File (`sbp-00/src/`) | Exact Source Mechanism | Classification | Scientific Implication for `SBP-01` |
|---|---|---|---|---|
| **Relevance & Distractor Filtering** | Algebraic ops `8_`, `9_` (`exp_b_relational.py` L239–241); `run_graph_variant` (`exp_d_hillclimb.py` L66–67); `exp_e_associative.py` L70, L82 | Graph loops explicitly branch on enum `kind == EDGE_DISTRACTOR` (`continue`); `exp_e` inspects hard-coded noise-free `sal = 0.10` (`if sal > 0.45`). `sbp_learned_dual_bounded` (`exp_b` L389–394) learns `edge_role_head(edge_emb(k_idx))` from discrete clean edge-kind labels `k_idx`. | **(1)/(2)** deterministic discrete edge type in algebraic arms; **(3)** learned from **clean enum `k_idx`** in `sbp_learned_dual_bounded` | Must replace clean `kind` enum and oracle `sal` with **noisy continuous observation signatures** (`Exp A`, `Exp B`). |
| **Role Identity** | `exp_c_tensor_binding.py` (`run_c1`/`c2`/`c3` L167–256); `exp_d_hillclimb.py` (`Adv07`/`Adv08`) | Receives exact role matrix row `R[k]` for reading/writing/erasing without noisy role drift or unknown permutations. | **(1)/(4)** Clean uncorrupted key vector | `SBP-01 Exp C` introduces **role noise, role permutations, and shared fillers across roles**. |
| **Association Identity & Sparse Slot Address** | `6_selective_gated_residual_slot` (`exp_c` L210–255); `Iter4` (`exp_d` L390–442) | Checks `np.dot(ak, r_star) > 0.995` and `np.argmax(R @ R.T)` against an uncorrupted dictionary of active role keys. | **(2)/(5)** Exact clean-key lookup & known active key inventory | `SBP-01 Exp C` removes clean lookup keys; system must discover/allocate/merge/split/defer addresses from noisy features. |
| **Collision Detection** | `6_selective_gated_residual_slot` (`exp_c` L213–228) | Computes `other_cos = np.max(np.abs(R[1:] @ r_star))` over the known complete matrix `R[1:]` of all other stored roles and checks `np.linalg.norm(u_star) <= 2.5`. | **(4)/(5)** Global access to exact active role matrix `R` | Must infer collisions incrementally from memory state & candidate ambiguity without oracle access to unseen keys. |
| **Admission Decisions** | `A1` / `D3` `Adv01–03` (`exp_d` L304–369) | Evaluates `scores >= th` (`k_top=4` competitive threshold), soft-band `sals > 0.25`, and directional coherence `sum_norm / total_mass > 0.42`. | **(2)** Deterministic on noisy scalar/vector observations | Breaks under **coherent distractors** (`Exp B1`), **orthogonal valid signals** (`Exp B2`), and **duplicate observations** (`Exp B3`). |
| **Supersession Identity** | `4_selective_bounded_cov` (`exp_e` L104–112); `C2` (`exp_c` L170, L208) | Explicitly handed `core_keys[0]` (or `target_k = 0`) and triggered at Phase 3 boundary (`t=86`) to erase `core_keys[0]`. | **(4)/(5)** Oracle supersession target & step index | `SBP-01 Exp D` removes supersession flags; system must infer switch/stale/return from delayed stream observations. |
| **Positive / Negative & Conjunctive Dependency** | `sbp_learned_dual_bounded` (`exp_b` L384–416); `run_graph_variant` (`exp_d` L73–95) | Receives explicit node/cond pointers `(u, v, cond)` and learns `edge_role_head -> [w_pos, w_cond, w_def]` on clean `k_idx`; hard-coded dual `pos/neg` scatter-amax update. | **(1)** clean endpoints & `cond` pointer; **(3)** learned role channels; **(2)** fixed update algebra | Reconciles why algebraic & learned dual-bounded graphs hit `1.0000` cleanly when schema coordinates are exact. |

## 2. Reconciling `SBP-00` Boundaries (Section 2.2)

1. **Deterministic Algebraic `1.0` in `exp_b` & `D2` (`art_1cb446b9b1bfe9b8`, `art_b0b03b06f1bb4831`):**
   - `7_dual_bounded_unselective` scored `1.0` across all 15 `exp_b` splits because distractor injection in `exp_b` L232 was capped at `0.35`, below the `0.45` decision cutoff (`L318–323`), so `max(0.35)` never crossed threshold (`< 0.45`).
   - `8_selective_unbounded` and `D2` `-remove_boundedness` scored `1.0` across deterministic graph splits because discrete `1.0` path sums remained `< 1e4` (`L131`) without noise cycles crossing `0.8`.
   - **Disposition:** Selectivity and boundedness are **not** universally required on clean deterministic graphs; their joint necessity is strictly empirical in **noisy, colliding, and gradient-learned regimes** (`D1` `Sel=1_Bnd=0` falls to `0.4000` on `distractor_n512_acc` and `0.7000` on colliding revision; `exp_b` `sum_learned_mp` drops to `0.6000` on `DEV_DEPTH_18`).
2. **`Iter3` (`0.9333`) vs `Iter4` (`0.9000`) on `Adv01_DistractorFlood_N1024` (`art_b0b03b06f1bb4831`):**
   - Both ran identical `Adv01` code (`exp_d` L307–311) on sequential `rng` draws (`n_trials=60`); `Iter4`'s `0.9000` vs `Iter3`'s `0.9333` reflects finite-sample draw variance (`54/60` vs `56/60`) under single-scalar Gaussian extremes. Thus **`0.9000` is NOT an irreducible mathematical ceiling** — `Exp B4` investigates multifeature/provenance/learned admission directly.

## 3. Associative Measurement Definitions Verified (`exp_e_associative.py` L65–135, Section 2.3)

All associative evaluations in `art_b17a4b815328fae9` compute quadratic forms $q(v) = v^T P v$ in $\mathbb{R}^{32 \times 32}$:
- `spectral_norm_p1` / `spectral_norm_final`: $\|P\|_2 = \sigma_{\max}(P)$ after Phase 1 (6 core patterns) and Phase 3.
- `after_burst_core_retention`: $\frac{1}{5}\sum_{k=1}^5 z_k^T P_{\text{P2}} z_k$ measured **immediately after Phase 2** (80 distractor writes).
- `after_burst_distractor_leak`: $\frac{1}{5}\sum_{j=0}^4 d_j^T P_{\text{P2}} d_j$ measured **immediately after Phase 2**.
- `old_superseded_key0_energy`: $z_0^T P_{\text{P3}} z_0$ measured **after Phase 3** replacement.
- `revised_new_key_energy`: $q_6^T P_{\text{P3}} q_6$ measured **after Phase 3**.
- `final_uninvolved_core_energy`: $\frac{1}{5}\sum_{k=1}^5 z_k^T P_{\text{P3}} z_k$ measured **after Phase 3** (`shift_keys` added).
- `core_to_distractor_snr`: computed at L124 as $\frac{\text{mean}(\text{final\_uninvolved\_core\_energy})}{\text{mean}(\text{after\_burst\_distractor\_leak}) + 10^{-4}}$. Because Phase-2 distractor leak was `0.0` (exact `-0.0`) and Phase-3 core energy was `1.0`, the `+1e-4` denominator floor produced **`1.0 / 1e-4 = 10000.0`**, mixing Phase-3 numerator with Phase-2 denominator. `SBP-01` will measure phase-matched SNR explicitly alongside exact numerator/denominator components.

## 4. Telemetry Repair (`Section 2.4`)

In `sbp-00/src/sbp_common.py`, `ctypes.windll.kernel32.GetCurrentProcess()` omitted `restype = wt.HANDLE`, causing 64-bit `HANDLE` truncation and returning `priority_below_normal: False`, `rss_mib: -1.0`. Verified live repair in `sbp-01/src/sbp01_common.py` using `ctypes.WinDLL` explicit `argtypes`/`restype` (`wt.HANDLE`, `wt.DWORD`, `wt.BOOL`), confirming `SetPriorityClass = 1` (`GetPriorityClass == 0x4000`, `BELOW_NORMAL`) and `GetProcessMemoryInfo = 1` (`WorkingSetSize > 0` MiB).
