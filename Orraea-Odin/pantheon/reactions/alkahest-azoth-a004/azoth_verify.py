#!/usr/bin/env python3
"""
PANTHEON-ALKAHEST-a004 · AZOTH · Python Mathematical Crucible (Cubic Boolean Catalysis)
Scientist: Luz | Engineer: Maeris | Authority: proposed | Qualification: HOLD
Zero-float integer kernels inside AzothKernels (verified by AST watchdog).

Exact decomposition: f = f0 ^ x_i * D_i(f), where D_i(f) has degree <= 2.
Applies exact inherited symplectic factorization to every quadratic derivative D_i(f),
preserving constant, affine, and quadratic residuals identically (Boolean idempotence x^2 = x).
"""
import ast, csv, itertools, json, pathlib, random


class AzothKernels:
    """Strictly zero-float integer kernels for exact cubic decomposition & symplectic factoring."""

    @staticmethod
    def norm3(i, j, k):
        a, b, c = sorted((i, j, k))
        return (a, b, c)

    @staticmethod
    def toggle_cubic(c3, i, j, k):
        t = AzothKernels.norm3(i, j, k)
        if t in c3:
            c3.remove(t)
        else:
            c3.add(t)

    @staticmethod
    def toggle_quad(B, i, j):
        B[i] ^= 1 << j
        B[j] ^= 1 << i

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
            tmp = p | q
            while tmp:
                lsb = tmp & -tmp
                idx = lsb.bit_length() - 1
                tmp ^= lsb
                if (p >> idx) & 1:
                    B[idx] ^= q
                if (q >> idx) & 1:
                    B[idx] ^= p
            pairs.append((p, q))
        lin_res = lin_mask
        for p, q in pairs:
            lin_res ^= (p & q)
        return c0, lin_res, pairs

    @staticmethod
    def eval_anf_cubic(c0, lin, B, c3, n, x):
        acc = c0 ^ ((lin & x).bit_count() & 1)
        for i in range(n):
            if (x >> i) & 1:
                acc ^= ((B[i] >> (i + 1)) & (x >> (i + 1))).bit_count() & 1
        for i, j, k in c3:
            if ((x >> i) & 1) and ((x >> j) & 1) and ((x >> k) & 1):
                acc ^= 1
        return acc

    @staticmethod
    def slice_derivative(c3, pivot):
        """
        Split c3 into (f0_c3, D_B, active_set) such that:
          sum(c3) == sum(f0_c3) ^ x_pivot * sum_{i<j: D_B[i,j]=1} x_i x_j
        """
        f0 = set()
        D_pairs = []
        for i, j, k in c3:
            if i == pivot:
                D_pairs.append((j, k))
            elif j == pivot:
                D_pairs.append((i, k))
            elif k == pivot:
                D_pairs.append((i, j))
            else:
                f0.add((i, j, k))
        return f0, D_pairs

    @staticmethod
    def decompose_cubic(c0, lin, B, c3, n, mode="greedy", beam_w=2):
        """
        Exact coordinate decomposition: f = f_quad_res ^ XOR_s (x_{p_s} * Q_s(x)).
        Returns (slices, total_and_gates, unique_quad_pairs, residual_B, residual_lin, residual_c0).
        Modes: 'fixed', 'greedy', 'beam'.
        """
        rem = set(c3)
        slices = []
        seen_pq = set()
        total_and = 0

        def pair_list_to_B(dpairs):
            Db = [0] * n
            for a, b in dpairs:
                Db[a] ^= 1 << b
                Db[b] ^= 1 << a
            return Db

        def active_vars(s):
            vs = set()
            for a, b, c in s:
                vs.add(a); vs.add(b); vs.add(c)
            return sorted(vs)

        if mode == "fixed":
            while rem:
                piv = active_vars(rem)[0]
                f0, dp = AzothKernels.slice_derivative(rem, piv)
                Db = pair_list_to_B(dp)
                _, l_res_sl, pqs = AzothKernels.symplectic_factor(0, 0, Db, n)
                # 1 AND per factor pair + 1 AND to multiply by x_piv
                for p, q in pqs:
                    seen_pq.add((p, q) if p <= q else (q, p))
                total_and += len(pqs) + len(pqs)
                slices.append((piv, l_res_sl, pqs, dp))
                rem = f0
        elif mode == "greedy":
            while rem:
                avs = active_vars(rem)
                best = None
                for piv in avs:
                    f0, dp = AzothKernels.slice_derivative(rem, piv)
                    Db = pair_list_to_B(dp)
                    rk = AzothKernels.gf2_rank(Db, n)
                    # Score: minimize derivative rank, tie-break by largest monomial reduction (smallest |f0|)
                    sc = (rk, len(f0), piv)
                    if best is None or sc < best[0]:
                        best = (sc, piv, f0, dp, Db)
                _, piv, f0, dp, Db = best
                _, l_res_sl, pqs = AzothKernels.symplectic_factor(0, 0, Db, n)
                for p, q in pqs:
                    seen_pq.add((p, q) if p <= q else (q, p))
                total_and += (len(pqs) << 1)
                slices.append((piv, l_res_sl, pqs, dp))
                rem = f0
        else:  # beam lookahead
            states = [(0, rem, [])]
            while True:
                if all(len(st[1]) == 0 for st in states):
                    break
                nxt = []
                for cost, cur_rem, cur_sl in states:
                    if not cur_rem:
                        nxt.append((cost, cur_rem, cur_sl))
                        continue
                    avs = active_vars(cur_rem)
                    # Evaluate top candidates by derivative rank
                    cands = []
                    for piv in avs:
                        f0, dp = AzothKernels.slice_derivative(cur_rem, piv)
                        Db = pair_list_to_B(dp)
                        rk = AzothKernels.gf2_rank(Db, n)
                        cands.append((rk, len(f0), piv, f0, dp, Db))
                    cands.sort()
                    for rk, _, piv, f0, dp, Db in cands[:beam_w]:
                        _, l_res_sl, pqs = AzothKernels.symplectic_factor(0, 0, Db, n)
                        nc = cost + (len(pqs) << 1)
                        nxt.append((nc, f0, cur_sl + [(piv, l_res_sl, pqs, dp)]))
                nxt.sort(key=lambda t: (t[0], len(t[1])))
                states = nxt[:beam_w]
            best_cost, _, slices = states[0]
            total_and = best_cost
            for _, _, pqs, _ in slices:
                for p, q in pqs:
                    seen_pq.add((p, q) if p <= q else (q, p))

        # Exact symplectic factorization of lower-degree quadratic residual
        r_c0, r_lin, r_pqs = AzothKernels.symplectic_factor(c0, lin, B, n)
        total_and += len(r_pqs)
        for p, q in r_pqs:
            seen_pq.add((p, q) if p <= q else (q, p))
        return {
            "slices": slices,
            "res_c0": r_c0,
            "res_lin": r_lin,
            "res_pqs": r_pqs,
            "total_and_gates": total_and,
            "unique_shared_pq": len(seen_pq),
        }

    @staticmethod
    def eval_decomposed(dec, x):
        acc = dec["res_c0"] ^ ((dec["res_lin"] & x).bit_count() & 1)
        for p, q in dec["res_pqs"]:
            if ((p & x).bit_count() & 1) and ((q & x).bit_count() & 1):
                acc ^= 1
        for piv, l_res_sl, pqs, _ in dec["slices"]:
            if (x >> piv) & 1:
                sub = (l_res_sl & x).bit_count() & 1
                for p, q in pqs:
                    if ((p & x).bit_count() & 1) and ((q & x).bit_count() & 1):
                        sub ^= 1
                acc ^= sub
        return acc

    @staticmethod
    def blackbox_cubic_queries(n):
        return 1 + n + (n * (n - 1)) // 2 + (n * (n - 1) * (n - 2)) // 6


