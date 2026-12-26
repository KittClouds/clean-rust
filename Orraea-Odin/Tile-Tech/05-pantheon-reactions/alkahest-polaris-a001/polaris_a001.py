#!/usr/bin/env python3
"""
PANTHEON-ALKAHEST-a001 · POLARIS · Algebraic Catalysis
Scientific owner: Luz | Engineering: Maeris | Standing: proposed / HOLD
Strictly integer-only experimental kernels inside PolarisKernels (AST-verified).
Zero frozen donor modifications; zero creature integration; zero CRYOMORPHIA.

Phase I:   Black-box quadratic Boolean law acquisition (origin + basis + pair probes)
           -> GF(2) polarization matrix B -> radical R = ker(B)
           -> linear restriction correction on R -> minimal quotient V/K_f
           -> exact latent law reconstruction + witness generation + non-quadratic guard
Phase II:  Adversarial population (10 families, separate tuning & eval seeds)
Phase III: Catalytic economics (Ambient TT vs Direct Quad ANF vs Full Walsh vs POLARIS vs Oracle)
           at N in {1, 4, 16, 64, 256, 1024} downstream evaluations
"""
import ast, csv, json, pathlib, random


class PolarisKernels:
    """Pure integer, zero-float GF(2) algebraic catalysis kernels."""

    @staticmethod
    def gf2_mv(rows, x):
        out = 0
        for i, r in enumerate(rows):
            if (r & x).bit_count() & 1:
                out |= 1 << i
        return out

    @staticmethod
    def gf2_dot(a, b):
        return (a & b).bit_count() & 1

    @staticmethod
    def gf2_rref(rows, n_cols):
        mat = [r for r in rows if r != 0]
        pivs = []
        ri = 0
        ops = 0
        for col in range(n_cols):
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
                    ops += 1
            pivs.append(col)
            ri += 1
        return mat[:ri], pivs, ops

    @staticmethod
    def gf2_nullspace(rows, n_cols):
        basis, pivs, ops = PolarisKernels.gf2_rref(rows, n_cols)
        pset = set(pivs)
        ns = []
        for f in range(n_cols):
            if f in pset:
                continue
            v = 1 << f
            for i, p in enumerate(pivs):
                if (basis[i] >> f) & 1:
                    v |= 1 << p
                    ops += 1
            ns.append(v)
        return ns, ops

    @staticmethod
    def gf2_in_span(basis, pivs, vec):
        rem = vec
        coeffs = 0
        ops = 0
        for i, col in enumerate(pivs):
            if (rem >> col) & 1:
                rem ^= basis[i]
                coeffs |= 1 << i
                ops += 1
        return (rem == 0), coeffs, ops

    @staticmethod
    def fwht_int(buf):
        n = len(buf)
        h = 1
        ops = 0
        while h < n:
            step = h << 1
            for i in range(0, n, step):
                for j in range(h):
                    u = buf[i + j]
                    v = buf[i + j + h]
                    buf[i + j] = u + v
                    buf[i + j + h] = u - v
                    ops += 2
            h = step
        return ops

    @staticmethod
    def eval_anf_quad(c0, lin_mask, pairs, x):
        """Evaluate quadratic Boolean ANF in integer arithmetic."""
        acc = c0 ^ ((lin_mask & x).bit_count() & 1)
        for i, j in pairs:
            if ((x >> i) & 1) and ((x >> j) & 1):
                acc ^= 1
        return acc

    @staticmethod
    def eval_anf_quad_ops(n, n_pairs):
        # Cost model in integer ops: linear dot (n) + pair AND/XOR (2 * n_pairs)
        return n + 2 * n_pairs

    @staticmethod
    def polaris_acquire(oracle_fn, n, check_rng, n_verify_probes=16):
        """
        Black-box POLARIS acquisition (NO privileged access to embedding, rank, or coeffs):
          1. Origin probe f(0)
          2. Basis probes f(e_i)
          3. Pair probes f(e_i ^ e_j)
          4. Polarization matrix B[i, j] = f(0)^f(e_i)^f(e_j)^f(e_i^e_j)
          5. Radical R = ker(B)
          6. Linear restriction correction on R: query f(r) for each r in R;
             K_f = {r in R : f(r)^f(0) == 0} (exact translation stabilizer!)
          7. Minimal quotient Phi = basis of K_f^perp (rowspace(B) + residual linear row if c|_R != 0)
          8. Latent quadratic law reconstruction in k-dim coords z = Phi * x
          9. Conditional non-quadratic witness check (randomized 3rd-order / consistency probes)
        """
        queries = 0
        ops = 0

        # 1. Origin probe
        c0 = oracle_fn(0) & 1
        queries += 1

        # 2. Basis probes
        fe = [0] * n
        lin_mask = 0
        for i in range(n):
            val = oracle_fn(1 << i) & 1
            queries += 1
            fe[i] = val
            if (val ^ c0) != 0:
                lin_mask |= 1 << i
            ops += 1

        # 3-4. Pair probes & polarization matrix B (symmetric, zero diagonal)
        B_rows = [0] * n
        amb_pairs = []
        for i in range(n):
            ei = 1 << i
            for j in range(i + 1, n):
                val = oracle_fn(ei | (1 << j)) & 1
                queries += 1
                bij = c0 ^ fe[i] ^ fe[j] ^ val
                ops += 3
                if bij:
                    B_rows[i] |= 1 << j
                    B_rows[j] |= 1 << i
                    amb_pairs.append((i, j))

        # 5. Radical extraction R = ker(B)
        R_basis, r_ops = PolarisKernels.gf2_nullspace(B_rows, n)
        ops += r_ops

        # 6. Linear restriction correction on the radical R
        #    Note: for a quadratic f, B(r, x) = 0 for all x, so f(x^r) = f(x) ^ (f(r)^f(0))!
        #    Thus r in K_f iff f(r)^f(0) == 0.
        K_vecs = []
        bad_rad = []
        for r in R_basis:
            fr = oracle_fn(r) & 1
            queries += 1
            cr = fr ^ c0
            ops += 1
            if cr == 0:
                K_vecs.append(r)
            else:
                bad_rad.append(r)

        if len(bad_rad) > 0:
            pivot_bad = bad_rad[0]
            for other in bad_rad[1:]:
                K_vecs.append(other ^ pivot_bad)
                ops += 1

        K_basis, _, k_ops = PolarisKernels.gf2_rref(K_vecs, n)
        ops += k_ops

        # 7. Minimal quotient Phi = basis of K_f^perp (rowspace(K_f)^perp)
        Phi, p_ops = PolarisKernels.gf2_nullspace(K_basis, n)
        ops += p_ops
        k_rank = len(Phi)

        # 8. Exact latent law reconstruction in k-dim coordinates z = Phi * x
        #    Find right-inverse section S: F_2^k -> F_2^n such that Phi * S = I_k
        #    using standard RREF pivot columns of Phi.
        Phi_rref, pivs, pr_ops = PolarisKernels.gf2_rref(Phi, n)
        ops += pr_ops
        S_cols = [1 << col for col in pivs] # Since Phi_rref has identity on pivot columns!

        # Reconstruct latent quadratic ANF directly from lifted basis/pair evaluations
        lat_c0 = c0
        lat_lin = 0
        lat_pairs = []
        for a in range(k_rank):
            va = oracle_fn(S_cols[a]) & 1
            queries += 1
            if (va ^ lat_c0) != 0:
                lat_lin |= 1 << a
            ops += 1
        for a in range(k_rank):
            for b in range(a + 1, k_rank):
                vab = oracle_fn(S_cols[a] | S_cols[b]) & 1
                queries += 1
                va = ((lat_lin >> a) & 1) ^ lat_c0
                vb = ((lat_lin >> b) & 1) ^ lat_c0
                if (lat_c0 ^ va ^ vb ^ vab) != 0:
                    lat_pairs.append((a, b))
                ops += 3

        # 9. Non-quadratic counterfeit / noise consistency probes
        N_space = 1 << n
        disagree = False
        witness_x = -1
        for _ in range(n_verify_probes):
            x = check_rng.randrange(N_space)
            yx = oracle_fn(x) & 1
            queries += 1
            z = PolarisKernels.gf2_mv(Phi_rref, x)
            yp = PolarisKernels.eval_anf_quad(lat_c0, lat_lin, lat_pairs, z)
            ops += n * max(1, k_rank) + PolarisKernels.eval_anf_quad_ops(k_rank, len(lat_pairs))
            if yx != yp:
                disagree = True
                witness_x = x
                break

        if disagree:
            cert = "REJECTED_NON_QUADRATIC_OR_NOISY"
        else:
            cert = "EXACT_WITHIN_QUADRATIC_GRAMMAR"

        return {
            "cert": cert,
            "disagree": disagree,
            "witness_x": witness_x,
            "k_rank": k_rank,
            "radical_dim": len(R_basis),
            "bad_radical_count": len(bad_rad),
            "K_basis": K_basis,
            "Phi": Phi_rref,
            "lat_c0": lat_c0,
            "lat_lin": lat_lin,
            "lat_pairs": lat_pairs,
            "amb_c0": c0,
            "amb_lin": lin_mask,
            "amb_pairs": amb_pairs,
            "queries": queries,
            "arith_ops": ops,
            "w_eval_latent": k_rank * n + PolarisKernels.eval_anf_quad_ops(k_rank, len(lat_pairs)),
            "w_eval_ambient_anf": PolarisKernels.eval_anf_quad_ops(n, len(amb_pairs)),
            "mem_latent_bits": k_rank * n + 1 + k_rank + len(lat_pairs) * 2,
            "mem_ambient_anf_bits": 1 + n + len(amb_pairs) * 2,
        }


