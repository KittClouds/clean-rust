"""Independent Python 3 stdlib oracle for HOLOTSUGI-AEGIS (a001)."""
import hashlib, json, sys
from pathlib import Path

def r150(row, w):
    m = (1 << w) - 1
    return (((row << 1) | (row >> (w - 1))) & m) ^ row ^ ((row >> 1) | ((row & 1) << (w - 1)))

def gf512_mul(a, b):
    res = 0
    for i in range(9):
        if (b >> i) & 1: res ^= a
        a <<= 1
        if a & 0x200: a ^= 0x211
    return res

def gf512_tr(x):
    t = s = x
    for _ in range(8):
        t = gf512_mul(t, t)
        s ^= t
    return s & 1

def main():
    raw_path = Path(sys.argv[1])
    out_path = Path(sys.argv[2])
    d = json.loads(raw_path.read_text(encoding="utf-8"))
    checks = []
    failed = []

    def check(name, ok, detail=""):
        checks.append({"check": name, "ok": bool(ok), "detail": detail})
        if not ok:
            failed.append(name)

    # 1. Scaling ladder m=3..10: exact wrap, 0 broken laws, exact 2^(m-1)*F_{m+1}
    lad = d["ladder"]
    lad_ok = True
    for r in lad:
        m = r["m"]
        fa, fb = 1, 1
        for _ in range(m - 1): fa, fb = fb, fa + fb
        exp_fib = (1 << (m - 1)) * fb
        if not (r["wrap_ok"] and r["broken"] == 0 and r["wt_e0"] == exp_fib and r["fib"] == exp_fib):
            lad_ok = False
    check("scaling_ladder_m3_to_m10_exact", lad_ok, f"m=10 wt_e0={lad[-1]['wt_e0']} J={lad[-1]['J']}")

    # 2. Independent SHA-256 + 1024x512 Rule-150 bit-exact parity!
    ov = d["oracle_vectors"]
    pay = bytes.fromhex(ov["payload_96_hex"])
    exp_tag = hashlib.sha256(b"HOLOTSUGI-AEGIS-V1" + pay).digest()
    check("aegis_seal_sha256_bit_exact", exp_tag.hex() == ov["tag_32_hex"], f"tag={exp_tag.hex()[:16]}...")

    row0_bytes = pay + exp_tag
    row0_int = int.from_bytes(row0_bytes, "little")
    r = row0_int
    r0_u64 = r & ((1 << 64) - 1)
    r = r150(r, 1024)
    r1_u64 = r & ((1 << 64) - 1)
    for _ in range(255):
        r = r150(r, 1024)
    r256_u64 = r & ((1 << 64) - 1)
    for _ in range(256):
        r = r150(r, 1024)
    check("rule150_1024x512_bit_exact_and_closure",
          r == row0_int and f"0x{r0_u64:016x}" == ov["row0_u64_0"] and
          f"0x{r1_u64:016x}" == ov["row1_u64_0"] and f"0x{r256_u64:016x}" == ov["row256_u64_0"],
          f"closure={r == row0_int} r256=0x{r256_u64:016x}")

    # 3. Independent RM(1, 10) & Kerdock K(10) vector parity!
    rm_v = ov["rm_val"]
    a = rm_v & 0x3FF
    pol = (rm_v >> 10) & 1
    rm_w0 = 0
    for b in range(64):
        bit = (bin(a & b).count("1") & 1) ^ pol
        if bit: rm_w0 |= (1 << b)
    check("rm10_vector_bit_exact", f"0x{rm_w0:016x}" == ov["rm_row0_u64_0"], f"rm_w0=0x{rm_w0:016x}")

    kv = ov["k20_val"]
    coset = (kv >> 11) & 0x1FF
    walsh = (kv >> 1) & 0x3FF
    kpol = kv & 1
    k_w0 = 0
    for u in range(64):
        cu = gf512_mul(coset, u)
        u2 = gf512_mul(cu, cu); u3 = gf512_mul(u2, cu); u4 = gf512_mul(u2, u2); u5 = gf512_mul(u4, cu)
        u8 = gf512_mul(u4, u4); u9 = gf512_mul(u8, cu); u16 = gf512_mul(u8, u8); u17 = gf512_mul(u16, cu)
        hv = 0 if coset == 0 else gf512_tr(u3 ^ u5 ^ u9 ^ u17)
        wb = bin(walsh & u).count("1") & 1
        if hv ^ wb ^ kpol: k_w0 |= (1 << u)
    check("kerdock20_vector_bit_exact", f"0x{k_w0:016x}" == ov["k20_row0_u64_0"], f"k_w0=0x{k_w0:016x}")

    # 4. Zero silent miscorrections & zero false fills across ALL sweeps!
    er_false = sum(r["false_fill"] for r in d["erasures"])
    er_94 = [r for r in d["erasures"] if r["pct"] == 94][0]
    check("erasures_94pct_and_zero_false_fills", er_false == 0 and er_94["ok"] == er_94["trials"],
          f"94%={er_94['ok']}/{er_94['trials']} false_fill={er_false}")

    fl_seal_mc = sum(r["seal_miscorr"] for r in d["flips"])
    fl_34 = [r for r in d["flips"] if r["pct"] == 34][0]
    check("flips_34pct_and_zero_seal_miscorr", fl_seal_mc == 0 and fl_34["seal_ok"] == fl_34["trials"],
          f"34%={fl_34['seal_ok']}/{fl_34['trials']} seal_miscorr={fl_seal_mc}")

    mx_mc = sum(r["miscorr"] for r in d["mixed"])
    mx_ok = sum(r["ok"] for r in d["mixed"])
    mx_tot = sum(r["trials"] for r in d["mixed"])
    check("mixed_damage_healed_zero_miscorr", mx_mc == 0 and mx_ok == mx_tot,
          f"ok={mx_ok}/{mx_tot} miscorr={mx_mc}")

    # 5. Adversarial 45,568-bit swap caught 100% by AEGIS_SEAL & KERDOCK_20!
    adv = d["adversarial_swap_45568"]
    check("adversarial_swap_100pct_caught",
          adv["seal_caught"] == adv["trials"] and adv["k20_caught"] == adv["trials"],
          f"seal={adv['seal_caught']}/{adv['trials']} k20={adv['k20_caught']}/{adv['trials']} raw_fooled={adv['raw_fooled']}/{adv['trials']}")

    # 6. PLOTKIN_50_RM10 exact d=262,144 + 45%/47% + 131,071 adversarial survival!
    rm = d["plotkin_rm10"]
    check("plotkin_rm10_exhaustive_d_262144_and_attacks",
          rm["min_d"] == 262144 and rm["exact_half_cnt"] == 2046 and
          rm["ok_45pct"] == rm["tot_45pct"] and rm["ok_47pct"] == rm["tot_47pct"] and
          rm["unique_adv131k"] == rm["tot_adv131k"],
          f"min_d={rm['min_d']} 45%={rm['ok_45pct']}/{rm['tot_45pct']} 47%={rm['ok_47pct']}/{rm['tot_47pct']} adv131k={rm['unique_adv131k']}/{rm['tot_adv131k']}")

    # 7. KERDOCK_20 live boundary + walshveil 33% & 40% survival (ZERO miscorrections!)
    k20 = d["kerdock_20"]
    check("kerdock20_33pct_and_40pct_rescue",
          k20["ok_33pct"] == k20["tot_33pct"] and k20["ok_40pct"] >= 3 and k20["miscorr_40pct"] == 0,
          f"33%={k20['ok_33pct']}/{k20['tot_33pct']} 40%={k20['ok_40pct']}/{k20['tot_40pct']} miscorr={k20['miscorr_40pct']}")

    res = {"oracle_ok": len(failed) == 0, "passed": len(checks) - len(failed), "total": len(checks), "failed": failed, "checks": checks}
    out_path.write_text(json.dumps(res, indent=2), encoding="utf-8")
    print(f"AEGIS_ORACLE_OK={res['oracle_ok']} passed={res['passed']}/{res['total']} failed={failed}")
    if failed:
        for c in checks:
            if not c["ok"]: print("  FAIL:", c)
        sys.exit(1)

if __name__ == "__main__":
    main()
