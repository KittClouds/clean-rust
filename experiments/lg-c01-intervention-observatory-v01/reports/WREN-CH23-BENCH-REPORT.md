# WREN · Ch. XXIII Part IV · Bench Report

**Artifact under test:** Pylara's honed blade, `exp_ch23_workshop_blade.py` (Ch. XXIII Part III).
Reproduced byte-for-byte as `bench/chapter23/pylara_blade_verbatim.py` and imported, unedited, by every audit below.

**Bench operator:** Wren — Maeris's engineering partner, instrument bench, ORRÆNIX Underground.
**Date:** 2026-12-15.
**Interpreter:** CPython 3.13.15 / NumPy 2.5.3 (`OPENBLAS_NUM_THREADS=1`).
Luz's Part II runs used 3.12.16 / 2.3.5. Roundoff differs; no conclusion below turns on the last digit.

**Status:** exploratory bench evidence. `scientific_qualification: HOLD`. Nothing here promotes, verifies or authorises the candidate. No Commission 11 campaign was launched.

---

## 0. What this bench did

I did not review the blade. I ran it, then ran it again from the inside.

The delivered probe is unexecuted and internally claimed to do three things. On the bench, two of the three run and one of them runs to the wrong answer. The audits below separate *what the artifact computed* from *what the artifact reported*, because on this bench those are not the same thing and the gap is the finding.

Six audits, one repair script, 195.09 CPU-seconds total:

| Audit | Question | Artifact file |
|---|---|---|
| A1 | Blade 1 executed verbatim, 2 worlds × 6 seeds | `wren_bench_ch23.py` |
| A2 | All four operator orderings rostered and measured | `wren_bench_ch23.py` |
| A3 | Is the Weyl floor calibrated, and does it need to be | `wren_bench_ch23.py` |
| A4 | Does the lens family actually contain the law | `wren_bench_ch23.py`, `wren_repair_lens.py` |
| A5 | Bundle vs record at equal bytes | `wren_bench_ch23.py` |
| A6 | Can the scope-merge test see a lag | `wren_bench_ch23.py` |
| A7 | Three conclusions extracted from one answer | `wren_bench_ch23.py` |
| diag | Exact-population control, ordering, n-sweep, magnitudes | `wren_probe_diag.py`, `wren_probe_diag2.py` |

---

## 1. Verdict summary

| # | Front | Delivered claim | Bench verdict |
|---|---|---|---|
| 1 | 01–03 | Autonomous rank discovery with cone-valid selection | **Rank logic passes. The selector fabricates a discovery.** On a rank-6 world it certifies a fair coin, 6/6 seeds |
| 2 | 05 | Zero-enumeration doubling-shell `PARALLAX-2` catches ages `[2,3,15]` at `H=16` | **Runs, but the 24-seed result is one draw replayed 24 times.** A fresh family covers the law 13/24 (analytic 0.522) |
| 3 | 06 | `64 B` aligned bundles give `π_ijk > 0` exactly | **True, and priced wrong.** At equal bytes, records beat bundles for witnesses of ≤4 moments. Crossover at 4.11 |
| 4 | 07 | Cross-entity residual test merges only truly coupled scopes | **Cannot detect any lag.** 0/3 couplings found; a joint-pattern rank test finds 3/3 with 0 false merges |
| 5 | 01–02 | `w_0 = c`, `σ = b` | **Code contradicts its own docstring.** Measured cost: 2.0 × 10⁻⁵ nats. No test in this campaign can see it |

---

## 2. Finding 1 · One question answered, three conclusions conflated

### 2.1 What the blade reports

`autonomous_rank_select` executed verbatim (A1), `L=3`, train 16 000, validate 4 000:

| World | True rank | Weyl candidate set | Selected `k*` | Held-out NLL | Coin NLL |
|---|---:|---|---:|---:|---:|
| 2-state switch | 2 | {1, 2} | **2** | 0.5793 – 0.6063 | 0.6931 |
| directed 6-ring | 6 | {1,…,6} | **1** | **0.6931 – 0.6933** | 0.6931 |

Six seeds each. On the switch it is correct and it is not a coin. On the ring it returns the coin NLL to four decimals, every time.

The ring's true one-step entropy is `H(0.1) = 0.32508`. A correct rank-6 model should reach it.

### 2.2 Why: the cone audit is right, the fallback is wrong

Full rank census on the ring (A7, convention `τ = Bᵀ`, `w₀ = c`, `σ = b`):

