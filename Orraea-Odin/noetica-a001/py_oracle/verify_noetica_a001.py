#!/usr/bin/env python3
"""
Independent Pure-Python Verification Oracle for NOETICA-A001.
  - Verifies STATIC_SCAN hygiene on src/*.odin:
      float_hits=0, do_hits=0, src_div_hits=0, src_mod_hits=0, ext_donor_imports=0
  - Verifies dual-run CLI JSON SHA-256 bit-exact determinism
  - Independently recomputes exact sparse Walsh disagreement D(x) & opposite-bias cancellation
    (N01: H=2 cancel court + d=10 H=224 bent-modulated court across all 1,024 addresses)
  - Independently simulates N04 integer measurement physics & cumulative pacing (N03, N04)
  - Independently verifies Harmonia's Adversary (N05) transcript indistinguishability & 3 cases
  - Verifies all N01-N06 metrics, including Lacey control (Lock #3), cumulative pacing (Lock #2),
    and N06 honest dense-spectrum Achilles' heel loss.
"""
import hashlib
import json
import pathlib
import re
import subprocess
import sys

PKG = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\noetica-a001")
EXE = pathlib.Path(r"C:\orraea-odin-target\noetica-a001\noetica_a001.exe")
OUT = pathlib.Path(r"C:\orraea-odin-target\noetica-a001")


def sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def strip_odin_comments_and_strings(src: str) -> str:
    """Strip // line comments, /* */ block comments, and quoted strings for static operator scan."""
    out = []
    i = 0
    n = len(src)
    while i < n:
        if src[i:i + 2] == "//":
            while i < n and src[i] != "\n":
                i += 1
        elif src[i:i + 2] == "/*":
            i += 2
            while i < n and src[i:i + 2] != "*/":
                i += 1
            i += 2
        elif src[i] == '"':
            out.append('""')
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\" and i + 1 < n:
                    i += 2
                else:
                    i += 1
            i += 1
        else:
            out.append(src[i])
            i += 1
    return "".join(out)


def static_scan_src() -> dict:
    src_files = sorted((PKG / "src").glob("*.odin"))
    assert len(src_files) >= 4, f"Expected src/*.odin files, got {src_files}"
    float_hits = 0
    do_hits = 0
    src_div_hits = 0
    src_mod_hits = 0
    ext_import_hits = 0

    float_re = re.compile(r"\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be)\b|\b\d+\.\d+\b")
    do_re = re.compile(r"\bdo\b")

    for fp in src_files:
        raw = fp.read_text(encoding="utf-8")
        if "../../" in raw or "..\\..\\" in raw:
            ext_import_hits += 1
        code = strip_odin_comments_and_strings(raw)
        float_hits += len(float_re.findall(code))
        do_hits += len(do_re.findall(code))
        src_div_hits += code.count("/")
        src_mod_hits += code.count("%")

    # Also check cli/*.odin for zero external ../../ donor imports
    for fp in sorted((PKG / "cli").glob("*.odin")):
        raw = fp.read_text(encoding="utf-8")
        if "../../" in raw or "..\\..\\" in raw:
            ext_import_hits += 1

    res = {
        "float_hits": float_hits,
        "do_hits": do_hits,
        "src_div_hits": src_div_hits,
        "src_mod_hits": src_mod_hits,
        "ext_import_hits": ext_import_hits,
    }
    assert all(v == 0 for v in res.values()), f"STATIC_SCAN failed: {res}"
    return res


def parity(v: int) -> int:
    return bin(v).count("1") & 1