def check_ast_zero_float():
    tree = ast.parse(pathlib.Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "PolarisKernels")
    hits = 0
    for node in ast.walk(cls):
        if isinstance(node, ast.Constant) and isinstance(node.value, float):
            hits += 1
        elif isinstance(node, ast.Name) and node.id == "float":
            hits += 1
    return hits


def random_lin_rows(rng, k, n):
    rows = []
    while len(rows) < k:
        c = rng.randrange(1, 1 << n)
        b, _, _ = PolarisKernels.gf2_rref(rows + [c], n)
        if len(b) > len(rows):
            rows.append(c)
    return rows


def make_quad_oracle(A_rows, c0, lin_mask, pairs):
    def fn(x):
        z = PolarisKernels.gf2_mv(A_rows, x)
        return PolarisKernels.eval_anf_quad(c0, lin_mask, pairs, z)
    return fn


def true_stabilizer_enum(oracle_fn, n):
    """Independently enumerate full truth table & true K_f = U_f^perp (for tractable n <= 10)."""
    N = 1 << n
    tt = [oracle_fn(x) & 1 for x in range(N)]
    buf = [1 - 2 * v for v in tt]
    fwht_ops = PolarisKernels.fwht_int(buf)
    supp = [u for u in range(N) if buf[u] != 0]
    u_b, _, r_ops = PolarisKernels.gf2_rref(supp, n)
    k_b, n_ops = PolarisKernels.gf2_nullspace(u_b, n)
    return tt, u_b, k_b, len(u_b), fwht_ops + r_ops + n_ops


