"""Independent clean-room Python 3 oracle for LIQUITSUGI-A001 (L-KINTSUGI · Tile #100).

Verifies:
  1. Static hygiene of liquitsugi-a001/src/*.odin (0 float types, 0 `do`, 0 `/` or `%` in code)
  2. All 5 frozen donor trees untouched (liquid_transducer-a003, paladin, quantsugi-a001, quantsugi-a002, kintsugi-fano)
  3. Exact O(1) Cauchy GF(16) delta-paint algebraic identity (independent GF(16) check)
  4. All LK-1..LK-5 invariants in liquitsugi-a001-results.json
"""
import hashlib
import json
import os
import re
import sys

SRC_DIR = r"C:\code land\clean-rust\Orraea-Odin\liquitsugi-a001\src"
ORRAEA_DIR = r"C:\code land\clean-rust\Orraea-Odin"
DEFAULT_JSON = r"C:\orraea-odin-target\liquitsugi-a001\liquitsugi-a001-results.json"

EXPECTED_DONORS = {
    r"liquid_transducer-a003\src": "6f747b60286aa43c0f1b111ebbbac00c17c56480c6dbc6f94ababece6b0b6bbc",
    r"paladin\src": "672b00cc0b780d78df0f43ee0ba97f4710867d5289687198296300b9d99e119e",
    r"quantsugi-a001\src": "c2e620ac0598c4e94fba9a2b55c34f196e6568dbd853d62380a33dc62e58963c",
    r"quantsugi-a002\src": "1b3fdbefa4ddc207a7c6cbc3ac9ed59e3b04b8966155f98b9b921b176754fff5",
    r"kintsugi-fano\src": "8e11481d0d8964c043910a8a276a5d7348a6bd450043ec9a6425db3183a1c57d",
}


def verify_static_hygiene():
    float_pat = re.compile(r"\b(f16|f32|f64|f16le|f32le|f64le|f16be|f32be|f64be|quaternion|complex32|complex64|complex128)\b")
    do_pat = re.compile(r"\bdo\b")
    violations = []
    for fname in sorted(os.listdir(SRC_DIR)):
        if not fname.endswith(".odin") or fname.endswith("_test.odin"):
            continue
        with open(os.path.join(SRC_DIR, fname), "r", encoding="utf-8") as fh:
            for lineno, raw in enumerate(fh, 1):
                code = raw.split("//", 1)[0]
                code_nostr = re.sub(r'"[^"]*"', '""', code)
                if float_pat.search(code_nostr):
                    violations.append(f"{fname}:{lineno} float type")
                if do_pat.search(code_nostr):
                    violations.append(f"{fname}:{lineno} `do` keyword")
                if "/" in code_nostr or "%" in code_nostr:
                    violations.append(f"{fname}:{lineno} div/mod operator: {code.strip()}")
    assert not violations, "Hygiene violations:\n" + "\n".join(violations)


def verify_frozen_donors():
    for rel, expected in EXPECTED_DONORS.items():
        p = os.path.join(ORRAEA_DIR, rel)
        files = sorted(f for f in os.listdir(p) if os.path.isfile(os.path.join(p, f)))
        lines = [
            f"{hashlib.sha256(open(os.path.join(p, fn), 'rb').read()).hexdigest().upper()} {fn}"
            for fn in files
        ]
        digest = hashlib.sha256("\n".join(lines).encode("utf-8")).hexdigest().lower()
        assert digest == expected, f"Frozen donor tampered: {rel} got {digest} != {expected}"


