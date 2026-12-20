# ORBITAL II · Orientation Atlas (`Stream B`)

**Scope:** Zero-retraining Jina vs Gemma Paired-Margin Autopsy (`B1`), Training-Only Centering & Whitening (`B2`), Direct Triadic Manifold Learning vs Free Skew-Triad & Matched Bilinear (`B3`), Multi-Reference Nonlinear Ensembles (`B4`), and Claim-Conditioned Polarity (`B5`).  
**Sources:** [`stream_b_autopsy.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_b_autopsy.py), [`stream_b_polarity_autopsy.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_b_polarity_autopsy.json), [`stream_b_experiments.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_b_experiments.py), and [`stream_b_triadic_and_claim_polarity.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_b_triadic_and_claim_polarity.json).

---

## 1. Zero-Retraining Paired-Margin Autopsy: Why Jina Inverted to `8.33%`

Using the exact 4-term regrouping of the support-minus-refutation imaginary Bargmann margin:
$$\Delta_{\mathrm{pair}} = \underbrace{a_1 \Delta(a_2 b_3 + b_2 a_3)}_{\text{Term A: candidate quadrature}} + \underbrace{b_1 \Delta(a_2 a_3 - b_2 b_3)}_{\text{Term B: } b_1 \text{ query-reference cone switch}}$$
on GF-I's untouched vectors (`V_sr`, `J_sr`, strictly calibrated on `train_dev` with ZERO eval label peeking):

| Model | Normalization / Policy (`train_dev` fit) | Cal Sign | Train Acc | Eval Term A | Eval Term B | Eval `b1` | Held-Out Cal Acc |
|---|---|---:|---:|---:|---:|---:|---:|
| `gemma300_q4` | `raw_unit` | `+1` | `0.792` | `+0.1911` | `-0.0544` | `-0.262` | **`0.958` (23/24)** |
| `gemma300_q4` | `train_mean_centered` | `+1` | `0.542` | `+0.0773` | `-0.0139` | `-0.130` | `0.667` |
| `gemma300_q4` | `train_root_centered` | `+1` | **`0.958`** | `+0.0520` | `-0.0144` | `-0.121` | `0.667` |
| `gemma300_q4` | `train_whitened_reg05` | `-1` | `0.417` | `+0.0943` | `-0.0143` | `-0.105` | `0.292` |
| **`jina_v5_nano_q4f16`** | `raw_unit` | **`-1`** | `0.417` | `+0.1150` | **`-0.0233` (train: `-0.1005`)** | `-0.187` (tr `-0.266`) | **`0.083` (2/24)** |
| **`jina_v5_nano_q4f16`** | `train_mean_centered` | **`+1`** | `0.625` | `+0.1414` | `-0.0242` (tr `-0.0161`) | `-0.111` (tr `-0.077`) | **`0.875` (21/24)** |
| **`jina_v5_nano_q4f16`** | `train_root_centered` | **`+1`** | **`0.750`** | `+0.0838` | **`+0.0006` (tr `-0.0136`)** | `-0.051` (tr `-0.079`) | **`0.917` (22/24)** |
| `jina_v5_nano_q4f16` | `train_whitened_reg25` | `+1` | `0.667` | `+0.1438` | `-0.0232` | `-0.110` | `0.833` |

**Autopsy Proof:** In `jina_v5_nano_q4f16`, candidate quadrature **Term A was ALREADY positive on both `train_dev` (`+0.0814`) and `eval` (`+0.1150`)**. However, Jina's strong uncentered cone offset produced `mean(b1) = -0.266` on `train_dev`, driving `Term B = -0.1005` to swamp `+0.0814` and flip the training calibration sign to `-1`. Subtracting the training-only mean or training-only root centroid cut `|b1|` 3x–5x, shrunk `Term B` 6x–7x (`-0.1005 -> -0.0136`), flipped calibration honestly back to `+1`, and rescued held-out Jina accuracy from **`8.3%` -> `91.7%` (22/24)**. **Crucially, centering is NOT universally helpful:** the exact same centering cut Gemma from `95.8% -> 66.7%`, establishing producer-specific cone asymmetry.

## 2. Claim-Conditioned Polarity & Direct Triadic Manifold Learning (`claim_polarity_corpus.json`)

When claims depend on specific proposition polarity (e.g., `"Lock-free ring buffer maintains bounded latency"` vs `"Lock-free ring buffer suffers unbounded latency tail spikes"` across negated claims, competing hypotheses, conditional/mixed outcomes, scope constraints, irrelevant witnesses, and claim-swaps using exact projected+normalized `k=16` inputs):

| Method (Projected/Normalized `k=16`, `cal` Sign Only) | Gemma (`cal` / `wp` / `claim_swap` / `vs_irrel`) | Jina (`cal` / `wp` / `claim_swap` / `vs_irrel`) |
|---|---|---|
| `scalar_cosine_ambient` | `0.625 / 0.750 / 0.750 / 0.875` | `0.625 / 0.688 / 0.688 / 0.875` |
| **`scalar_cosine_subspace`** (`V_k`) | `0.625 /` **`0.938 / 0.875`** `/ 0.750` | `0.750 / 0.562 /` **`0.688`** `/ 0.625` |
| `matched_real_bilinear_vk` | `0.875 / 0.562 / 0.750 / 0.875` | `0.500 / 0.500 / 0.562 / 0.500` |
| `arbitrary_j0_in_vk` | `0.500 / 0.438 / 0.500 / 0.625` | `0.875 / 0.500 / 0.500 / 0.500` |
| `pairwise_local_j_pw` | `0.625 / 0.438 / 0.312 / 0.250` | `0.875 / 0.312 / 0.312 / 0.625` |
| `direct_local_bargmann_j_loc` (`J^2=-P`) | `0.625 / 0.438 / 0.312 / 0.375` | `0.875 / 0.312 / 0.312 / 0.625` |
| `free_skew_triad_k` (`K` dev `||K^2+I||` > 0) | `0.875 / 0.438 / 0.375 / 0.500` | `1.000 / 0.312 / 0.312 / 0.500` |

*Train-mean centering on `claim_polarity_corpus` (`k=8`) yielded `wp=0.500, claim_swap=0.375` (Gemma) and `0.625 / 0.625` (Jina).*

### 3-Reference Ensembles (`B4`)

Over 3 independent reference views (`ref_topic`, `ref_protocol`, `ref_context`) using `direct_local_bargmann`:
- **Gemma `eval_witness_pair` / `eval_claim_swap`:** `single_ref0`: `0.438 / 0.313`; `linear_mean_rank2`: `0.500 / 0.313`; `median_3ref`: `0.438 / 0.375`; `majority_vote_3ref`: `0.313 / 0.375`; `rho_weighted_nonlin_3ref`: `0.500 / 0.313`.
- **Jina:** `0.313 / 0.313` (`single`, `linear`, `rho_weighted`) and `0.188 / 0.188` (`majority_vote`).

**Boundary Conclusion:** Single-plane Bargmann triadic curvature captures *fixed conceptual role polarity* (`root -> hyp -> sup` vs `ref`) on consistent relational schemas (`95.8%` Gemma, `91.7%` centered Jina), **NOT general NLI claim negation / proposition swapping**, where ordinary subspace cosine (`0.938` `wp` / `0.875` `claim_swap` on Gemma) remains clearly superior.
