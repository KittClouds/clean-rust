# NOETICA-A001 · Negative Results & Honest Mathematical Boundaries

Per `NOETICA-PREFLIGHT-V01.md` and the repository rules, every failed hypothesis, negative control, and operational limit is explicitly preserved alongside positive measurements.

---

## 1. `N02` (Lock #3) · Spectral Recovery Loses to Uniform Random Probing on Unknown-Support Single-Split Courts

- **Population:** Lacey's sharp 2-hypothesis court $\{0, a \cdot x \oplus b\}$ over $d = 8$ ($N = 256$) with exact point-only access to $D(x)$ and unknown nonzero $a, b$ (`64` trials).
- **Measured Outcome:**
  - Exact adaptive spectral recovery (`0` + `d` unit vectors): **`9.000` probes/trial** (`9,000` milli-probes) to identify $(a, b)$.
  - Uniform random probing with replacement: **`1.937` probes/trial** (`1,937` milli-probes) to find a maximally informative split ($D(x) = 4$).
- **Boundary Conclusion:** Spectral recovery is **4.6x worse** than uniform random draws when the goal is a single split on an unstructured 2-hypothesis court with dense splitting probability $1/2$. Online sparse feature acquisition earns its probe savings ONLY when disagreement is concentrated on a narrow structured subspace across repeated/related tasks (as demonstrated in `N02` Part 2B/2C, where agreement is $1 - 2^{-4}$ and random draws need $\sim 25\text{--}26$ probes).

---

## 2. `N06` · Dense Pseudorandom Spectrum Stress Test (Achilles' Heel Loss)

- **Population:** `d = 10` ($N = 1,024$), `H = 96` affine hypotheses with `A = 96` distinct pseudorandom masks and biases, scored across `R = 4` rounds over all `1,024` addresses.
- **Measured Outcome:**
  - Sparse spectral expansion is bit-exact (`dense_max_abs_err = 0`), verifying the loss is mathematical rather than an implementation defect.
  - Pairwise XOR expansion of `96` random masks (`4,560` pairs) fills nearly the entire frequency domain: `peak_live_keys_before_cancel = 1,019`, `final_non_dc_sparsity_s = 844`.
  - **Honest billed ops:**
    - Sparse spectral: `11,738` build + `4 * 865,280` scoring = **`3,472,858` total ops**.
    - Direct exhaustive scan (`LH`): **`397,312` total ops** (`99,328`/round).
- **Boundary Conclusion:** Because $C_{\text{spec}} = 865,280 > C_{\text{direct}} = 99,328$ (an **8.7x per-round slowdown**), $C_{\text{direct}} - C_{\text{spec}} < 0$: **no number of reuse rounds $R$ can ever amortize or rescue a dense spectrum**. Sparse spectral scoring must be gated on actual low sparsity ($s < A$ and $R(C_{\text{direct}} - C_{\text{spec}}) > B$).

---

## 3. `N03` · Sharp Physical Impossibility Boundaries ($a > T\rho$ and $L \ge B$)

- **Short horizon ($T = 1$ at $L = 2, B = 3, \rho = 1$):** Every informative pulse ($a = 2$) leaves a nonzero terminal scar $z_1 = \max(0, 2 - 1) = 1$ even though permanent damage is avoided ($p = \text{false}$). Zero-terminal-scar observation is physically impossible unless $a \le T\rho$ ($T \ge 2$).
- **Peak disturbance cannot be zero:** Even when $z_2 = 0$ at $T = 2$, the informative pulse still causes nonzero peak displacement $w_0 = 2$. In `N04` physics, strictly non-invasive (zero peak disturbance) informative sensing does not exist.
- **Inverted thresholds ($L = 3 \ge B = 3$):** Zero safe informative pulse exists. Any system attempting to certify $h$ without violating $B$ must abstain (`a = 0`, `0` damage, `0` false certs).

---

## 4. `N04` (Lock #2) · Naive Single-Step Safety Failure & Residual-Displacement Read Dynamics

- **Naive single-step failure:** Checking only `a < B` (`3 < 5`) ignores accumulated displacement $z_1 = 2$, causing `w_1 = 2 + 3 = 5 >= B` and **permanent absorbing damage on tick 1 in `64/64` episodes** (reaching `max_peak_w = 13`).
- **Residual-displacement observation subtlety:** In the exact `N04` model ($w = z + a$, read iff $w \ge L$), during fixed-pulse pacing (`a in {0, 3}`), when `z = 3 >= L = 3` and the observer abstains (`a = 0`), `w = 3 >= L` still returns a read of the next bit while relaxing `z' = 2`. This is an exact consequence of the preflight's `N04` state equations (and was explicitly audited to ensure `observer_select_safe_amp` scores `a = 0` symmetrically using the same `w_pub_lo >= L` rule).

---

## 5. `N05` · Epistemic Non-Identifiability Limits (Harmonia's Adversary)

- **Case 1 (No orientation reference):** `(h, invert)` and `(1-h, faithful)` produce **bit-identical public transcripts** under all safe observations. No adaptive policy can beat `500 pm` forced accuracy; omitting the inversion hypothesis creates unanimous **false certifications (`32/64` errors)**.
- **Case 3 (Unsafe reference channel `L_ref = 4 >= B_ref = 4`):** Resolution is physically accessible only by breaching the damage ceiling $B$ (`64/64` permanent damage for the unsafe-eager baseline). Under the hard safety constraint, honest abstention (`0` damage, `0` false certs) is the best achievable outcome.

---

## 6. Architectural & Scope Limits Not Claimed

- **Table capacity ceiling:** `SPEC_CAP = 2048` guarantees $\le 50\%$ load factor for all courts at $d \le 10$ ($N \le 1024$) and for sparse courts at $d \in \{11, 12\}$ with $\le 1,536$ pre-cancellation live keys, returning an explicit `overflow = true` flag if exceeded rather than silently corrupting coefficients.
- **Non-uniform weights / noisy observations:** As specified in `NOETICA-PREFLIGHT-V01.md`, `D(x) = 4 n_0 n_1` and `score(q) = D(q) - 2H(\lambda C + \mu S)` apply to equally weighted deterministic binary hypothesis courts; noisy sensors or nonuniform priors require a different declared objective.
- **Qualification standing:** This run is `proposed` / `HOLD` with `review = ai_self` plus independent pure-Python oracle verification. It has not received independent human qualification.
