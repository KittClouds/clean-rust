#!/usr/bin/env python3
"""
PANTHEON-ALKAHEST-a003 · MERCURIUS · Python Mathematical Crucible
Zero-float integer verification of incremental symplectic maintenance over GF(2):
  - Dimensions: 8, 12, 16, 24, 32, 64, 128, 256
  - Rank law: |rank(B_new) - rank(B_old)| in {0, 2} for EVERY single toggle!
  - Crystallization law: consolidated factor count == rank(B)/2 exact!
  - Exactness: coefficient equivalence + affine residual verified on EVERY committed state!
  - Exhaustive 2^8 = 256 truth-table check at n=8!
"""
import ast, json, pathlib, random


class MercuriusKernels:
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
    def symplectic_crystallize(c0, lin_mask, B_orig, n):
        """Exact active-row symplectic factorization + mandatory affine residual correction."""
        B = list(B_orig)
        pairs = []
        active = [i for i in range(n) if B[i] != 0]
        while True:
            u = -1
            for i in active:
                if B[i] != 0:
                    u = i
                    break
            if u == -1:
                break
            v = (B[u] & -B[u]).bit_length() - 1
            p = B[u]
            q = B[v]
            # Eliminate rank-2 alternating form p q^T + q p^T
            pm = p | q
            tmp = pm
            while tmp:
                lsb = tmp & -tmp
                i = lsb.bit_length() - 1
                tmp ^= lsb
                if (p >> i) & 1:
                    B[i] ^= q
                if (q >> i) & 1:
                    B[i] ^= p
            pairs.append((p, q))
        lin_res = lin_mask
        for p, q in pairs:
            lin_res ^= (p & q)
        return c0, lin_res, pairs

    @staticmethod
    def eval_direct(c0, lin_mask, B, n, x):
        acc = c0 ^ ((lin_mask & x).bit_count() & 1)
        tmp = x
        while tmp:
            lsb = tmp & -tmp
            i = lsb.bit_length() - 1
            tmp ^= lsb
            acc ^= ((B[i] >> (i + 1)) & (x >> (i + 1))).bit_count() & 1
        return acc

    @staticmethod
    def eval_factored(c0, lin_res, pairs, x):
        acc = c0 ^ ((lin_res & x).bit_count() & 1)
        for p, q in pairs:
            if ((p & x).bit_count() & 1) and ((q & x).bit_count() & 1):
                acc ^= 1
        return acc

    @staticmethod
    def certify_coeff(c0_o, lin_o, B_o, c0_f, lin_f, pairs, n):
        if c0_f != c0_o:
            return False
        lchk = lin_f
        for p, q in pairs:
            lchk ^= (p & q)
        if lchk != lin_o:
            return False
        for i in range(n):
            row = 0
            for p, q in pairs:
                if (p >> i) & 1: row ^= q
                if (q >> i) & 1: row ^= p
            if row != B_o[i]:
                return False
        return True


def check_ast_zero_float():
    tree = ast.parse(pathlib.Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "MercuriusKernels")
    return sum(
        1 for node in ast.walk(cls)
        if (isinstance(node, ast.Constant) and isinstance(node.value, float))
        or (isinstance(node, ast.Name) and node.id == "float")
    )


def main():
    zf = check_ast_zero_float()
    assert zf == 0
    rng = random.Random(20261225)
    dims = [8, 12, 16, 24, 32, 64, 128, 256]

    rank_bound_viols = 0
    even_rank_viols = 0
    crystal_viols = 0
    coeff_viols = 0
    point_viols = 0
    total_states_checked = 0
    by_dim = {}

    for n in dims:
        c0 = 0
        lin = 0
        B = [0] * n
        prev_rk = 0
        n_muts = 40 if n <= 64 else 24
        ok_n = 0
        for m in range(n_muts):
            kind = m % 4
            if kind == 0:
                c0 ^= 1  # constant toggle
            elif kind == 1:
                lin ^= 1 << rng.randrange(n)  # affine-only toggle
            else:
                u = rng.randrange(n)
                v = rng.randrange(n)
                while v == u:
                    v = rng.randrange(n)
                B[u] ^= 1 << v
                B[v] ^= 1 << u

            rk = MercuriusKernels.gf2_rank(B, n)
            if (rk & 1) != 0:
                even_rank_viols += 1
            if abs(rk - prev_rk) > 2:
                rank_bound_viols += 1
            prev_rk = rk

            cf0, lres, pairs = MercuriusKernels.symplectic_crystallize(c0, lin, B, n)
            if (len(pairs) << 1) != rk:
                crystal_viols += 1
            if not MercuriusKernels.certify_coeff(c0, lin, B, cf0, lres, pairs, n):
                coeff_viols += 1

            # Exhaustive truth table at n=8; random 32 pts at larger n
            if n == 8:
                for x in range(256):
                    if MercuriusKernels.eval_direct(c0, lin, B, n, x) != MercuriusKernels.eval_factored(cf0, lres, pairs, x):
                        point_viols += 1
            else:
                for _ in range(32):
                    x = rng.randrange(1 << n)
                    if MercuriusKernels.eval_direct(c0, lin, B, n, x) != MercuriusKernels.eval_factored(cf0, lres, pairs, x):
                        point_viols += 1
            total_states_checked += 1
            ok_n += 1
        by_dim[f"n{n}"] = {"mutations": n_muts, "states_verified": ok_n, "final_rank": prev_rk}

    assert rank_bound_viols == 0 and even_rank_viols == 0 and crystal_viols == 0
    assert coeff_viols == 0 and point_viols == 0

    out_p = pathlib.Path(r"C:\orraea-odin-target\pantheon\runs\alkahest-mercurius-a003\PYTHON-VERIFICATION.json")
    out_p.write_text(json.dumps({
        "campaign": "pantheon-alkahest-a003-mercurius",
        "authority": "proposed", "qualification": "HOLD", "review_kind": "ai_only_self_audit",
        "ast_zero_float_hits": zf,
        "dims_swept": dims,
        "total_committed_states_verified": total_states_checked,
        "rank_bound_violations": rank_bound_viols,
        "even_rank_violations": even_rank_viols,
        "crystallization_violations": crystal_viols,
        "coeff_equiv_violations": coeff_viols,
        "point_eval_violations": point_viols,
        "by_dim": by_dim,
    }, indent=2, sort_keys=True), encoding="utf-8")
    print(f"MERCURIUS_PY_OK states={total_states_checked} dims={dims} rank_v=0 even_v=0 crys_v=0 coeff_v=0 pt_v=0 zero_float={zf}")


if __name__ == "__main__":
    main()
