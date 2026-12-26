# NOESIS Mathematical Contract (Zero-Float / Div-Free Core)

- **Kerdock (N01):** GF(2^9) mod `0x211` (`t^9+t^4+1`). Self=`1024`, intra-coset=`0`, cross-coset<=`32`. Intervals: `L_j = d_j - 32*(W-W_{c_j})`, `U_j = d_j + 32*(W-W_{c_j})`.
- **Distinct predicates:** raw within-coset `16*w_i > W-W_c` (RAW DOT ONLY), cert within-coset `8*w_i > W-W_c`, cert cross-coset `16*w_i > (W-W_{c_i})+(W-min_Wc)`, global scalar `17*w_min > 2*W`.
- **Mitosis (N02):** FFD + 1-move + 1-1 swap + 2-1 swap vs exact B&B oracle (`(40,31,29,29,22,20,19,6,5) -> OPT=2`).
- **CED (N03):** 7 impls across 6 algebras (`BOOL_OR_AND`, `PATH_COUNT_VEC`, `PATH_COUNT_SCALAR`, `GF2_PARITY`+affine cancel, `MIN_PLUS`, `MAX_PLUS`, `SAT_INT [-15,15]`).
- **Quotients (N04–N05):** GF(2) rowspace closure `R_{t+1} = R_t + sum R_t A_i` (`Phi A_i = T_i Phi`, `12->5`), nonlinear congruence Moore & Worklist (`12->4`).
- **Development & Migration (N06, Ω02):** Discovering a coordinate `r not in rowspan(Phi)` does NOT recover `rx` from `z=Phi x`. Affine fiber `F_z = {x : Phi x = z}` remains explicitly `UNRESOLVED` until lawful discriminating evidence arrives.
- **Shadow-free execution (N07):** `latent_vec[1024]`, `W_tot`, `W_c[4]` — zero node dictionary during readout or frontier extraction.
