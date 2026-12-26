#!/usr/bin/env python3
"""
PANTHEON · Project ALKAHEST · alkahest_a000.py
Python Crucible I: Computational Catalytic Laws (NOESIS x ARITHMETICA)
Zero-float integer kernels inside AlkahestKernels (verified by AST watchdog).
Chambers: A1-A8 | Arms: B0-B4 | Authority: proposed | Qualification: HOLD
"""
import ast, json, pathlib, random

class AlkahestKernels:
    """Strictly zero-float integer kernels for GF(2) quotients & FWHT."""

    @staticmethod
    def gf2_mv(rows, x):
        out = 0
        for i, r in enumerate(rows):
            if (r & x).bit_count() & 1:
                out |= 1 << i
        return out

    @staticmethod
    def gf2_rref(rows, n_cols):
        mat = [r for r in rows if r != 0]
        pivs = []
        ri = 0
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
            pivs.append(col)
            ri += 1
        return mat[:ri], pivs

    @staticmethod
    def gf2_nullspace(rows, n_cols):
        basis, pivs = AlkahestKernels.gf2_rref(rows, n_cols)
        pset = set(pivs)
        ns = []
        for f in range(n_cols):
            if f in pset:
                continue
            v = 1 << f
            for i, p in enumerate(pivs):
                if (basis[i] >> f) & 1:
                    v |= 1 << p
            ns.append(v)
        return ns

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


def check_ast_zero_float():
    tree = ast.parse(pathlib.Path(__file__).read_text(encoding="utf-8"))
    cls = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "AlkahestKernels")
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
        cand = rng.randrange(1, 1 << n)
        b, _ = AlkahestKernels.gf2_rref(rows + [cand], n)
        if len(b) > len(rows):
            rows.append(cand)
    return rows


def true_stabilizer_and_rank(tt, n):
    """Exact small-world oracle: enumerate full Walsh spectrum U_f and K_f = U_f^perp."""
    N = 1 << n
    buf = [1 - 2 * v for v in tt]
    ops = AlkahestKernels.fwht_int(buf)
    support = [u for u in range(N) if buf[u] != 0]
    u_basis, _ = AlkahestKernels.gf2_rref(support, n)
    k_basis = AlkahestKernels.gf2_nullspace(u_basis, n)
    return u_basis, k_basis, len(u_basis), ops


def verify_false_invariants(tt, k_cand, n):
    N = 1 << n
    false_cnt = 0
    for v in k_cand:
        for x in range(N):
            if tt[x] != tt[x ^ v]:
                false_cnt += 1
                break
    return false_cnt