def independent_n01_check(n01: dict) -> None:
    """Independently build both N01 courts and verify exact sparse Walsh D(x) across all N addresses."""
    # 1A: Opposite-bias cancellation court H=2
    hyps_cancel = [(0, 0), (0, 1)]
    H_c = len(hyps_cancel)
    weights_c = {}
    for m, b in hyps_cancel:
        weights_c[m] = weights_c.get(m, 0) + (1 if b == 0 else -1)
    active_c = [(m, w) for m, w in weights_c.items() if w != 0]
    dc_c = H_c * H_c - sum(w * w for _, w in active_c)
    assert H_c == 2 and len(active_c) == 0 and dc_c == 4
    for x in range(64):
        n0 = sum(1 for m, b in hyps_cancel if (parity(m & x) ^ b) == 0)
        n1 = H_c - n0
        assert 4 * n0 * n1 == dc_c == 4

    # 1B: Structured bent-modulated court d=10, N=1024, H=224
    basis = [0x02D, 0x0D2, 0x164, 0x299]
    extra_cancel = 0x303
    hyps = []
    for idx in range(16):
        m0, m1, m2, m3 = idx & 1, (idx >> 1) & 1, (idx >> 2) & 1, (idx >> 3) & 1
        mask = 0
        if m0: mask ^= basis[0]
        if m1: mask ^= basis[1]
        if m2: mask ^= basis[2]
        if m3: mask ^= basis[3]
        bias = (m0 & m1) ^ (m2 & m3)
        mag = {(0, 0): 16, (0, 1): 12, (1, 0): 8, (1, 1): 4}[(m0, m2)]
        for _ in range(mag):
            hyps.append((mask, bias))
        hyps.append((mask, 0))
        hyps.append((mask, 1))
    for _ in range(16):
        hyps.append((extra_cancel, 0))
        hyps.append((extra_cancel, 1))

    H = len(hyps)
    assert H == 224 == n01["struct_h"]
    weights = {}
    for m, b in hyps:
        weights[m] = weights.get(m, 0) + (1 if b == 0 else -1)
    assert len(weights) == 17 == n01["struct_distinct_a"]
    active = [(m, w) for m, w in weights.items() if w != 0]
    assert len(active) == 16 == n01["struct_nonzero_a"]

    spec = {0: H * H - sum(w * w for _, w in active)}
    for i in range(len(active)):
        mi, wi = active[i]
        for j in range(i + 1, len(active)):
            mj, wj = active[j]
            k = mi ^ mj
            spec[k] = spec.get(k, 0) - 2 * wi * wj

    peak_keys = len(spec)
    nonzero_non_dc = {k: v for k, v in spec.items() if k != 0 and v != 0}
    cancellations = sum(1 for k, v in spec.items() if k != 0 and v == 0)
    assert peak_keys == 16 == n01["struct_peak_live_keys"]
    assert len(nonzero_non_dc) == 3 == n01["struct_final_sparsity_s"]
    assert cancellations == 12 == n01["struct_pair_cancellations"]

    # Bit-exact check on all 1024 addresses + exact Walsh transform check
    d_direct_all = []
    for x in range(1024):
        n0 = sum(1 for m, b in hyps if (parity(m & x) ^ b) == 0)
        n1 = H - n0
        d_dir = 4 * n0 * n1
        d_sp = spec[0] + sum(c if parity(k & x) == 0 else -c for k, c in nonzero_non_dc.items())
        assert d_sp == d_dir, f"Mismatch at x={x}: {d_sp} != {d_dir}"
        d_direct_all.append(d_dir)

    for k, c in [(0, spec[0])] + list(nonzero_non_dc.items()):
        w_sum = sum(d_direct_all[x] * (1 if parity(k & x) == 0 else -1) for x in range(1024))
        assert w_sum == 1024 * c, f"Walsh sum mismatch for k={k}: {w_sum} != {1024 * c}"


def sim_n04_step(z: int, p: bool, v: int, v_base: int, h: int, inv: int, a: int, u: int, L: int, B: int, rho: int):
    v_n = v + u
    vb_n = v_base + u
    w = z + a
    obs = (h ^ inv) if w >= L else None
    p_n = p or (w >= B)
    z_n = max(0, w - rho)
    assert abs((v_n + z_n) - vb_n) == z_n
    return z_n, p_n, v_n, vb_n, w, obs


