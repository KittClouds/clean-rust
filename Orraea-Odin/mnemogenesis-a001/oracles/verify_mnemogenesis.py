"""Independent clean-room Python 3 oracle for MNEMOGENESIS-A001."""
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(r"C:\code land\clean-rust\Orraea-Odin\mnemogenesis-a001")
SRC_DIR = ROOT / "src"
OUT_DIR = Path(r"C:\orraea-odin-target\mnemogenesis-a001")


def strip_comments_and_strings(code: str) -> str:
    code = re.sub(r"//.*", "", code)
    code = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
    return code


def static_hygiene_scan():
    float_hits = 0
    do_hits = 0
    div_hits = 0
    mod_hits = 0
    truth_leak_hits = 0
    float_re = re.compile(r"\b(f16|f32|f64|float)\b")
    do_re = re.compile(r"\bdo\b")
    div_re = re.compile(r"(?<!/)/(?![/*])")
    mod_re = re.compile(r"%")

    for fp in sorted(SRC_DIR.glob("*.odin")):
        clean = strip_comments_and_strings(fp.read_text(encoding="utf-8"))
        float_hits += len(float_re.findall(clean))
        do_hits += len(do_re.findall(clean))
        div_hits += len(div_re.findall(clean))
        mod_hits += len(mod_re.findall(clean))
        if fp.name == "mn_consolidate.odin":
            # Strictly forbid any access to truth_expr / truth_lut / family_tag inside learner/consolidator!
            for tok in ("truth_expr", "truth_lut", "family_tag"):
                truth_leak_hits += clean.count(tok)
    return float_hits, do_hits, div_hits, mod_hits, truth_leak_hits


def verify_math_independently():
    # 1. Exhaustive D3_BIT6 semantic rewrites
    for x in range(64):
        assert x + x == 2 * x
        assert (x << 1) == 2 * x
        assert (x << 2) == 4 * x
        assert (2 * x + x) == 3 * x
        assert ((x + 3) + 4) == (x + 7)
        assert ((x ^ 5) ^ 5) == x

    # 2. Exact XOR-Shift 7-probe solver & Compositional Peel-Then-Solve over D3_BIT6
    for a, k, b in [(3, 9, 5), (5, 22, 2), (4, 37, 11), (6, 15, 7), (2, 54, 14), (7, 29, 3)]:
        f = lambda x, a=a, k=k, b=b: a * (x ^ k) + b
        y0 = f(0)
        d0 = f(1) - y0
        a_hat = abs(d0)
        k_hat = 1 if d0 < 0 else 0
        for j in range(1, 6):
            p2 = 1 << j
            diff = f(p2) - y0
            assert abs(diff) == (a_hat << j)
            if diff < 0:
                k_hat |= p2
        b_hat = y0 - a_hat * k_hat
        assert (a_hat, k_hat, b_hat) == (a, k, b)
        for x in range(64):
            assert a_hat * (x ^ k_hat) + b_hat == f(x)

    # 3. Exact 3-probe Newton quadratic solver over D3_BIT6 and GF(257)
    for a, b, c in [(2, 3, 1), (3, 1, 5), (4, 2, 7), (2, -1, 9)]:
        f = lambda x, a=a, b=b, c=c: a * x * x + b * x + c
        y0, y1, y2 = f(0), f(1), f(2)
        d2 = y2 - 2 * y1 + y0
        assert d2 % 2 == 0
        a_hat = d2 // 2
        b_hat = y1 - y0 - a_hat
        c_hat = y0
        assert (a_hat, b_hat, c_hat) == (a, b, c)
    assert (2 * 129) % 257 == 1
    return True


