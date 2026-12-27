import hashlib
import json
import os
import subprocess

EXE = r"C:\orraea-odin-target\mahoraga-mimesis-a001\mahoraga_mimesis_a001.exe"
OUT_DIR = r"C:\orraea-odin-target\mahoraga-mimesis-a001"

def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

# Independent Python verification of C1_BENT_6W === C5_BENT_OBFUSCATED across all 64 inputs
def verify_bent_equivalence():
    for x in range(64):
        a = (x >> 0) & 1; b = (x >> 1) & 1; c = (x >> 2) & 1
        d = (x >> 3) & 1; e = (x >> 4) & 1; f = (x >> 5) & 1
        y1 = ((a | b) ^ (c & d)) ^ (e & f)
        ab = a ^ b ^ (a & b)
        cd = (~((~c & 1) | (~d & 1))) & 1
        ef = (~((~e & 1) | (~f & 1))) & 1
        y5 = ab ^ cd ^ ef
        assert y1 == y5, f"Mismatch at x={x}"
    return True

def main():
    r1 = os.path.join(OUT_DIR, "oracle1.json")
    r2 = os.path.join(OUT_DIR, "oracle2.json")
    subprocess.run([EXE, r1], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([EXE, r2], check=True, stdout=subprocess.DEVNULL)
    b1, b2 = open(r1, "rb").read(), open(r2, "rb").read()
    assert b1 == b2, "Dual-run determinism failed!"
    rep = json.loads(b1.decode("utf-8"))
    assert rep["det_ok"] is True and rep["all_ok"] is True

    eq_ok = verify_bent_equivalence()
    m0, m1, m2 = rep["arms"]

    # Verify all scientific gates independently
    assert m0["stages"][0]["acc_post32"] == 1000 and m0["total_pokes"] == 0
    assert m2["stages"][0]["acc_post32"] == 1000 and m2["stages"][0]["pokes"] == 0, "M2 must let Mahoraga solve C0 with 0 Mimesis pokes!"
    assert m2["stages"][1]["kind"] == "FORMULAS" and m2["stages"][1]["acc_post32"] == 1000
    assert m2["stages"][2]["kind"] == "ODD_EVEN" and m2["stages"][2]["acc_post32"] == 1000
    assert m2["stages"][3]["kind"] == "MACHINE"  and m2["stages"][3]["acc_post32"] == 1000
    assert m2["stages"][4]["borrowed"] >= 1      and m2["stages"][4]["acc_post32"] == 1000
    # Revisit & obfuscated clone stages (5, 6, 7): 0 pokes, 1000 post32!
    for si in (5, 6, 7):
        assert m2["stages"][si]["pokes"] == 0, f"Expected 0 pokes on revisit stage {si}"
        assert m2["stages"][si]["acc_post32"] == 1000, f"Expected 1000 post32 on revisit stage {si}"
    assert m2["stages"][7]["face"] == m2["stages"][1]["face"]
    assert m2["stages"][7]["spoke"] == m2["stages"][1]["spoke"]
    assert m2["revisit_pokes"] == 0 and m1["revisit_pokes"] > 0
    assert m2["noise_pokes"] < m1["noise_pokes"]
    assert m2["stages"][8]["refusals"] >= 1 and m2["stages"][9]["refusals"] >= 1
    assert m2["cbwa_ok"] and m2["cbwa_tamper"] and m2["cbwa_broken"]

    for p in (r1, r2):
        if os.path.exists(p):
            os.remove(p)

    print(json.dumps({
        "MAHORAGA_MIMESIS_A001_ORACLE_OK": True,
        "dual_run_json_sha256": sha256_bytes(b1),
        "origin_root": rep["origin_root"],
        "bent_obfuscated_exact_eq": eq_ok,
        "m0_det_post32": m0["det_post32_pm"],
        "m1_det_post32": m1["det_post32_pm"],
        "m2_det_post32": m2["det_post32_pm"],
        "pokes_m1_vs_m2": [m1["total_pokes"], m2["total_pokes"]],
        "revisit_pokes_m1_vs_m2": [m1["revisit_pokes"], m2["revisit_pokes"]],
        "noise_pokes_m1_vs_m2": [m1["noise_pokes"], m2["noise_pokes"]],
        "m2_discovered_kinds": [m2["stages"][i]["kind"] for i in range(5)],
    }, indent=2))

if __name__ == "__main__":
    main()