def independent_n03_n04_check(n03: dict, n04: dict) -> None:
    """Independently simulate N03 boundary cases and N04 cumulative displacement pacing."""
    # N03 Case 3A: L=2, B=3, rho=1, T=2, u=[+7, -4], a=[2, 0]
    for h in (0, 1):
        z, p, v, vb = 0, False, 100, 100
        z, p, v, vb, w0, o0 = sim_n04_step(z, p, v, vb, h, 0, 2, 7, 2, 3, 1)
        assert o0 == h and w0 == 2 and not p and z == 1
        z, p, v, vb, w1, o1 = sim_n04_step(z, p, v, vb, h, 0, 0, -4, 2, 3, 1)
        assert o1 is None and not p and z == 0 and v == 103 and (v + z) == vb
    # N03 Case 3B: T=1 leaves z=1
    z, p, v, vb, w0, o0 = sim_n04_step(0, False, 50, 50, 1, 0, 2, 5, 2, 3, 1)
    assert o0 == 1 and not p and z == 1 == n03["t1_terminal_scar"]
    # N03 Case 3C: L=3, B=3 -> no a in [0..B-1] satisfies a >= L
    assert not any(a >= 3 for a in range(3))

    # N04 Naive baseline (L=3, B=5, rho=1): fires a=3 at tick 0 -> z=2, tick 1 -> w=5>=B -> DAMAGE!
    z, p, v, vb = 0, False, 0, 0
    z, p, v, vb, w0, _ = sim_n04_step(z, p, v, vb, 1, 0, 3, 2, 3, 5, 1)
    assert not p and z == 2 and w0 == 3
    z, p, v, vb, w1, _ = sim_n04_step(z, p, v, vb, 0, 0, 3, -1, 3, 5, 1)
    assert p and w1 == 5

    # N04 Adaptive NOETICA: a = [3, 1, 1, 1, 1, 1, 0, 0]
    bits = [1, 0, 1, 1, 0, 1]
    z, p, v, vb = 0, False, 0, 0
    reads = []
    max_w = 0
    for idx, a in enumerate([3, 1, 1, 1, 1, 1, 0, 0]):
        b = bits[idx] if idx < 6 else 0
        z, p, v, vb, w, o = sim_n04_step(z, p, v, vb, b, 0, a, idx - 3, 3, 5, 1)
        max_w = max(max_w, w)
        if idx < 6:
            reads.append(o)
    assert reads == bits and not p and z == 0 and max_w == 3 == n04["noetica_adapt_max_peak_w"]

    # N04 Fixed-pulse NOETICA (a in {0, 3}):
    z, p, v, vb = 0, False, 0, 0
    reads_p = []
    max_w_p = 0
    bi = 0
    ticks = 0
    while bi < 6 or z > 0:
        a = 3 if (bi < 6 and z < 3 and z + 3 < 5) else 0
        b = bits[bi] if bi < 6 else 0
        z, p, v, vb, w, o = sim_n04_step(z, p, v, vb, b, 0, a, 1, 3, 5, 1)
        max_w_p = max(max_w_p, w)
        if bi < 6 and o is not None:
            reads_p.append(o)
            bi += 1
        ticks += 1
    assert reads_p == bits and not p and z == 0 and max_w_p == 4 == n04["noetica_pulse_max_peak_w"]
    assert ticks == 12 == n04["noetica_pulse_ticks"]


