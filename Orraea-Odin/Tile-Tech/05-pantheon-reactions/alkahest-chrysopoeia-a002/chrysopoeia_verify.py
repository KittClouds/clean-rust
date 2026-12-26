#!/usr/bin/env python3
"""
PANTHEON-ALKAHEST-a002 · CHRYSOPOEIA · Python Mathematical Verification
Verifies exact Dickson / symplectic factorization over GF(2) for n in {8,12,16,24,32,64}:
  f(x) = c0 ^ <l_res, x> ^ XOR_{t=0}^{r-1} ( <p_t, x> & <q_t, x> )
  with AND_count == r == rank(B) / 2 exact, and 0 coefficient-equivalence failures!
AST watchdog enforces zero floats in ChrysopoeiaKernels.
"""
import ast, json, pathlib, random


class ChrysopoeiaKernels:
    @staticmethod
    def gf2_dot(a, b):
        return (a & b).bit_count() & 1

    @staticmethod
    def gf2_rank(rows, n):
        mat = [r for r in rows if r != 0]
        ri = 0
        for col in range(n):
            piv = -1
            for r in range(ri, len(mat)):
                if (mat[r] >> col) & 1:
                    piv = r
                    break
            if piv == -1:
                continue
            mat[ri], mat[piv] = mat[piv], mat[ri]
            for r in range(len(mat)):
                if r != ri and ((mat[r] >> col) & 1):
                    mat[r] ^= mat[ri]
            ri += 1
        return ri

    @staticmethod
    def symplectic_factor(c0, lin_mask, B_orig, n):
        """
        Exact GF(2) alternating bilinear form factorization (Dickson/symplectic normal form).
        Given quadratic f(x) = c0 ^ <lin_mask, x> ^ sum_{i<j: B[i,j]=1} x_i x_j,
        produces r = rank(B)/2 pairs (p_t, q_t) and residual (c0_res, lin_res) such that:
          c0_res ^ <lin_res, x> ^ XOR_t (<p_t, x> & <q_t, x>) == f(x) identically!
        """
        B = list(B_orig)
        pairs = []
        # Extract symplectic hyperbolic pairs until B == 0
        while True:
            u = -1
            for i in range(n):
                if B[i] != 0:
                    u = i
                    break
            if u == -1:
                break
            row_u = B[u]
            v = (row_u & -row_u).bit_length() - 1  # lowest set bit j with B[u, j] == 1
            p = B[u]
            q = B[v]
            # Eliminate rank-2 alternating form p q^T + q p^T from B:
            # For each i, B[i] ^= (p_i ? q : 0) ^ (q_i ? p : 0)
            for i in range(n):
                if (p >> i) & 1:
                    B[i] ^= q
                if (q >> i) & 1:
                    B[i] ^= p
            pairs.append((p, q))

        # Recover exact residual linear mask and constant so coefficient equivalence holds!
        # Note: p_t(0)=0, q_t(0)=0 -> c0_res = c0.
        # For each basis e_i: factor_sum(e_i) = XOR_t (p_t[i] & q_t[i]).
        lin_res = lin_mask
        for p, q in pairs:
            lin_res ^= (p & q)
        return c0, lin_res, pairs

    @staticmethod
    def eval_factored(c0, lin_res, pairs, x):
        acc = c0 ^ ((lin_res & x).bit_count() & 1)
        for p, q in pairs:
            if ((p & x).bit_count() & 1) and ((q & x).bit_count() & 1):
                acc ^= 1
        return acc

    @staticmethod
    def certify_coeff_equiv(c0_orig, lin_orig, B_orig, c0_f, lin_f, pairs, n):
        """
        Exact algebraic coefficient certification:
          1. Constant term matches: c0_f == c0_orig
          2. Every basis linear term matches: lin_f[i] ^ XOR_t(p_t[i] & q_t[i]) == lin_orig[i]
          3. Every polarization entry matches: XOR_t(p_t[i]q_t[j] ^ q_t[i]p_t[j]) == B_orig[i,j]
        """
        if c0_f != c0_orig:
            return False, "const"
        lin_check = lin_f
        for p, q in pairs:
            lin_check ^= (p & q)
        if lin_check != lin_orig:
            return False, "linear"
        for i in range(n):
            row = 0
            for p, q in pairs:
                if (p >> i) & 1:
                    row ^= q
                if (q >> i) & 1:
                    row ^= p
            if row != B_orig[i]:
                return False, f"pair_{i}"
        return True, "EXACT"


