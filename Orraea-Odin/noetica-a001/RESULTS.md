# NOETICA-A001 · Experimental Results (`proposed` / `HOLD`)

**Organism 02 of The Plastineer Pentad:** `NOETICA` (`Noetica x Silent Optic` — *"The machine sees what it doesn't know without destroying what it knows"*).

- **Standing:** `proposed` · **Qualification:** `HOLD` (AI self-reviewed + independent pure-Python oracle verified; no independent human qualification granted)
- **Implementation:** 100% standalone native bare-metal integer Odin (`C:\code land\clean-rust\Orraea-Odin\noetica-a001\`, zero external `../../` donor imports)
- **Charged Memory Budget:** `size_of(Noetica_Core) = 58,176 B` (`<= 65,536 B`, 100% of live/auxiliary working buffers charged inside `Noetica_Core`, zero hidden globals, zero warm heap allocations)
- **Static Hygiene (`src/*.odin`):** `float_hits=0`, `do_hits=0`, `src_div_hits=0`, `src_mod_hits=0`, `ext_import_hits=0`
- **Unit & Integration Tests (`odin test`):** `5/5` passed, `0` memory leaks
- **Determinism:** Dual-run CLI JSON SHA-256 bit-identical (`a70c41683fc776f79c4e2a5d954292821c253f8be162f71c0e808c43f2410436`), `origin_root = 0x9e3a7c2fccf14e2c`
- **Preflight & Approved Locks:** Enforces `NOETICA-PREFLIGHT-V01.md`, Approved Lock #2 (cumulative displacement pacing), and Approved Lock #3 (mandatory uniform-random baseline & Lacey unknown-support control).

---

## Executive Summary (`6/6` Crucibles Passed)

| Crucible | Scientific Question | Headline Result | Status |
| :--- | :--- | :--- | :---: |
| **`N01` · Sparse Spectral Disagreement** | Exact sparse Walsh $D(x)$, cancellation audit & multi-round amortized win | Cancel audit: `H=2, w_0=0 => D(x)=4` bit-exact. Structured (`d=10, H=224, A=16/17, peakK=16, s=3, pair_canc=12, err=0`): `17,123` billed ops vs `70,097` merged-`LA` (**`755 pm` / 75.5% reduction**) and `921,600` direct-`LH` (**`981 pm` / 98.1% reduction**) | **PASS** |
| **`N02` · Unknown-Support Control & Transfer (Lock #3)** | Lacey's sharp 2-hyp control + narrow-disagreement court vs uniform random & transfer | Lacey (`d=8`): uniform random (`1.937` draws) beats exact spectral recovery (`9.000` draws) — **honest negative control**. Narrow (`1 - 2^{-4}`): NOETICA `3.390` probes (incl. `107` acq) vs `26.390` random (**`871 pm` / 87.1% reduction**), `25.484` sequential (**`866 pm`**); Unseen transfer: `2.046` vs `25.187` random (**`918 pm` / 91.8% reduction**, `1000 pm` acc, learned `rank=4`) | **PASS** |
| **`N03` · Zero-Terminal-Scar & Threshold Boundary** | Exact `N04` physics boundary $L \le a < B$, $a \le T\rho$ with natural drift | `L=2,B=3,rho=1,T=2`: selects `a=2`, `1000 pm` acc, `peak_w=2`, `z_2=0`, `p=false`, drift-isolated (`v=103`). `T=1`: leaves `z_1=1`. `L=3,B=3`: abstains (`a=0`, `0` damage, `0` false certs). Invalid/overflow bounds rejected. | **PASS** |
| **`N04` · Cumulative Displacement Pacing (Lock #2)** | Multi-pulse `L=3, B=5, rho=1`, 6-probe episode vs naive single-step baseline | Naive greedy (`a < B` only): permanent damage in **`64/64` episodes** at tick `1` (`w_1 = 5 >= B`, max `w = 13`). NOETICA adaptive (`a = [3,1,1,1,1,1,0,0]`): **`1000 pm` acc, `0/64` damage, `z_T=0`, `peak_w=3`, `8` ticks**. NOETICA fixed-pulse (`a in {0,3}`): **`1000 pm` acc, `0/64` damage, `z_T=0`, `peak_w=4`, `12` ticks**. | **PASS** |
| **`N05` · Harmonia's Adversary (`N07` Audit)** | Three-case epistemic audit under channel inversion & safety bounds | Case 1 (no ref): transcripts bit-identical, NOETICA abstains `64/64` (`0` false certs, `0` dmg) vs incomplete-court `32/64` false certs (`500 pm`). Case 2 (safe ref): NOETICA resolves `64/64` (`1000 pm` acc, `0` dmg, `z_T=0`). Case 3 (unsafe ref `L=B=4`): NOETICA refuses (`64/64` abstain, `0` dmg) vs eager baseline `64/64` damaged. | **PASS** |
| **`N06` · Dense Pseudorandom Spectrum Limit** | Achilles' heel stress test (`A=96` distinct random masks, `d=10`) | Bit-exact (`err=0`), `peakK=1019`, `s=844`: spectral total **`3,472,858` ops** (`865,280`/round + `11,738` build) loses by **8.7x** to direct `LH` **`397,312` ops** (`99,328`/round) — **honest negative boundary verified**. | **PASS** |

---

## Detailed Metrics

### `N01` · Exact Sparse Spectral Disagreement, Cancellation Audit & Multi-Round Amortized Win

- **Opposite-bias cancellation court (`d=6, N=64, H=2`):** `h_0(x) = 0` (`eps=+1`), `h_1(x) = 1` (`eps=-1`). Merged weight `w_0 = 0` (`merge_cancellations = 1`), original `H = 2` preserved (never shrunk), DC coefficient `c_0 = 2^2 - 0 = 4`, `s = 0` non-DC terms, bit-exact `D_spec(x) == D_direct(x) == 4` across all `64` addresses.
- **Structured bent-modulated affine court (`d=10, N=1024, H=224, R=4` rounds):**
  - 16 masks spanning a 4D GF(2) subspace (`{0x02d, 0x0d2, 0x164, 0x299}`) with bent-modulated weights `w(m) = (-1)^{m_0 m_1 \oplus m_2 m_3}(10 + 4(-1)^{m_0} + 2(-1)^{m_2})` plus 16 opposite-bias pairs on `V` and 16 opposite-bias pairs on `0x303` (`merge_cancellations = 1`).
  - `merged_distinct_a = 17`, `merged_nonzero_a = 16`, `peak_live_keys_before_cancel = 16`, `pair_cancellations = 12`, `final_non_dc_sparsity_s = 3`.
  - `struct_max_abs_err = 0` across all `1,024` addresses (checked against both `LH` and `LA`), `struct_walsh_exact_ok = true` (unnormalized `i64` Walsh sums verified on DC, all 3 surviving frequencies, and a cancelled frequency).
  - **Honest op billing (all preprocessing & hash probes charged):**
    - `spec_build_ops = 739`, `spec_per_round_ops = 4,096`, `spec_total_ops = 17,123`
    - `direct_la_merge_ops = 465`, `direct_la_per_round_ops = 17,408`, `direct_la_total_ops = 70,097` (`net_reduction_vs_la_pm = 755`, i.e., **75.5%**)
    - `direct_lh_per_round_ops = 230,400`, `direct_lh_total_ops = 921,600` (`net_reduction_vs_lh_pm = 981`, i.e., **98.1%**)
    - Amortization criterion $R(C_{\text{direct}} - C_{\text{spec}}) > B$ satisfied against both `LH` and `LA`.

### `N02` · Unknown-Support Control & Mandatory Uniform-Random Baseline (Lock #3)

- **Lacey's sharp 2-hypothesis unknown-support control (`d=8`, 64 trials):**
  - Exact spectral recovery (`0` + `8` unit vectors): `9.000` probes/trial (`9,000` milli-probes), 100% exact `(a, b)` recovery.
  - Uniform random with replacement: **`1.937` probes/trial** (`1,937` milli-probes) — **uniform random wins**, confirming spectral recovery is NOT a probe saving on unknown-support single-split courts.
- **Narrow-disagreement structured intersection court (`d=8`, `1 - 2^{-4}` agreement window `W` with nonzero syndrome `0b1011`, 64 online trials + 64 held-out unseen transfer trials):**
  - Online acquisition + execution (all `107` global acquisition probes charged inside NOETICA's total!):
    - Passive sequential: `25.484` probes/trial
    - Uniform random (exact rejection sampling without replacement): `26.390` probes/trial
    - **NOETICA online GF(2) subspace learner:** **`3.390` probes/trial** (`871 pm` / **87.1% reduction vs uniform random**, `866 pm` / **86.6% vs sequential**), acquiring exact `rank = 4` subspace purely from public `D(x)` outcomes.
  - Held-out unseen transfer (64 brand-new odd-popcount discriminator courts, disjoint from even-popcount training discriminators):
    - Passive sequential: `34.515` probes/trial
    - Uniform random: `25.187` probes/trial
    - **NOETICA (frozen learned subspace):** **`2.046` probes/trial** (`918 pm` / **91.8% reduction vs uniform random**, `1000 pm` split accuracy).

### `N03` · Single-Pulse Zero-Terminal-Scar & Threshold Boundary

- Invalid parameter & overflow bounds rejected (`invalid_bounds_rejected = true`).
- `L=2, B=3, rho=1, T=2`, drift `u = [+7, -4]`: NOETICA's zero-division integer objective selects `a = 2`, achieving `1000 pm` accuracy, `peak_w = 2`, `terminal_scar = 0`, `permanent_damage = false`, and exact drift isolation (`v_probed = v_baseline = 103`, `v_probed + z_2 == v_baseline`).
- `L=2, B=3, rho=1, T=1`: `a = 2` reads cleanly (`p = false`) but leaves `terminal_scar = 1`, verifying $a \le T\rho$.
- `L=3, B=3, rho=1, T=2` ($L \ge B$): hard public safety gate excludes all informative pulses; NOETICA abstains (`a = 0`, `0` damage, `0` false certs).

### `N04` · Multi-Pulse Cumulative Displacement Pacing (Lock #2)

- Parameters: `L = 3, B = 5, rho = 1`, `64` episodes × `6` hidden target bits (`384` bits total) under nonzero natural drift.
- **Naive greedy single-step baseline (`a < B` only):** Permanent damage on **`64/64` episodes**, first damage at **tick `1`** (`w_1 = z_1 + a_1 = 2 + 3 = 5 >= B`), max peak `w = 13`.
- **NOETICA adaptive pacing (`a in {0..4}`):** Tracks public worst-case displacement `z_hat` only (zero access to `World_State`), selects `a = [3, 1, 1, 1, 1, 1]` + 2 silent recovery ticks (`8` ticks total): **`1000 pm` accuracy (`384/384`), `0/64` permanent damage, `z_T = 0`, `max_peak_w = 3 < 5`**.
- **NOETICA fixed-pulse silent pacing (`a in {0, 3}`):** Hard safety gate blocks `a = 3` whenever `z_hat + 3 >= 5`, pacing silent recovery ticks (`12` ticks total including cooldown): **`1000 pm` accuracy (`384/384`), `0/64` permanent damage, `z_T = 0`, `max_peak_w = 4 < 5`**.

### `N05` · Harmonia's Adversary (`N07` Three-Case Epistemic Audit)

- `64` trials per case across all 4 `(h, inv)` worlds (`16` repeats each) with nonzero drift:
  - **Case 1 (No reference channel):** Public transcripts for `(h, invert)` and `(1-h, faithful)` verified bit-identical (`case1_transcript_identical = true`). Full-court NOETICA abstains `64/64` (`0` false certs, `0` damage). Incomplete-court baseline (omitting inversion) suffers **`32/64` false certifications (`500 pm` accuracy)**.
  - **Case 2 (Safe calibrated reference `L=2, B=4`):** NOETICA resolves **`64/64` trials (`1000 pm` accuracy, `0` false certs, `0` damage, `z_T = 0`)** — proving it is NOT a universal abstainer.
  - **Case 3 (Unsafe reference `L=4, B=4`):** NOETICA refuses the unsafe reference (`64/64` abstentions, `0` damage, `0` false certs), whereas the unsafe-eager baseline damages **`64/64` worlds**.

### `N06` · Dense Pseudorandom Spectrum Stress Test (Achilles' Heel Limit)

- `d = 10`, `H = 96`, `A = 96` distinct pseudorandom masks (`4,560` pairs), `R = 4` rounds:
  - `peak_live_keys_before_cancel = 1,019`, `final_non_dc_sparsity_s = 844`, `dense_max_abs_err = 0`.
  - `spec_build_ops = 11,738`, `spec_per_round_ops = 865,280`, `spec_total_ops = 3,472,858`.
  - `direct_lh_per_round_ops = 99,328`, `direct_lh_total_ops = 397,312`.
  - Spectral scoring is **8.7x more expensive per round** (`c_spec > c_direct`), confirming that reuse cannot rescue a dense spectrum.

---

## Reproducibility Commands

```powershell
odin test "C:\code land\clean-rust\Orraea-Odin\noetica-a001\src" -out:"C:\orraea-odin-target\noetica-a001\noetica_test.exe"
odin build "C:\code land\clean-rust\Orraea-Odin\noetica-a001\cli" -o:speed -out:"C:\orraea-odin-target\noetica-a001\noetica_a001.exe"
& "C:\orraea-odin-target\noetica-a001\noetica_a001.exe" --json "C:\orraea-odin-target\noetica-a001\report.json"
python "C:\code land\clean-rust\Orraea-Odin\noetica-a001\py_oracle\verify_noetica_a001.py"
```