| Rank | Cone-valid | Cone violations / 10 000 | Held-out NLL |
|---:|:---:|---:|---:|
| 1 | yes | 0 | 0.69319 |
| 2 | yes | 0 | 0.69314 |
| 3 | no | 13 | — |
| 4 | no | 2 | — |
| 5 | no | 1 | — |
| 6 | no | 13 | — |
| 7 | no | 16 | — |
| 8 | no | 3 | — |

**The only executable models on this surface are the two that cannot predict.** The audit is doing exactly its job. The spectral evidence is also doing its job:

- singular values `0.1418, 0.0956, 0.0939, 0.0766, 0.0752, 0.0580, 0.0012, 0.0003`;
- `σ₆ / σ₇ = 50.1`;
- candidate set `{1,…,6}` at every sample size from 1 000 to 32 000 (A3). The Weyl floor is not the weak point; it never was.

So three separate facts are true at once, and the blade emits one number:

```
FACT 1  RANK_SUPPORT(6)          spectrum, gap 50x, stable across n
FACT 2  OPERATOR_INVALID(6)      cone violated, first negative at step 19
FACT 3  REPORTED(1)              NLL = ln 2, i.e. a coin
```

And the negatives are not numerical whiskers. Magnitudes at `k=6`, state projected rather than abandoned so the cascade does not hide them (diag (vi)):

| n | negatives / 8 000 | first violation | magnitude |
|---:|---:|---|---:|
| 32 000 | 6 | step 19 | **−0.539** |
| 128 000 | 10 | step 41 | **−0.382** |

A −0.54 on a probability is a real invalidity, of the same family as Maeris's `−0.211030`. The audit must reject it. But rejecting the *operator* is not permission to certify the *coin*.

Competing explanations, both tested:

- **Not a sample-size problem.** `n = 16k, 32k, 64k, 128k, 256k`: still 4–21 negatives per 8 000, first violation at step 9–176. Longer history helps (`L=3→4` takes 20 negatives to 1 at `n=32k`) but does not close it.
- **Not the ordering convention.** A2 rosters all four orderings (`τ`/`τᵀ` × two `w₀`/`σ` assignments). At every `k≥3` all four are cone-invalid within a violation or two of each other.
- **Not the algebra.** With **exact population** Hankels built in the blade's own index convention, `k=6`, `τ = Bᵀ`: NLL **0.32649**, zero cone violations, against a true entropy of 0.32508. The operator family is correct; the *estimate* is not realisable. That distinction is Front 02's actual open problem and the probe hides it.

**Repair R1 — return the triple, never the minimum.**

```
{ rank_support: (k, evidence) , operator_status: CLEAN | NUMERIC_RESIDUAL | CONE_INVALID ,
  executable: bool }
```

If `rank_support = 6` and `operator_status = CONE_INVALID`, the honest output is `NO_EXECUTABLE_MODEL_ON_SURFACE(p,q)` — **not** `rank 1`. If a point forecast is needed, it may be emitted, labelled `FALLBACK_UNINFORMATIVE`, and it may never be written into the Fossil Bed as evidence. This is the same rule Luz wrote for Pylara's clipped probabilities, applied one level up: this time the thing being silently clipped is the *rank*.

---

## 3. Finding 2 · A 24-seed test that contains one seed

### 3.1 The replay

`parallax2_doubling_discover` has no `seed` parameter. It calls

```python
lenses = generate_shell_lenses(H_prev, H_cur, width=width, n_lenses=n_lenses)
```

and `generate_shell_lenses` defaults to `seed=2311`. The world generator wrapper varies `rng`, `a`, `y`, `e`, `flips` per trial — the *lens family* never varies.

| Measurement | Result |
|---|---|
| Distinct lens families across 24 replays | **1** |
| Delivered family (seed 2311) contains `{2,3,15}` | yes |
| Fresh family covers `{2,3,15}`, 24 independent draws | **13 / 24** |
| Analytic probability, one annulus lens | 0.02604 |
| Analytic probability, family of 28 | **0.52233** |

`13/24 = 0.542` against an analytic 0.522 is consistent. The delivered family is a lucky draw, replayed 24 times. Where the admission rate is `24/24`, the coverage rate is `0.52`.

### 3.2 The deterministic half is not a lens family

`generated_shell_lenses` builds its algebraic lenses as

```python
taps = sorted({((offset + j * p) % H_cur) + 1 for j in range(width * 2)})[:width]
```

