"""Independent Python 3 oracle for MAHORAGA-WHEEL-A001 (Tile #107)."""
import hashlib
import json
import os
import re
import sys

ORRAEA = r"C:\code land\clean-rust\Orraea-Odin"
SRC_DIR = os.path.join(ORRAEA, "mahoraga-wheel-a001", "src")

EXPECTED_DONORS = {
    r"pantheon\attempts\copywheel-a002\src": "de64fb774e849ef87234386c462c5e030453bccda1980afaaae6250c7cea3555",
    r"nemesis\src": "d968c39f61a8cb1fd5a8e43aabfc901af4d7a008e5b175cdc8f34ba4ba74aa3c",
    r"jester_echo_v2\src": "3790c356fb32e2d733bc6574476bdb0182c2fcf2b474306ac701039cd7914d6a",
    r"walshveil\src": "f66390ee74667dbd827bff7a1ce52995d187605d2bbb0eb8a0157f64a28eef0f",
    r"cbwa-v2\src": "db0f52610c4493f162e6f97bcdaaa976af44bde2e790f2edcd35d56851acfbc8",
}

def main():
    jpath = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\mahoraga-wheel-a001\mahoraga_wheel_results.json"

    # 1. Static hygiene on src/*.odin
    fpat = re.compile(r"\b(f16|f32|f64|float)\b")
    dpat = re.compile(r"\bdo\b")
    for fn in sorted(os.listdir(SRC_DIR)):
        if not fn.endswith(".odin") or fn.endswith("_test.odin"): continue
        for i, ln in enumerate(open(os.path.join(SRC_DIR, fn), encoding="utf-8"), 1):
            code = re.sub(r'"[^"]*"', '""', ln.split("//", 1)[0])
            assert not fpat.search(code) and not dpat.search(code) and "/" not in code and "%" not in code, f"Hygiene fail {fn}:{i}: {code}"

    # 2. All 5 live frozen donors byte-identical
    for rel, exp in EXPECTED_DONORS.items():
        p = os.path.join(ORRAEA, rel)
        files = sorted(f for f in os.listdir(p) if os.path.isfile(os.path.join(p, f)))
        lines = [f"{hashlib.sha256(open(os.path.join(p, f), 'rb').read()).hexdigest().upper()} {f}" for f in files]
        got = hashlib.sha256("\n".join(lines).encode()).hexdigest().lower()
        assert got == exp, f"Donor tampered: {rel}"

    # 3. Verify MW-1..MW-4 results
    d = json.load(open(jpath, encoding="utf-8"))
    assert d["mw1_copywheel_cw13"]["poly_a_acquired"] is True
    assert d["mw1_copywheel_cw13"]["poly_b_acquired"] is True
    assert d["mw1_copywheel_cw13"]["aba_recall_a_ok"] is True and d["mw1_copywheel_cw13"]["aba_reacq_teacher_calls"] == 0
    assert d["mw2_nemesis_synthesis"]["late_hits"] >= 55 and d["mw2_nemesis_synthesis"]["airlock_promos"] >= 1
    assert d["mw3_pure_noise_control"]["noise_promos"] == 0, "Airlock must NOT promote hallucinations on pure noise!"
    assert d["mw4_cbwa_v25_crystal"]["verified"] is True and d["mw4_cbwa_v25_crystal"]["abi_version"] == "0x00020500"

    print("MAHORAGA_WHEEL_ORACLE_OK=True (4/4 suites + Hygiene + 5 Live Frozen Donors + 0 Noise Promotions + CBWA v2.5 OK)")

if __name__ == "__main__":
    main()