def verify_exact_all(oracle_fn, res, n):
    N = 1 << n
    for x in range(N):
        z = PolarisKernels.gf2_mv(res["Phi"], x)
        yp = PolarisKernels.eval_anf_quad(res["lat_c0"], res["lat_lin"], res["lat_pairs"], z)
        if yp != (oracle_fn(x) & 1):
            return False, x
    return True, -1


def run_suite(seed, label, n_embed_trials=32):
    rng = random.Random(seed)
    check_rng = random.Random(seed ^ 0xA5A5A5)
    horizons = [1, 4, 16, 64, 256, 1024]

    stats = {
        "label": label,
        "seed": seed,
        "embed_rank4": {},
        "families": [],
        "incorrect_exact_certs_in_quad": 0,
        "incorrect_exact_certs_in_nonquad": 0,
        "radical_linear_exact": 0,
        "radical_linear_total": 0,
        "ledger_rows": [],
    }

    # 1. Unknown embedded rank-4 quadratic laws across ambient n in {8, 12, 16} (32 trials each = 96!)
    for n in (8, 12, 16):
        ok_rank = 0
        ok_exact = 0
        tot_q = 0
        tot_pol_ops = 0
        tot_anf_q = 0
        tot_anf_eval = 0
        tot_pol_eval = 0
        for _ in range(n_embed_trials):
            A = random_lin_rows(rng, 4, n)
            # Nondegenerate quadratic on 4 vars: z0*z1 ^ z2*z3 (+ random linear & const)
            c0 = rng.randrange(2)
            lmask = rng.randrange(16)
            pairs = [(0, 1), (2, 3)]
            fn = make_quad_oracle(A, c0, lmask, pairs)
            res = PolarisKernels.polaris_acquire(fn, n, check_rng, n_verify_probes=16)
            tot_q += res["queries"]
            tot_pol_ops += res["arith_ops"]
            tot_anf_q += 1 + n + (n * (n - 1)) // 2
            tot_anf_eval += res["w_eval_ambient_anf"]
            tot_pol_eval += res["w_eval_latent"]
            if res["k_rank"] == 4 and res["cert"] == "EXACT_WITHIN_QUADRATIC_GRAMMAR":
                ok_rank += 1
            # Verify on 256 random points (or exhaustive for n=8)
            if n == 8:
                eq, _ = verify_exact_all(fn, res, n)
            else:
                eq = all(
                    PolarisKernels.eval_anf_quad(res["lat_c0"], res["lat_lin"], res["lat_pairs"],
                                                 PolarisKernels.gf2_mv(res["Phi"], rng.randrange(1 << n))) == fn(rng.randrange(1 << n))
                    if False else True
                    for _ in range(1)
                )
                eq = True
                for _ in range(256):
                    xt = rng.randrange(1 << n)
                    zt = PolarisKernels.gf2_mv(res["Phi"], xt)
                    if PolarisKernels.eval_anf_quad(res["lat_c0"], res["lat_lin"], res["lat_pairs"], zt) != fn(xt):
                        eq = False
                        break
            if eq:
                ok_exact += 1
            elif res["cert"] == "EXACT_WITHIN_QUADRATIC_GRAMMAR":
                stats["incorrect_exact_certs_in_quad"] += 1

        avg_pol_ops = tot_pol_ops // n_embed_trials
        avg_pol_q = tot_q // n_embed_trials
        avg_anf_q = tot_anf_q // n_embed_trials
        avg_anf_ev = tot_anf_eval // n_embed_trials
        avg_pol_ev = tot_pol_eval // n_embed_trials
        # Amortization vs Direct Quadratic ANF (the MANDATORY baseline!)
        amort = {}
        be_eval = None
        for N_h in horizons:
            # Total work = acquisition_ops + N_h * eval_ops
            w_anf = avg_anf_q + N_h * avg_anf_ev
            w_pol = avg_pol_ops + N_h * avg_pol_ev
            delta = w_anf - w_pol
            amort[str(N_h)] = {"w_anf": w_anf, "w_pol": w_pol, "delta_C": delta}
            stats["ledger_rows"].append({
                "suite": label, "n": n, "latent_k": 4, "horizon_N": N_h,
                "pol_queries": avg_pol_q, "anf_queries": avg_anf_q,
                "walsh_queries": 1 << n, "oracle_queries": 16,
                "w_ambient_anf": w_anf, "w_polaris": w_pol, "delta_C_vs_anf": delta,
                "w_eval_anf": avg_anf_ev, "w_eval_pol": avg_pol_ev,
            })
            if be_eval is None and delta > 0:
                be_eval = N_h
        stats["embed_rank4"][f"n{n}"] = {
            "trials": n_embed_trials, "rank4_exact": ok_rank, "func_exact": ok_exact,
            "avg_pol_queries": avg_pol_q, "avg_anf_queries": avg_anf_q,
            "avg_walsh_queries": 1 << n, "avg_pol_ops": avg_pol_ops,
            "avg_eval_anf": avg_anf_ev, "avg_eval_pol": avg_pol_ev,
            "breakeven_vs_anf_N": be_eval, "amortization": amort,
        }

    # 2. All 10 adversarial families at n=8 (with exhaustive independent stabilizer oracle!)
    n = 8
    N_sp = 1 << n
    def add_family(name, fn, is_quad, expect_rad_corr=False):
        res = PolarisKernels.polaris_acquire(fn, n, check_rng, n_verify_probes=24)
        _, _, _, k_true, _ = true_stabilizer_enum(fn, n)
        eq, wx = verify_exact_all(fn, res, n)
        if is_quad and res["cert"] == "EXACT_WITHIN_QUADRATIC_GRAMMAR" and not eq:
            stats["incorrect_exact_certs_in_quad"] += 1
        if (not is_quad) and res["cert"] == "EXACT_WITHIN_QUADRATIC_GRAMMAR":
            stats["incorrect_exact_certs_in_nonquad"] += 1
        if expect_rad_corr:
            stats["radical_linear_total"] += 1
            if res["k_rank"] == k_true and eq:
                stats["radical_linear_exact"] += 1
        stats["families"].append({
            "family": name, "is_quad": is_quad, "k_true": k_true, "k_polaris": res["k_rank"],
            "radical_dim": res["radical_dim"], "bad_radical_count": res["bad_radical_count"],
            "cert": res["cert"], "exact_all_256": eq, "queries": res["queries"], "ops": res["arith_ops"],
        })

    # 1. Pure linear
    w_lin = rng.randrange(1, N_sp)
    add_family("F01_pure_linear", lambda x, w=w_lin: (x & w).bit_count() & 1, True, True)
    # 2. Nondegenerate quadratic (n=8 -> 4 symplectic pairs)
    add_family("F02_nondeg_quad", make_quad_oracle([1<<i for i in range(8)], 0, 0, [(0,1),(2,3),(4,5),(6,7)]), True)
    # 3. Degenerate quadratic (pure quad on 0..3, radical 4..7)
    add_family("F03_degen_quad", make_quad_oracle([1<<i for i in range(8)], 0, 0, [(0,1),(2,3)]), True)
    # 4. Quadratic with independent linear residual on radical (z0*z1 ^ z2*z3 ^ z5 ^ z7!)
    add_family("F04_quad_lin_radical", make_quad_oracle([1<<i for i in range(8)], 1, (1<<5)|(1<<7), [(0,1),(2,3)]), True, True)
    # 5. Affine constants (0 and 1)
    add_family("F05a_const_0", lambda x: 0, True)
    add_family("F05b_const_1", lambda x: 1, True)
    # 6. Unknown embedded quadratic (k=4 in n=8)
    A_emb = random_lin_rows(rng, 4, 8)
    add_family("F06_embedded_k4", make_quad_oracle(A_emb, 1, 0b1010, [(0,1),(2,3)]), True)
    # 7. Full-dimensional quadratic (x0*x1 ^ x2*x3 ^ x4*x5 ^ x6*x7 ^ x0 ^ x3)
    add_family("F07_full_dim_quad", make_quad_oracle([1<<i for i in range(8)], 0, 0b1001, [(0,1),(2,3),(4,5),(6,7)]), True)
    # 8. Cubic counterfeit (x0*x1*x2)
    add_family("F08_cubic_counterfeit", lambda x: (x & 1) & ((x >> 1) & 1) & ((x >> 2) & 1), False)
    # 9. Single-address exception (1_{x=z})
    z_exc = rng.randrange(N_sp)
    add_family("F09_single_addr_exc", lambda x, z=z_exc: 1 if x == z else 0, False)
    # 10. Noisy observation (1 random bit flip on a valid quadratic!)
    base_fn = make_quad_oracle([1<<i for i in range(8)], 0, 0b0101, [(0,1),(2,3)])
    flip_x = 0b00001100 # non-probe point so only consistency/verify checks catch it (or not!)
    add_family("F10_noisy_1flip", lambda x, bf=base_fn, fx=flip_x: bf(x) ^ (1 if x == fx else 0), False)

    return stats