def check_ast_zero_float():
    tree = ast.parse(pathlib.Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "ChrysopoeiaKernels")
    return sum(
        1 for node in ast.walk(cls)
        if (isinstance(node, ast.Constant) and isinstance(node.value, float))
        or (isinstance(node, ast.Name) and node.id == "float")
    )


def build_embedded_quad(rng, n, r_pairs, sparse=False):
    B = [0] * n
    c0 = rng.randrange(2)
    lin = rng.randrange(1 << n)
    if sparse:
        used = set()
        for _ in range(r_pairs):
            i = rng.randrange(n)
            j = rng.randrange(n)
            while j == i or (min(i, j), max(i, j)) in used:
                i = rng.randrange(n); j = rng.randrange(n)
            used.add((min(i, j), max(i, j)))
            B[i] |= 1 << j
            B[j] |= 1 << i
    else:
        for _ in range(r_pairs):
            p = rng.randrange(1, 1 << n)
            q = rng.randrange(1, 1 << n)
            for i in range(n):
                if (p >> i) & 1: B[i] ^= q
                if (q >> i) & 1: B[i] ^= p
    # Clear diagonal just in case (alternating form over GF(2))
    for i in range(n):
        B[i] &= ~(1 << i)
    return c0, lin, B


def main():
    zf = check_ast_zero_float()
    assert zf == 0
    rng = random.Random(20261224)
    total = 0
    coeff_fail = 0
    and_mismatch = 0
    pt_fail = 0
    by_dim = {}

    for n in (8, 12, 16, 24, 32, 64):
        ok_n = 0
        trials = 24
        for t in range(trials):
            if t < 4:
                # Pure linear / affine
                c0, lin, B = rng.randrange(2), rng.randrange(1 << n), [0] * n
            elif t < 10:
                # Sparse quadratic
                c0, lin, B = build_embedded_quad(rng, n, max(1, min(4, n // 4)), sparse=True)
            elif t < 18:
                # Low-rank embedded dense quadratic
                c0, lin, B = build_embedded_quad(rng, n, max(1, min(4, n // 2)), sparse=False)
            else:
                # Full/high-rank quadratic
                c0, lin, B = build_embedded_quad(rng, n, n // 2, sparse=False)
            rk_b = ChrysopoeiaKernels.gf2_rank(B, n)
            assert rk_b % 2 == 0, f"Alternating form must have even rank, got {rk_b}"
            cf0, lres, pairs = ChrysopoeiaKernels.symplectic_factor(c0, lin, B, n)
            if len(pairs) * 2 != rk_b:
                and_mismatch += 1
            ok_c, _ = ChrysopoeiaKernels.certify_coeff_equiv(c0, lin, B, cf0, lres, pairs, n)
            if not ok_c:
                coeff_fail += 1
            # Spot-check 64 random input evaluations
            for _ in range(64):
                x = rng.randrange(1 << n)
                # Direct row-mask quadratic eval
                acc = c0 ^ ((lin & x).bit_count() & 1)
                for i in range(n):
                    if (x >> i) & 1:
                        # upper triangle only (j > i)
                        acc ^= ((B[i] >> (i + 1)) & (x >> (i + 1))).bit_count() & 1
                yf = ChrysopoeiaKernels.eval_factored(cf0, lres, pairs, x)
                if acc != yf:
                    pt_fail += 1
            total += 1
            ok_n += 1
        by_dim[f"n{n}"] = {"trials": trials, "ok": ok_n}

    assert coeff_fail == 0 and and_mismatch == 0 and pt_fail == 0
    out_p = pathlib.Path(r"C:\orraea-odin-target\pantheon\runs\alkahest-chrysopoeia-a002\python_verify.json")
    out_p.write_text(json.dumps({
        "ast_zero_float_hits": zf,
        "total_instances": total,
        "coeff_equiv_failures": coeff_fail,
        "and_count_rank_half_mismatches": and_mismatch,
        "point_eval_mismatches": pt_fail,
        "by_dim": by_dim,
    }, indent=2, sort_keys=True), encoding="utf-8")
    print(f"CHRYSOPOEIA_PY_VERIFY_OK total={total} coeff_fail={coeff_fail} and_mm={and_mismatch} pt_fail={pt_fail} zero_float={zf}")


if __name__ == "__main__":
    main()
