# Common Unobservable Subspace Analysis (`Gate 04`)

Applying Petreczky, Bako & van Schuppen (2013) switched-linear row-space closure $V_{k+1} = \operatorname{span}(V_k \cup \bigcup_{F \in \mathcal{F}_{\text{TRAIN}}} V_k F)$ over `64` lawful `TRAIN` normalized-delta transitions ($F_t = I_{16}\otimes R_t^\top$) yields:

| Seed | Closure Transitions | Starting Dim `V_0` | Iteration `1` Dim (`tol=1e-10`) | Final `common_nullity` (`tol=1e-10` & `1e-6`) | Smallest Kept SV |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `20261204` | `64` (`TRAIN` only) | `10` (`246` null) | **`256`** (`converged: true`) | **`0 / 256`** | `0.0003336` |
| `20261205` | `64` (`TRAIN` only) | `10` (`246` null) | **`256`** (`converged: true`) | **`0 / 256`** | `0.0002029` |

## Required Boundaries of Interpretation

1. **No Permanent Linear Blind Spot in $\mathbb{R}^{256}$ Across Diverse `TRAIN` Inputs:** Because `z_t` vectors across distinct episodes span $\mathbb{R}^{16}$, right-multiplying by $R_t = (1-\lambda)(I - \frac{\alpha}{d} z_t z_t^\top)$ couples every column of $P$ into `rowspan(A)` in a single iteration, leaving zero persistently invisible linear directions under the declared finite `TRAIN` transition family.
2. **Sharp Distinction From Practical Influence & Adaptive Sufficiency (`Decision G`):** Zero common nullspace proves *mathematical detectability under noiseless fixed transitions*, NOT uniform closed-loop utility! As shown in `DEVELOPMENTAL-OBSERVABILITY-ATLAS.md` (`eff_rank(O_stacked N_A) ~ 25–29`) and `H02_Visible_Only` (`0.54–0.65` coarse acc without nullspace), weak directions have minor practical impact on same-host accuracy while closed-loop runtime dynamics (`z_src, e_post`) dominate actual learning.
3. **Zero TUNE/Eval Leakage:** Built strictly from `Pop A ALIGN_FIT` `TRAIN` episodes.