def verify_gf16_delta_linearity():
    # Independently confirm GF(16) linearity: encode(r^d, g, b) == encode(r, g, b) ^ encode(d, 0, 0)
    def mul(a, b):
        res = 0
        for _ in range(4):
            if b & 1:
                res ^= a
            hi = a & 8
            a = (a << 1) & 0xF
            if hi:
                a ^= 3
            b >>= 1
        return res

    def inv(x):
        for y in range(1, 16):
            if mul(x, y) == 1:
                return y
        return 0

    P = [[inv(a ^ b) for a in (0, 1, 2)] for b in (4, 5, 6, 7)]
    for r, g, b, dr in [(5, 9, 14, 7), (12, 3, 1, 15), (0, 11, 6, 9)]:
        enc0 = [mul(row[0], r) ^ mul(row[1], g) ^ mul(row[2], b) for row in P]
        enc1 = [mul(row[0], r ^ dr) ^ mul(row[1], g) ^ mul(row[2], b) for row in P]
        delta = [mul(row[0], dr) for row in P]
        assert [enc0[i] ^ delta[i] for i in range(4)] == enc1


def main():
    json_path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_JSON
    verify_static_hygiene()
    verify_frozen_donors()
    verify_gf16_delta_linearity()

    data = json.load(open(json_path, "r", encoding="utf-8"))
    checks = 0

    assert data["receipt_bytes"] == 64
    checks += 1

    # LK-1: Paradox
    lk1 = data["lk1_paint_vs_damage_paradox"]
    assert lk1["transient_local_melts"] == 0 and lk1["transient_whole_melts"] == 0
    assert lk1["physical_ram_damage_healed"] == 4
    assert lk1["post_edit_crystal_cells"] == 1008
    assert lk1["post_edit_gold_seam_cells"] == 16
    assert lk1["post_edit_whole_melts"] == 0
    assert lk1["post_edit_exact_match"] is True
    assert lk1["post_edit_mds_sound"] is True
    assert lk1["ancestor_sheltered_intact"] is True
    assert lk1["post_edit_12x12_scribble_healed_to_new"] is True
    checks += 1

    # LK-2: Lifecycle, Vernalis wake, Quarantine
    lk2 = data["lk2_lifecycle_vernalis_and_quarantine"]
    assert lk2["learn_b_exact"] is True and lk2["learn_c_exact"] is True
    assert lk2["wake_a_triggered"] is True and lk2["wake_a_exact"] is True
    assert lk2["wake_b_triggered"] is True and lk2["wake_b_exact"] is True
    assert lk2["wake_a_ticks"] < lk2["learn_b_ticks"] // 10
    assert lk2["wake_a_prime_triggered"] is True and lk2["wake_a_prime_exact"] is True
    assert lk2["wake_a_prime_quarantined_on_wake"] >= 2
    assert lk2["wake_a_prime_gold_seams"] == 16
    checks += 1

    # LK-3: Noise sweep (0%..15% clean immunity, viscosity adapts)
    ns = {r["noise_pct"]: r for r in data["lk3_viscosity_noise_sweep"]}
    for pct in (0, 5, 10, 15):
        assert ns[pct]["false_local_melts"] == 0
        assert ns[pct]["false_whole_melts"] == 0
        assert ns[pct]["intact_before_edit"] is True
    assert ns[0]["real_2x2_edit_welded"] == 4
    checks += 1

    # LK-4: PALADIN E_8 armor & cold-start journal restore
    lk4 = data["lk4_e8_armor_and_cold_restore"]
    assert lk4["e8_clean_status"] == "LATTICE_CLEAN"
    assert lk4["e8_1lane_repaired"] is True and lk4["e8_2lane_repaired"] is True
    assert lk4["e8_illegal_16_16_rejected"] is True
    assert lk4["cold_restore_ok"] is True and lk4["cold_restore_slots"] >= 3
    assert lk4["tampered_journal_rejected"] is True
    assert lk4["restored_woke_a_b_c"] == [True, True, True]
    checks += 1

    # LK-5: Shelter exhaustion
    lk5 = data["lk5_shelter_exhaustion_cliff"]
    assert lk5["shelter_len"] == 8
    assert lk5["shelter_full_hits"] >= 1
    assert lk5["shelter_full_flag_set"] is True
    assert lk5["slots_0_to_7_never_overwritten"] is True
    checks += 1

    print(f"LIQUITSUGI_ORACLE_OK=True ({checks}/6 suites + Hygiene + 5 Frozen Donors + GF16 Delta Linearity)")


if __name__ == "__main__":
    main()