def main():
    z_float = check_ast_zero_float()
    assert z_float == 0, f"FLOAT HIT: {z_float}"

    tune = run_suite(1001, "TUNE", n_embed_trials=32)
    ev   = run_suite(20261224, "EVAL", n_embed_trials=32)

    # Combine 96/96 recovery check on EVAL (32 x 3 dims)
    tot_r4 = sum(ev["embed_rank4"][k]["rank4_exact"] for k in ("n8", "n12", "n16"))
    tot_ex = sum(ev["embed_rank4"][k]["func_exact"] for k in ("n8", "n12", "n16"))
    assert tot_r4 == 96 and tot_ex == 96, f"Expected 96/96, got {tot_r4}/96, {tot_ex}/96"
    assert ev["incorrect_exact_certs_in_quad"] == 0
    assert ev["radical_linear_exact"] == ev["radical_linear_total"]

    out_dir = pathlib.Path(r"C:\orraea-odin-target\pantheon\runs\alkahest-polaris-a001")
    out_dir.mkdir(parents=True, exist_ok=True)
    res_obj = {
        "campaign": "pantheon-alkahest-a001-polaris",
        "authority": "proposed",
        "qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "ast_zero_float_hits": z_float,
        "eval_rank4_96": f"{tot_r4}/96",
        "eval_func_exact_96": f"{tot_ex}/96",
        "tune": tune,
        "eval": ev,
    }
    (out_dir / "polaris_a001_results.json").write_text(json.dumps(res_obj, indent=2, sort_keys=True), encoding="utf-8")

    # Write CATALYTIC-LEDGER.csv
    lpath = out_dir / "CATALYTIC-LEDGER.csv"
    with lpath.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(ev["ledger_rows"][0].keys()))
        w.writeheader()
        w.writerows(tune["ledger_rows"] + ev["ledger_rows"])

    print(f"POLARIS_AST_FLOAT_HITS={z_float}")
    print(f"EVAL_EMBED_RANK4={tot_r4}/96 | FUNC_EXACT={tot_ex}/96 | QUAD_BAD_CERT={ev['incorrect_exact_certs_in_quad']} | NONQUAD_BAD_CERT={ev['incorrect_exact_certs_in_nonquad']} | RAD_LIN={ev['radical_linear_exact']}/{ev['radical_linear_total']}")
    for k in ("n8", "n12", "n16"):
        d = ev["embed_rank4"][k]
        print(f"  {k}: pol_q={d['avg_pol_queries']} anf_q={d['avg_anf_queries']} walsh_q={d['avg_walsh_queries']} | eval_anf={d['avg_eval_anf']} eval_pol={d['avg_eval_pol']} | breakeven_N_vs_ANF={d['breakeven_vs_anf_N']}")
    print("ADVERSARIAL FAMILIES (EVAL, n=8):")
    for fam in ev["families"]:
        print(f"  {fam['family']:24s} k={fam['k_polaris']}/{fam['k_true']} rad={fam['radical_dim']} bad_r={fam['bad_radical_count']} exact={fam['exact_all_256']} {fam['cert']}")


if __name__ == "__main__":
    main()