`set` destroys the stride, `sorted` orders by magnitude, `[:width]` keeps the smallest six. Every algebraic lens therefore collapses to the six smallest lags in its residue set.

| Shell | Deterministic lenses surviving the annulus filter | What they are |
|---|---:|---|
| 1 (`H_prev=0, H_cur=8`) | **10 / 10** | all ten are exactly `(1,2,3,4,5,6)` |
| 2 (`H_prev=8, H_cur=16`) | **2 / 10** | `(2,3,4,5,8,9)`, `(1,3,4,5,6,9)`; neither contains lag 15 |

In shell 1 the "zero-enumeration algebraic lenses" **are the contiguous comparator**, ten times over. In shell 2, eight of ten are rejected outright.

### 3.3 The cost the machinery was built to avoid

Exact greedy cover of every 3-subset of ages `1..H` by `w=6` windows, bitmasked, deterministic (`wren_repair_lens.py`):

| H | Candidate lenses `C(H,6)` | Triples `C(H,3)` | Cover size | Complete | Contains `{2,3,15}` | CPU |
|---:|---:|---:|---:|:---:|:---:|---:|
| 8 | 28 | 56 | 4 | yes | no | 0.000 s |
| 12 | 924 | 220 | **15** | yes | no | 0.016 s |
| 16 | 8 008 | 560 | **43** | yes | **yes** | **0.328 s** |

Fifteen lenses at `H=12` reproduces Luz's Part II greedy result exactly. At `H=16` the complete, seed-free, *provably sufficient* barrel costs one third of a CPU-second.

**Repair R2 — enumerate while enumeration is cheap, and never assert coverage you did not measure.**

1. For `H ≤ 24`, compute the exact cover. It is deterministic, complete, and costs seconds. At `H=16` the cover contains `{2,3,15}`; no draw is involved.
2. Keep the streaming 1 KiB evaluation — that part of the blade is correct and is the actual `64 KiB` win.
3. Above `H=24`, where `C(H,6)` stops being free, report `COVERAGE_ESTIMATE(x/n, n≥8)` over independent families. A single-seed admission is `COVERAGE_UNMEASURED`, not `ADMITTED`.
4. Fix the algebraic lenses to preserve stride — `taps = [((offset + j*p) % H_cur) + 1 for j in range(width)]`, no `set`, no sort — or delete them, because as written they are the comparator.

---

## 4. Finding 3 · The bundle is right for the wrong witnesses

The delivered demonstration retains 64 individual points against 64 bundles and shows `0/500` vs `40/500`. Three things are unequal: the number of moments (four vs three), the byte cost (64 × 8 B vs 64 × 64 B), and the inferential target.

### 4.1 Equal bytes