def run_chamber(name, n, true_k, tt, rng, is_counterexample=False):
    N = 1 << n
    u_true, k_true, k_min, fwht_ops_oracle = true_stabilizer_and_rank(tt, n)

    # B0: Direct ambient acquisition (all 2^n entries)
    b0 = {
        "queries": N,
        "arith_ops": N,
        "quot_rank": n,
        "false_invariants": 0,
        "cert": "Exact",
        "heldout_acc_bp": 10000,
        "w_per_downstream": N,
    }

    # B1: Full Walsh transform + exact quotient extraction
    b1_ops = fwht_ops_oracle + (N * n)
    b1 = {
        "queries": N,
        "arith_ops": b1_ops,
        "quot_rank": k_min,
        "false_invariants": 0,
        "cert": "Exact",
        "heldout_acc_bp": 10000,
        "w_per_downstream": 1 << k_min,
    }

    # B2: Observation-driven invariant acquisition (paired probes over unit directions)
    b2_queries = 0
    b2_ops = 0
    b2_inv = []
    n_pairs = 8 if not is_counterexample else 16
    for bit in range(n):
        v = 1 << bit
        invariant = True
        for _ in range(n_pairs):
            x = rng.randrange(N)
            b2_queries += 2
            b2_ops += 2
            if tt[x] != tt[x ^ v]:
                invariant = False
                break
        if invariant:
            b2_inv.append(v)
    b2_k_basis, _ = AlkahestKernels.gf2_rref(b2_inv, n)
    b2_false = verify_false_invariants(tt, b2_k_basis, n)
    b2_rank = n - len(b2_k_basis)
    b2_cert = "Unresolved" if (is_counterexample or b2_false > 0) else "Conditional"
    b2_acc = 10000 if b2_false == 0 else max(0, 10000 - (10000 * b2_false) // max(1, len(b2_k_basis)))
    b2 = {
        "queries": b2_queries,
        "arith_ops": b2_ops,
        "quot_rank": b2_rank,
        "false_invariants": b2_false,
        "cert": b2_cert,
        "heldout_acc_bp": b2_acc,
        "w_per_downstream": 1 << b2_rank,
    }

    # B3: Hybrid spectral proposal (subsampled Walsh correlations) + active verification
    sub_m = min(N, 64)
    samples = [(rng.randrange(N)) for _ in range(sub_m)]
    b3_queries = sub_m
    b3_ops = 0
    # Score single-bit Walsh correlations on subsample
    scores = []
    for bit in range(n):
        corr = 0
        for x in samples:
            y = 1 - 2 * tt[x]
            s = -1 if ((x >> bit) & 1) else 1
            corr += y * s
            b3_ops += 2
        scores.append((abs(corr), bit))
    # Propose low-correlation bits as candidate invariants, then actively verify with paired probes
    scores.sort()
    b3_inv = []
    for _, bit in scores:
        v = 1 << bit
        ok_inv = True
        for _ in range(12 if not is_counterexample else 16):
            x = rng.randrange(N)
            b3_queries += 2
            b3_ops += 2
            if tt[x] != tt[x ^ v]:
                ok_inv = False
                break
        if ok_inv:
            b3_inv.append(v)
    b3_k_basis, _ = AlkahestKernels.gf2_rref(b3_inv, n)
    b3_false = verify_false_invariants(tt, b3_k_basis, n)
    b3_rank = n - len(b3_k_basis)
    b3_cert = "Unresolved" if (is_counterexample or b3_false > 0) else "Conditional"
    b3_acc = 10000 if b3_false == 0 else max(0, 10000 - (10000 * b3_false) // max(1, len(b3_k_basis)))
    b3 = {
        "queries": b3_queries,
        "arith_ops": b3_ops,
        "quot_rank": b3_rank,
        "false_invariants": b3_false,
        "cert": b3_cert,
        "heldout_acc_bp": b3_acc,
        "w_per_downstream": 1 << b3_rank,
    }

    # B4: Oracle quotient (explicit upper-bound reference)
    b4 = {
        "queries": 1 << k_min,
        "arith_ops": 1 << k_min,
        "quot_rank": k_min,
        "false_invariants": 0,
        "cert": "ORACLE_UPPER_BOUND",
        "heldout_acc_bp": 10000,
        "w_per_downstream": 1 << k_min,
    }

    # Amortization break-even N* for B1 (Exact) and B3 (Hybrid) vs B0 (ambient)
    def breakeven(arm):
        saving = N - arm["w_per_downstream"]
        if saving <= 0:
            return None
        acq = arm["queries"]
        return (acq + saving - 1) // saving

    return {
        "chamber": name,
        "n": n,
        "true_k_min": k_min,
        "ambient_entries": N,
        "latent_entries": 1 << k_min,
        "reduction_x": N // max(1, 1 << k_min),
        "arms": {"B0_ambient": b0, "B1_walsh_exact": b1, "B2_obs_inv": b2, "B3_hybrid": b3, "B4_oracle": b4},
        "breakeven_N": {"B1_walsh_exact": breakeven(b1), "B3_hybrid": breakeven(b3)},
    }


def main():
    z_float = check_ast_zero_float()
    assert z_float == 0, f"FLOAT HIT: {z_float}"
    rng = random.Random(20261223)
    n = 8
    N = 1 << n
    results = []

    # A1: Random linear parity
    w_a1 = rng.randrange(1, N)
    tt_a1 = [(x & w_a1).bit_count() & 1 for x in range(N)]
    results.append(run_chamber("A1_random_linear_parity", n, 1, tt_a1, rng))

    # A2: Low-dim nonlinear Boolean law (k=3) under unknown linear embedding
    A2 = random_lin_rows(rng, 3, n)
    g2 = [0, 1, 1, 0, 1, 0, 0, 0]  # nonlinear on 3 bits
    tt_a2 = [g2[AlkahestKernels.gf2_mv(A2, x)] for x in range(N)]
    results.append(run_chamber("A2_lowdim_nonlinear_embedded", n, 3, tt_a2, rng))

    # A3: Sparse ANF polynomial (x0*x1 ^ x2 ^ x3)
    tt_a3 = [(((x & 1) & ((x >> 1) & 1)) ^ ((x >> 2) & 1) ^ ((x >> 3) & 1)) for x in range(N)]
    results.append(run_chamber("A3_sparse_anf", n, 4, tt_a3, rng))

    # A4: Dense random latent truth table (k=4)
    A4 = random_lin_rows(rng, 4, n)
    g4 = [rng.randrange(2) for _ in range(16)]
    tt_a4 = [g4[AlkahestKernels.gf2_mv(A4, x)] for x in range(N)]
    results.append(run_chamber("A4_dense_random_latent", n, 4, tt_a4, rng))

    # A5: Counterexample Chamber — single-address exception f_1(x) = 1_{x=z}
    z_addr = rng.randrange(N)
    tt_a5 = [1 if x == z_addr else 0 for x in range(N)]
    results.append(run_chamber("A5_single_address_exception", n, n, tt_a5, rng, is_counterexample=True))

    # A6: Full-dimensional random function (k=8)
    tt_a6 = [rng.randrange(2) for _ in range(N)]
    results.append(run_chamber("A6_full_dim_random", n, n, tt_a6, rng))

    # A7: Representation changes (A_new != A_old) while abstract law g survives
    A7_new = random_lin_rows(rng, 3, n)
    tt_a7 = [g2[AlkahestKernels.gf2_mv(A7_new, x)] for x in range(N)]
    results.append(run_chamber("A7_rep_shift_same_law", n, 3, tt_a7, rng))

    # A8: Abstract law changes (g_new != g_old) while representation A2 survives
    g8_new = [1 - b for b in g2[::-1]]
    tt_a8 = [g8_new[AlkahestKernels.gf2_mv(A2, x)] for x in range(N)]
    results.append(run_chamber("A8_law_shift_same_rep", n, 3, tt_a8, rng))

    # Also compute analytical Quotient Chamber (n=16, k=4)
    summary = {
        "campaign": "alkahest-a000",
        "authority": "proposed",
        "qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "ast_zero_float_hits": z_float,
        "quotient_chamber_analytical": {"n": 16, "k": 4, "ambient": 65536, "latent": 16, "potential_reduction_x": 4096},
        "chambers": results,
    }
    out_dir = pathlib.Path(r"C:\orraea-odin-target\pantheon\runs\alkahest-a000")
    out_dir.mkdir(parents=True, exist_ok=True)
    out_p = out_dir / "alkahest_a000_results.json"
    out_p.write_text(json.dumps(summary, indent=2, sort_keys=True), encoding="utf-8")

    print(f"ALKAHEST_A000_AST_FLOAT_HITS={z_float}")
    for r in results:
        b1 = r["arms"]["B1_walsh_exact"]
        b2 = r["arms"]["B2_obs_inv"]
        b3 = r["arms"]["B3_hybrid"]
        print(f"{r['chamber']:30s} k_min={r['true_k_min']} ({r['reduction_x']:3d}x) | "
              f"B1(q={b1['queries']:3d},k={b1['quot_rank']},N*={r['breakeven_N']['B1_walsh_exact']}) | "
              f"B2(q={b2['queries']:3d},k={b2['quot_rank']},fi={b2['false_invariants']},{b2['cert']}) | "
              f"B3(q={b3['queries']:3d},k={b3['quot_rank']},fi={b3['false_invariants']},{b3['cert']})")
    print(f"WROTE {out_p}")


if __name__ == "__main__":
    main()