def main():
    fh, dh, divh, modh, leak = static_hygiene_scan()
    print(f"STATIC_SCAN: float_hits={fh} do_hits={dh} src_div_hits={divh} src_mod_hits={modh} truth_leak_hits={leak}")
    assert fh == 0 and dh == 0 and divh == 0 and modh == 0 and leak == 0, "Static hygiene/leak check failed!"

    assert verify_math_independently()

    r1_p = OUT_DIR / "mnemogenesis_run1.json"
    r2_p = OUT_DIR / "mnemogenesis_run2.json"
    b1 = r1_p.read_bytes()
    b2 = r2_p.read_bytes()
    sha1 = hashlib.sha256(b1).hexdigest()
    sha2 = hashlib.sha256(b2).hexdigest()
    assert b1 == b2 and sha1 == sha2, f"Determinism mismatch: {sha1} != {sha2}"

    rep = json.loads(b1.decode("utf-8"))
    assert rep["all_ok"] is True
    assert rep["sizes"]["organism"] <= 65536

    # Verify A1 Forgotten Teacher Crucible
    a1 = rep["a1_forgotten_teacher"]
    arms1 = {a["name"]: a for a in a1["arms"]}
    assert arms1["O3_Apprentice"]["adult_total_ok"] == 24
    assert arms1["O2_Scholar"]["adult_total_ok"] == 24
    assert arms1["O3_Apprentice"]["childhood_recalled"] == 8
    assert arms1["O2_Scholar"]["childhood_recalled"] == 8
    assert arms1["O1_Archivist"]["childhood_recalled"] == 0
    app_ic = arms1["O3_Apprentice"]["adult_ops_infam"] + arms1["O3_Apprentice"]["adult_ops_compose"]
    sch_ic = arms1["O2_Scholar"]["adult_ops_infam"] + arms1["O2_Scholar"]["adult_ops_compose"]
    vir_ic = arms1["O0_Virgin"]["adult_ops_infam"] + arms1["O0_Virgin"]["adult_ops_compose"]
    arc_ic = arms1["O1_Archivist"]["adult_ops_infam"] + arms1["O1_Archivist"]["adult_ops_compose"]
    assert app_ic < sch_ic < vir_ic < arc_ic
    assert arms1["O3_Apprentice"]["adult_ops_total"] * 10 < arms1["O0_Virgin"]["adult_ops_total"]
    assert arms1["O3_Apprentice"]["adult_ops_oof"] < arms1["O0_Virgin"]["adult_ops_oof"] < arms1["O2_Scholar"]["adult_ops_oof"]
    assert arms1["O3_Apprentice"]["oof_silent_misses"] == 0
    assert arms1["O3_Apprentice"]["oof_detections"] >= 2

    # Verify A2 64-World Capacity Wall
    a2 = rep["a2_capacity_64_worlds"]
    arms2 = {a["name"]: a for a in a2["arms"]}
    assert arms2["O1_Archivist"]["reconstructed_ok"] == 8
    assert arms2["O2_Scholar"]["reconstructed_ok"] == 64
    assert arms2["O3_Apprentice"]["reconstructed_ok"] == 64
    assert arms2["O3_Apprentice"]["premolt_fails"] == 0
    assert arms2["O3_Apprentice"]["late_16_ops"] < arms2["O3_Apprentice"]["early_16_ops"]

    # Verify A3 Semantic Disguise Ablation
    a3 = rep["a3_semantic_disguise"]
    assert a3["semantic_wins"] is True
    assert a3["sem_gens"] == 1 and a3["sem_consolidated"] == 7 and a3["sem_recalled_ok"] == 7
    assert a3["sem_bytes"] < a3["naive_bytes"]

    # Verify A4 Incompressible Negative Control
    a4 = rep["a4_incompressible_control"]
    assert a4["all_ok"] is True
    assert a4["refused_honestly"] == 16 and a4["fake_gen_promos"] == 0 and a4["false_accepts"] == 0

    # Verify A5 Corruption & Shift
    a5 = rep["a5_corruption_and_shift"]
    assert a5["all_ok"] is True
    assert a5["bit1_healed"] == 8 and a5["bit2_contested"] == 8
    assert a5["cbwa_seal_ok"] and a5["cbwa_tamper_caught"] and a5["cbwa_broken_caught"]
    assert a5["shift_new_fam_ok"] == 4 and a5["shift_old_intact"] == 4

    print(f"MNEMOGENESIS_A001_ORACLE_OK=true dual_run_sha256={sha1} origin_root={rep['origin_root']}")


if __name__ == "__main__":
    main()