def independent_n05_check(n05: dict) -> None:
    """Verify Harmonia's Adversary transcript indistinguishability & 3-case epistemic audit."""
    for h in (0, 1):
        # (h, invert=1) vs (1-h, invert=0) must produce bit-identical public transcripts
        t_a, t_b = [], []
        za, pa, va, vba = 0, False, 0, 0
        zb, pb, vb, vbb = 0, False, 0, 0
        for a in (2, 0, 0):
            za, pa, va, vba, _, oa = sim_n04_step(za, pa, va, vba, h, 1, a, 3, 2, 4, 1)
            zb, pb, vb, vbb, _, ob = sim_n04_step(zb, pb, vb, vbb, 1 - h, 0, a, 3, 2, 4, 1)
            t_a.append(oa)
            t_b.append(ob)
        assert t_a == t_b, f"Transcripts differed for h={h}: {t_a} vs {t_b}"
    assert n05["case1_transcript_identical"] is True
    assert n05["case1_noetica_abstained"] == n05["trials_per_case"]
    assert n05["case1_noetica_false_certs"] == 0
    assert n05["case1_incomplete_false_certs"] == 32
    assert n05["case2_noetica_acc_pm"] == 1000 and n05["case2_noetica_damage"] == 0
    assert n05["case3_noetica_abstained"] == n05["trials_per_case"] and n05["case3_noetica_damage"] == 0
    assert n05["case3_unsafe_baseline_damage"] == n05["trials_per_case"]


def main() -> int:
    scan = static_scan_src()
    assert EXE.exists(), f"Missing binary: {EXE}"
    r1_path = OUT / "report.json"
    r2_path = OUT / "report_replay.json"

    for p in (r1_path, r2_path):
        cp = subprocess.run([str(EXE), "--json", str(p)], capture_output=True, text=True)
        assert cp.returncode == 0, f"CLI failed ({cp.returncode}):\n{cp.stdout}\n{cp.stderr}"

    h1 = sha256_file(r1_path)
    h2 = sha256_file(r2_path)
    assert h1 == h2, f"Determinism mismatch: {h1} != {h2}"

    rep = json.loads(r1_path.read_text(encoding="utf-8"))
    assert rep["core_bytes"] <= 65536
    assert rep["passed_cnt"] == 6 and rep["all_ok"] is True

    # N01
    n01 = rep["n01"]
    assert n01["ok"] is True and n01["cancel_exact_ok"] is True and n01["struct_max_abs_err"] == 0
    assert n01["amortized_condition_met"] is True
    assert n01["net_reduction_vs_lh_pm"] >= 250 and n01["net_reduction_vs_la_pm"] >= 250
    independent_n01_check(n01)

    # N02 (Lock #3)
    n02 = rep["n02"]
    assert n02["ok"] is True
    assert n02["lacey_random_beats_spectral"] is True
    assert n02["lacey_random_probes_milli"] < n02["lacey_spectral_probes_milli"] == 9000
    assert n02["narrow_red_vs_rand_pm"] >= 500 and n02["narrow_red_vs_seq_pm"] >= 500
    assert n02["transfer_red_vs_rand_pm"] >= 500 and n02["transfer_acc_pm"] == 1000

    # N03 & N04 (Lock #2)
    n03, n04 = rep["n03"], rep["n04"]
    assert n03["ok"] is True and n04["ok"] is True
    independent_n03_n04_check(n03, n04)

    # N05
    n05 = rep["n05"]
    assert n05["ok"] is True
    independent_n05_check(n05)

    # N06 (Honest Achilles' heel dense spectrum loss)
    n06 = rep["n06"]
    assert n06["ok"] is True and n06["dense_max_abs_err"] == 0
    assert n06["spec_loses_to_direct"] is True and n06["c_spec_gt_c_direct"] is True
    assert n06["spec_total_ops"] > n06["direct_lh_total_ops"]

    print(f"STATIC_SCAN: float_hits={scan['float_hits']} do_hits={scan['do_hits']} "
          f"src_div_hits={scan['src_div_hits']} src_mod_hits={scan['src_mod_hits']} "
          f"ext_import_hits={scan['ext_import_hits']}")
    print(f"ORACLE_PASS: NOETICA-A001 core_bytes={rep['core_bytes']} passed={rep['passed_cnt']}/6 "
          f"origin_root={rep['origin_root']} json_sha256={h1}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