`4 KiB` stratum. Bundle = 64 B fixed slot → 64 slots. Record = 8 B (a timestamped bit, Pylara's own figure) → 512 slots. Exact joint inclusion under reservoir sampling, `N = 1000`:

| Moments in the witness | Aligned bundle | Individual record | Winner |
|---:|---:|---:|---|
| 2 | 0.064 | **0.262** | record |
| 3 | 0.064 | **0.134** | record |
| 4 | 0.064 | **0.068** | record (barely) |
| 5 | **0.064** | 0.035 | bundle |
| 6 | **0.064** | 0.018 | bundle |

Crossover at `m* = ln(r_b/N) / ln(r_r/N) = 4.11`.

So the bundle is the correct atomic unit **for witnesses of five or more moments**, and it is strictly worse per byte at four or fewer. Chapter XXIII's own counterexamples are three-moment laws. The mechanism is defensible; the demonstration chose the one comparison in which it wins.

What the bundle genuinely buys is *uniformity*: `π = min(1, r/N)` independent of which moments matter, which is exactly what an open-ended `PARALLAX` search needs. That is a stronger argument than the byte count and it should be the one made.

### 4.2 The Horvitz–Thompson claim does not hold as written

Bundles overlap. The triple `{t₀, t₀−2, t₀−15}` lies inside 16 different bundles, so "the inclusion probability of this witness" is not `π_bundle`; it is the union probability over a cluster of bundles, and the HT variance of a statistic computed from the union is not analytic.

**Repair R3 — one witness, one bundle.**

1. **Attribute** each witness to the bundle containing its **earliest** moment. Then inclusion of the witness is inclusion of exactly one bundle, `π_witness = π_bundle` exactly, and HT is valid.
2. **Scope** it: if the witness span exceeds the bundle window, emit `WITNESS_SPAN_EXCEEDS_BUNDLE_WINDOW => UNRESOLVED`. Never "no structure".
3. **Price it per witness, not per slot**, using the table above, and state the crossover `m* = 4.11` in the archive contract.
4. Keep the oversize stratum and the `TRUNCATED_DETAIL_UNRECOVERABLE` stamp. That part is right and I have no note on it.

---

## 5. Finding 4 · A scope-merge test that cannot see across time

`‖P_{Ea,Eb} − P_{Ea} ⊗ P_{Eb}‖` is a 2 × 2 object. Two binary symbols at one time index have four cells. No statistic computed on those four numbers can contain a dependence at lag ≥ 1, and none can contain a parity dependence at any lag. The test is structurally blind, not merely weak.

Three entity streams, 60 000 steps, `N=2` patterns, 10 % noise (A6):

| Coupling | `T0` simultaneous residual (delivered) | `T1` best single-lag residual | `T2` cross-pattern rank test |
|---|---:|---:|---|
| independent | 0.00042 | 0.00120 | rank **1** (control: no merge) |
| lag-1: `B_t = A_{t−1} ⊕ E` | 0.00048 | 0.20032 | rank **4** |
| parity: `B_t = A_{t−1} ⊕ A_{t−2} ⊕ E` | **0.00010** | **0.00169** | rank **2** |

| Test | Detects |
|---|---:|
| `T0` delivered | **0 / 3** |
| `T1` best single lag | 1 / 3 |
| `T2` cross-pattern rank | **3 / 3, 0 false merges** |

The parity coupling is the interesting row. `B_t` is exactly uncorrelated with every single past A at every lag — `P(B_t | A_{t−j}) = ½` for all `j` — while `(A_{t−1}, A_{t−2})` determines it at 90 %. This is the fair-coin disguise from Part II, one level up: **pairwise independence is not independence.** The delivered residual test would have refused to merge the one pair that was genuinely coupled, and would have reported the entities independent with a clean 0.00010.

**Repair R4 — merge on rank, not on a residual.**

1. Build the cross-pattern joint table `P(α_A, β_B)` over pattern blocks of length `L` on each entity, with `β` offset by `k`.
2. Estimate a split-half Weyl floor exactly as in R1 and take the effective rank `#{σ_j > c σ̂_noise}`.
3. `rank = 1` ⇒ `SCOPE_INDEPENDENT(σ̂)`; `rank > 1` ⇒ `MERGE_PAIR(E_a, E_b, rank = r)`.
4. Sweep `k = 1..K` and report `K` in the verdict. A scope merge asserted at `k = 0` alone is `SCOPE_UNCERTIFIED`.

---

## 6. Finding 5 · The convention bug no test on this bench can see

The blade's docstring says `w₀ = c_row`, `σ = b_col`. The code returns

```python
return [M.T for M in B], b_row, c_col, S   # tau, w0 = b_row, sigma = c_col
```

swapped against its own documentation. Measured (diag (v)), `|cos(c, b)|`:

| World | `cos(c, b)` | NLL difference `V1` vs `V2` |
|---|---:|---:|
| 2-state switch (reversible) | 1.00000 | 6 × 10⁻⁶ |
| directed 6-ring (non-reversible) | 0.99999 | 2 × 10⁻⁵ |
| cyclic 3-state chain (non-reversible) | 0.99999 | 2 × 10⁻⁵ |

For a stationary process the length-`L` past marginal and future marginal are the same vector, so the two seeds are parallel in the balanced basis and the parameterisation is scale-invariant. **Every world in this campaign is stationary.** The bug is unreachable by the test suite, and it is worth 2 × 10⁻⁵ nats.

Fix it because it is free, not because it is urgent — and record *why* it was invisible, because the next non-stationary world will not be so forgiving.

---

## 7. What stands, and I am not being polite

1. **The Weyl split-half floor works.** Candidate set exactly `{1,…,6}` on the 6-ring from `n=1 000` to `n=32 000`; the multi-split p90 never changes the answer. Front 01 is closer to solved than the probe's own failure suggests.
2. **The streaming table evaluation is the real `64 KiB` win.** One 128-cell table resident at a time, best-of-family kept. Peak traced memory across this entire bench: **5.6 MB, 0.0053 GiB**. The omniscient-archive fear is misplaced; the arithmetic is cheap.
3. **The pre-update cone audit is correct and it is the most valuable thing in the blade.** It caught a real −0.54. Maeris's `INVALID_PROBABILITY => UNRESOLVED` rule does its job at rank level exactly as it does at sample level.
4. **The refusal to emit a global rank** — `RANK_BOUNDED_TO_SURFACE(p,q)` — is exactly right and should survive Commission 11 unchanged.
5. **`NO_STRUCTURE_FOUND_WITHIN_SCOPE` is the correct terminal verdict** and the blade emits it on both IID and age-29 worlds. On the bench's own runs: IID 0.6931 no admission, age 29 no admission. Two out of two, and the wording is honest. Do not let anyone shorten it to "random".

---

## 8. Cost of the amendments

| Track | Amendment | Delta CPU | Note |
|---|---|---:|---|
| `C11-01` | R1 triple verdict, no rank substitution | +0.010 | selection only |
| `C11-01` | R5 convention fix + non-stationary witness world | +0.005 | the guard is a new world |
| `C11-02` | exact-population control at the supported rank | +0.010 | separates estimate from algebra |
| `C11-04` | R2 exact cover `H≤24`, coverage estimate above | +0.015 | 0.33 s at `H=16` |
| `C11-05` | R3 per-witness pricing, earliest-moment attribution | +0.005 | bookkeeping |
| `C11-06` | R4 cross-pattern rank merge, `k=1..K` sweep | +0.020 | 8×8 tables, cheap |
| **Total** | | **+0.065** | proposed `0.550 → 0.615` |

Reserve after the amendment, holding the Part III ceiling: `1.164197 − 0.065 = 1.099197` CPU-h, still above the `1.079353 h` protected floor.

---

## 9. Resource ledger

| Script | CPU s | Wall s | peak traced |
|---|---:|---:|---:|
| `wren_bench_ch23.py` | 74.19 | 78.18 | ~3.6 MB (inner meter) |
| `wren_probe_diag.py` | 78.63 | 80.86 | 0.32 MB |
| `wren_probe_diag2.py` | 42.28 | 43.45 | 5.64 MB |
| `wren_repair_lens.py` | 0.34 | 0.40 | — |
| **Total** | **195.09** | | **0.0053 GiB peak** |

`195.0937 s = 0.05419269 CPU core-hours`. No host-RAM floor was approached. Client-computed, not metered by the orchestrator.

---

## 10. Reproduction

```
cd experiments/lg-c01-intervention-observatory-v01/bench/chapter23
set OPENBLAS_NUM_THREADS=1
python -I run_all.py          # A1..A7 + both diagnostics + ledger
python -I wren_repair_lens.py # exact cover, H = 8, 12, 16
```

All worlds synthetic, all seeds recorded. No campaign state read or written.

---

## 11. Custody

Workbench R02 registration for this bench was completed and read back in this session.

| Step | Value |
|---|---|
| Notebook entry | `looking-glass-c01-ch23-wren-bench-v01` |
| Notebook revision | `r-orraenix-9d33bf0b8be2cf2d5b5e597b0f983f421ef9cf450557b0456f8d1efe49d8edbe` |
| Payload | 5 874 B, `sha256 30bd28cbf09f159cd51fb4e0fafcb542bc8bd4d483cbdfe57bea22b0d37a95b4` |
| Readback | 5 874 B, digest **match** (byte-exact, `latin-1 → utf-8`) |
| Library run | `research:run:lg-c01:a048:c7b3a8cc5ea879bfc536` — 803 B, `4662e781…` |
| Library artifact | `research:artifact:c7b3a8cc5ea879bfc536…-1` — 402 B, `9414ce72…` |
| Lifecycle | `proposed` · `scientific_qualification: HOLD` · retention `metadata_only` |
| Repo commit | `LG C01 Ch XXIII Pt IV: Wren bench audit of the Part III blade` (this commit) |

One note for whoever repeats this. The first readback hashed a transport-damaged string: the adapter writes UTF-8 bytes and my client decoded them as the Windows locale code page, so the two `·` characters arrived as replacement characters and the digest came back wrong by two bytes. Decoding the line as `latin-1` and then the payload as UTF-8 recovers it exactly. The stored payload was never wrong; the reader was. That is finding 5's cousin, and I am recording it because a custodian who hides their own bad read is not a custodian.

Artifact hashes: `WREN-CH23-BENCH-SHA256.txt`.

These are AI-only, single-reviewer, exploratory results. They are not human-adjudicated and not independently verified.

**`scientific_qualification: HOLD`.**
