# MORPH-00A · Mathematical Derivations & Reference Equations

1. **Organism State Tuple:**
   $$\mathcal{M}_t = (X_t, K_t, A_t, C_t, R_t, W_t)$$
   All fields live explicitly inside `Morph_World` with zero hidden global state.

2. **Exact Integer Conservation Law:**
   $$E_{\text{init}} + \sum_t E_{\text{inflow}} = \sum_{i=1}^N E_i(t) + E_{\text{exec}} + E_{\text{comm}} + E_{\text{dev,K}} + E_{\text{dev,A}} + E_{\text{dev,C}} + E_{\text{loss}} + E_{\text{retired}}$$
   Audited after every run (`morph_conservation_error == 0`).

3. **Association Surplus (Diagnostic Definition):**
   $$\Gamma_{AB} = C_{\text{sep}} - C_{\text{joint}}$$
   Autonomous constituents NEVER receive $\Gamma_{AB}$; they update local `surplus_ema` strictly from experienced task outcomes across permeability-gated messages (`delivered = (sig * k) >> 7`).

4. **Continuous Phase-Transition Reference (`M02`, verified independently by Python oracle):**
   $$\dot{x} = \alpha(r_0 + r_1 x^2)(1 - x) - \beta x, \qquad \alpha=\beta=1,\; r_0=0.02,\; r_1=5$$
   Roots verified numerically (bisection, 60 iterations): `x_1 = 0.02191` (stable), `x_2 = 0.25115` (unstable threshold), `x_3 = 0.72694` (stable). Native integer Q7 implementation yields `max_hyst_gap = 110` without forcing equilibrium equality.

5. **Organizational Scale Hypothesis (`M03`):**
   $$J(n) = \frac{A}{n} + Bn, \qquad n^* = \sqrt{\frac{A}{B}}$$
   Tested blindly via scalar experienced energy bills + `+1` developmental trial fee across 4 `(A, B)` regimes (`n* = 4, 16, 16, 32`).

6. **Executive Intervention Ratio (`M06`):**
   $$D_{\text{exec}}(H) = \frac{N_{\text{executive interventions}}}{N_{\text{local events}}}$$
   Verified `D_exec = 0.000000` (`0 / 3,584`) alongside viable post-reunion competence (`87.77%`).

7. **Individuality Criterion (`M07`):**
   Requires BOTH high lagged predictive coherence proxy $|(c_{00}+c_{11})-(c_{01}+c_{10})|/N \ge 0.40$ AND real twin-clone causal intervention specificity `c_in >= 2 * c_out > 0`. External common-cause clocks (`MI = 0.984, c_in = 0.00`) are explicitly classified `NO_IDENTIFIABLE_INDIVIDUAL`.
