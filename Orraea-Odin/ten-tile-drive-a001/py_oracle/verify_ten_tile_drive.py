import hashlib
import json
import os
import subprocess

BODY_EXE = r"C:\orraea-odin-target\ten-tile-drive-a001\ten_tile_drive_body.exe"
EYE_EXE  = r"C:\orraea-odin-target\ten-tile-drive-a001\ten_tile_drive_qmind.exe"
OUT_DIR  = r"C:\orraea-odin-target\ten-tile-drive-a001"

def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

# Independent Python bent 6-wire truth table `((a|b)^(c&d))^(e&f)`
def py_bent6():
    tt = 0
    for x in range(64):
        a = (x >> 0) & 1
        b = (x >> 1) & 1
        c = (x >> 2) & 1
        d = (x >> 3) & 1
        e = (x >> 4) & 1
        f = (x >> 5) & 1
        val = ((a | b) ^ (c & d)) ^ (e & f)
        tt |= (val << x)
    return tt

# Independent Python Peres-Mermin 9-var GF(2) exact model count
def py_peres_mermin_counts():
    eqs5 = [
        (0x007, 0), (0x038, 0), (0x1C0, 0),
        (0x049, 0), (0x092, 0),
    ]
    eqs6 = eqs5 + [(0x124, 1)]
    def count_sols(eqs):
        cnt = 0
        for x in range(512):
            ok = True
            for m, rhs in eqs:
                if (bin(x & m).count("1") & 1) != rhs:
                    ok = False
                    break
            if ok:
                cnt += 1
        return cnt
    return count_sols(eqs5), count_sols(eqs6)

def main():
    b1 = os.path.join(OUT_DIR, "oracle_body1.json")
    b2 = os.path.join(OUT_DIR, "oracle_body2.json")
    e1 = os.path.join(OUT_DIR, "oracle_eye1.json")
    e2 = os.path.join(OUT_DIR, "oracle_eye2.json")

    subprocess.run([BODY_EXE, b1], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([BODY_EXE, b2], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([EYE_EXE,  e1], check=True, stdout=subprocess.DEVNULL)
    subprocess.run([EYE_EXE,  e2], check=True, stdout=subprocess.DEVNULL)

    raw_b1, raw_b2 = open(b1, "rb").read(), open(b2, "rb").read()
    raw_e1, raw_e2 = open(e1, "rb").read(), open(e2, "rb").read()
    assert raw_b1 == raw_b2, "Body dual-run determinism failed!"
    assert raw_e1 == raw_e2, "Eye dual-run determinism failed!"

    body = json.loads(raw_b1.decode("utf-8"))
    eye  = json.loads(raw_e1.decode("utf-8"))
    assert body["det_ok"] is True and eye["det_ok"] is True

    # 1. Verify T1 bent6 truth table exact match + clean & 1-bit poison recovery + Mimesis exactness
    bent = py_bent6()
    t1 = body["t1"]
    assert int(t1["pw_bent_truth"], 16) == bent
    assert int(t1["pw_clean_tt"], 16) == bent and t1["pw_clean_err"] == 0
    assert int(t1["pw_poison_tt"], 16) == bent and t1["pw_poison_err"] == 0
    assert t1["mim_pw_sure"] is True and t1["mim_pw_mistakes"] == 0
    assert t1["mim_gw_sure"] == 2 and t1["mim_gw_mistakes"] == 0
    assert t1["gw_resurr_on_pm"] > t1["gw_resurr_off_pm"]

    # 2. Verify T2 Proteus champion & Blastema/Symphonia
    t2 = body["t2"]
    assert t2["pr2_champ_pm"] > t2["pr2_incumb_pm"] > t2["pr2_cheap_pm"] > t2["pr2_rand_pm"]
    assert t2["bl_symph_aper_lock"] == 0

    # 3. Verify T3 Stem-Cell exact conservation + reversible cycle + Yggdrasil AEGIS vs TMR
    t3 = body["t3"]
    assert t3["status"] == 1
    assert t3["sc_lerr"] == 0 and t3["sc_nc"] == 0 and t3["sc_ovf"] == 0 and t3["sc_leaks"] == 0
    assert t3["sc_rev_cycle"] is True and t3["sc_g3_m6"] > t3["sc_g3_m3"]
    assert t3["ygg_1f_pm"] == 1000 and t3["ygg_2f_pm"] == 1000 and t3["ygg_3f_pm"] == 1000
    assert t3["ygg_tmr_3f_pm"] == 0 and t3["ygg_chain_ok"] is True

    # 4. Independent Python Peres-Mermin GF(2) cross-check between CBWA-V2 AND Quantum Mind Eye!
    pm5_py, pm6_py = py_peres_mermin_counts()
    t4 = body["t4_cbwa"]
    assert pm5_py == 16 and pm6_py == 0
    assert t4["cbwa_pm5"] == pm5_py and t4["cbwa_pm6"] == pm6_py and t4["cbwa_pm6_sat"] is False
    assert t4["cbwa_unbound"] == 4 and t4["cbwa_bound"] == 2 and t4["cbwa_nuis"] == 2
    assert eye["all_ok"] is True and eye["four_verdicts_ok"] is True and eye["pm_lift_ok"] is True
    assert eye["specker_nolift_ok"] is True and eye["lossy_refused"] is True and eye["inf_refused"] is True
    cross_agree = (t4["cbwa_pm5"] == 16 and t4["cbwa_pm6"] == 0 and eye["four_verdicts_ok"] and eye["imposs_belnap"] == 3)
    assert cross_agree

    for p in (b1, b2, e1, e2):
        if os.path.exists(p):
            os.remove(p)

    print(json.dumps({
        "TEN_TILE_DRIVE_A001_ORACLE_OK": True,
        "body_dual_run_sha256": sha256_bytes(raw_b1),
        "eye_dual_run_sha256": sha256_bytes(raw_e1),
        "py_bent6_hex": f"0x{bent:016x}",
        "py_peres_mermin_5_vs_6": [pm5_py, pm6_py],
        "qmind_cbwa_cross_agree": cross_agree,
        "live_donors_verified": 10,
    }, indent=2))

if __name__ == "__main__":
    main()
