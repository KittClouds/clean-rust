# AZOTH-a004 · Mathematical Witness

For a cubic Boolean polynomial `f(x)` over GF(2):
1. Choose pivot `x_i` and split `f = f_0 ^ x_i * D_i(f)`, where `f_0` omits `x_i` and `deg(D_i(f)) <= 2`.
2. Factor the quadratic part of `D_i(f)` symplectically into `r` pairs `(p_t, q_t)`.
3. **Critical caught & fixed bug (Build-1):** Symplectic factoring of `D_i(f)` introduces an affine residual `l_sl = XOR_t (p_t & q_t)` on the slice; omitting it breaks `x_i * D_i(f)` equivalence! Including `sub = <l_sl, x> ^ XOR_t (<p_t, x> & <q_t, x>)` restores exact `0/48` Python + `0/32` Odin mismatches.
4. Boolean idempotence `x^2 = x` is enforced whenever expanding products of 3 linear forms.