def check_ast_zero_float():
    tree = ast.parse(pathlib.Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "AzothKernels")
    return sum(
        1 for node in ast.walk(cls)
        if (isinstance(node, ast.Constant) and isinstance(node.value, float))
        or (isinstance(node, ast.Name) and node.id == "float")
    )


def build_cubic_family(rng, n, family):
    c0 = rng.randrange(2)
    lin = rng.randrange(1 << min(n, 64)) if n <= 64 else (rng.randrange(1 << n))
    B = [0] * n
    c3 = set()
    if family == "sparse_cubic":
        for _ in range(min(8, n)):
            i, j, k = rng.sample(range(n), 3)
            AzothKernels.toggle_cubic(c3, i, j, k)
    elif family == "dense_cubic":
        cnt = min(48, (n * (n - 1) * (n - 2)) // 12)
        for _ in range(cnt):
            i, j, k = rng.sample(range(n), 3)
            AzothKernels.toggle_cubic(c3, i, j, k)
    elif family == "prod3_linear":
        # Product of 3 linear forms expanded with Boolean idempotence (x^2 = x)!
        # Keep supports small so cubic count stays tractable for multi-dim sweep.
        k_sup = min(n, 6)
        l1 = rng.sample(range(n), rng.randint(2, min(4, k_sup)))
        l2 = rng.sample(range(n), rng.randint(2, min(4, k_sup)))
        l3 = rng.sample(range(n), rng.randint(2, min(4, k_sup)))
        for a in l1:
            for b in l2:
                for c in l3:
                    s = sorted(set((a, b, c)))
                    if len(s) == 3:
                        AzothKernels.toggle_cubic(c3, s[0], s[1], s[2])
                    elif len(s) == 2:
                        AzothKernels.toggle_quad(B, s[0], s[1])
                    else:
                        lin ^= 1 << s[0]
    elif family == "lin_x_quad":
        # Single linear variable x_0 times a quadratic on 1..min(n-1, 8)
        piv = rng.randrange(n)
        pool = [i for i in range(n) if i != piv]
        m = min(6, len(pool))
        sub = rng.sample(pool, m)
        for _ in range(min(8, m * (m - 1) // 2)):
            a, b = rng.sample(sub, 2)
            AzothKernels.toggle_cubic(c3, piv, a, b)
    elif family == "shared_quad":
        # Shared quadratic subexpression x_0*x_1 ^ x_2*x_3 multiplied by 4 different linear vars!
        pool = rng.sample(range(n), min(8, n))
        for p_v in pool[4:]:
            AzothKernels.toggle_cubic(c3, p_v, pool[0], pool[1])
            AzothKernels.toggle_cubic(c3, p_v, pool[2], pool[3])
    elif family == "mixed_all":
        for _ in range(6):
            a, b = rng.sample(range(n), 2)
            AzothKernels.toggle_quad(B, a, b)
        for _ in range(8):
            a, b, c = rng.sample(range(n), 3)
            AzothKernels.toggle_cubic(c3, a, b, c)
    return c0, lin, B, c3


def main():
    zf = check_ast_zero_float()
    assert zf == 0
    rng = random.Random(20261224)

    dims = [8, 12, 16, 24, 32, 64, 128, 256]
    families = ["sparse_cubic", "dense_cubic", "prod3_linear", "lin_x_quad", "shared_quad", "mixed_all"]
    pt_viols = 0
    tot_cases = 0
    rank_rows = []
    shared_rows = []
    regret_rows = []

    for n in dims:
        for fam in families:
            c0, lin, B, c3 = build_cubic_family(rng, n, fam)
            d_fix = AzothKernels.decompose_cubic(c0, lin, B, c3, n, mode="fixed")
            d_grd = AzothKernels.decompose_cubic(c0, lin, B, c3, n, mode="greedy")
            d_bm  = AzothKernels.decompose_cubic(c0, lin, B, c3, n, mode="beam", beam_w=2)

            # Verify exhaustive truth table at n=8, 32 random points at larger n
            if n == 8:
                for x in range(256):
                    yt = AzothKernels.eval_anf_cubic(c0, lin, B, c3, n, x)
                    if AzothKernels.eval_decomposed(d_fix, x) != yt: pt_viols += 1
                    if AzothKernels.eval_decomposed(d_grd, x) != yt: pt_viols += 1
                    if AzothKernels.eval_decomposed(d_bm, x)  != yt: pt_viols += 1
            else:
                for _ in range(32):
                    x = rng.randrange(1 << n)
                    yt = AzothKernels.eval_anf_cubic(c0, lin, B, c3, n, x)
                    if AzothKernels.eval_decomposed(d_fix, x) != yt: pt_viols += 1
                    if AzothKernels.eval_decomposed(d_grd, x) != yt: pt_viols += 1
                    if AzothKernels.eval_decomposed(d_bm, x)  != yt: pt_viols += 1

            tot_cases += 1
            rank_rows.append({
                "n": n, "family": fam, "orig_cubic_terms": len(c3),
                "slices_fixed": len(d_fix["slices"]), "slices_greedy": len(d_grd["slices"]),
                "slices_beam": len(d_bm["slices"]),
                "and_fixed": d_fix["total_and_gates"], "and_greedy": d_grd["total_and_gates"],
                "and_beam": d_bm["total_and_gates"],
                "bb_queries_deg3": AzothKernels.blackbox_cubic_queries(n),
            })
            shared_rows.append({
                "n": n, "family": fam, "orig_cubic_terms": len(c3),
                "and_greedy_total": d_grd["total_and_gates"],
                "unique_shared_pq": d_grd["unique_shared_pq"],
                "reuse_saved_pq": max(0, sum(len(s[2]) for s in d_grd["slices"]) + len(d_grd["res_pqs"]) - d_grd["unique_shared_pq"]),
            })

    # Restricted-optimum pivot ordering sweep at n=6 (exhaustive permutations of active vars <= 6)
    for t in range(8):
        c0, lin, B, c3 = build_cubic_family(rng, 6, "mixed_all" if t < 4 else "shared_quad")
        avs = sorted({v for tri in c3 for v in tri})
        d_grd = AzothKernels.decompose_cubic(c0, lin, B, c3, 6, mode="greedy")
        d_bm  = AzothKernels.decompose_cubic(c0, lin, B, c3, 6, mode="beam", beam_w=2)
        best_opt = d_grd["total_and_gates"]
        # Exhaustive fixed-order permutations (capped at 720 for 6 vars)
        for perm in itertools.permutations(avs):
            rem = set(c3)
            and_c = 0
            for piv in perm:
                if not rem: break
                f0, dp = AzothKernels.slice_derivative(rem, piv)
                if not dp: continue
                Db = [0] * 6
                for a, b in dp: Db[a] ^= 1 << b; Db[b] ^= 1 << a
                _, _, pqs = AzothKernels.symplectic_factor(0, 0, Db, 6)
                and_c += (len(pqs) << 1)
                rem = f0
            _, _, r_pqs = AzothKernels.symplectic_factor(c0, lin, B, 6)
            and_c += len(r_pqs)
            if and_c < best_opt:
                best_opt = and_c
        regret_rows.append({
            "fixture": t, "n": 6, "cubic_terms": len(c3),
            "restricted_opt_and": best_opt,
            "greedy_and": d_grd["total_and_gates"],
            "beam2_and": d_bm["total_and_gates"],
            "greedy_regret": d_grd["total_and_gates"] - best_opt,
            "beam2_regret": d_bm["total_and_gates"] - best_opt,
        })

    assert pt_viols == 0
    out_dir = pathlib.Path(r"C:\orraea-odin-target\pantheon\runs\alkahest-azoth-a004")
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "PYTHON-VERIFICATION.json").write_text(json.dumps({
        "campaign": "pantheon-alkahest-a004-azoth",
        "authority": "proposed", "qualification": "HOLD", "review_kind": "ai_only_self_audit",
        "ast_zero_float_hits": zf,
        "dims": dims, "families": families,
        "total_cases": tot_cases, "point_eval_violations": pt_viols,
        "restricted_opt_fixtures": len(regret_rows),
        "max_greedy_regret": max(r["greedy_regret"] for r in regret_rows),
        "max_beam2_regret": max(r["beam2_regret"] for r in regret_rows),
    }, indent=2, sort_keys=True), encoding="utf-8")

    for fn, rows in [
        ("DERIVATIVE-RANK-LEDGER.csv", rank_rows),
        ("SHARED-FACTOR-LEDGER.csv", shared_rows),
        ("PIVOT-REGRET.csv", regret_rows),
    ]:
        with (out_dir / fn).open("w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
            w.writeheader()
            w.writerows(rows)

    print(f"AZOTH_PY_OK cases={tot_cases} dims={dims} pt_viols={pt_viols} zero_float={zf} max_greedy_regret={max(r['greedy_regret'] for r in regret_rows)} max_beam2_regret={max(r['beam2_regret'] for r in regret_rows)}")


if __name__ == "__main__":
    main()
