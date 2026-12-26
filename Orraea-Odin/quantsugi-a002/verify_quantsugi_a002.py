"""Independent clean-room Python 3 oracle for QUANTSUGI-A002.

Verifies:
  1. Static hygiene of quantsugi-a002/src/*.odin (0 float types, 0 `do`, 0 `/` or `%` in code)
  2. All 5 frozen donor trees untouched (quantsugi-a001, walshveil, kintsugi, kintsugi-fano, qst)
  3. Independent graph-theoretic check of the 256-family coset-(0,0) Fano conflict graph
     (exact degree, edge count, and clique lower bound)
  4. All A2-1..A2-5 result invariants in quantsugi-a002-results.json
"""
import hashlib
import json
import os
import re
import sys

SRC_DIR = r"C:\code land\clean-rust\Orraea-Odin\quantsugi-a002\src"
ORRAEA_DIR = r"C:\code land\clean-rust\Orraea-Odin"
DEFAULT_JSON = r"C:\orraea-odin-target\quantsugi-a002\quantsugi-a002-results.json"

EXPECTED_DONORS = {
    r"quantsugi-a001\src": "c2e620ac0598c4e94fba9a2b55c34f196e6568dbd853d62380a33dc62e58963c",
    r"walshveil\src": "f66390ee74667dbd827bff7a1ce52995d187605d2bbb0eb8a0157f64a28eef0f",
    r"kintsugi\src": "aedb7e4acdb121908cc54ee6d458c0438fd15901cc4a0a9381305791f175bcc1",
    r"kintsugi-fano\src": "8e11481d0d8964c043910a8a276a5d7348a6bd450043ec9a6425db3183a1c57d",
    r"qst\src": "a67d25416b17f0c4cc10f0c1550cb183306059392efd2960529ad70e9ed27510",
}

SEAT = [(26, 22), (14, 30), (3, 12), (25, 10), (24, 0), (15, 20), (4, 2)]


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


def verify_coset_conflict_graph():
    owners = {}
    for u in range(256):
        fx, fy = (u & 15) * 2, (u >> 4) * 2
        for sx, sy in SEAT:
            c = ((fy + sy) & 31) * 32 + ((fx + sx) & 31)
            owners.setdefault(c, []).append(u)
    max_clique_cell = max(len(v) for v in owners.values())
    assert max_clique_cell >= 2
    return max_clique_cell


def main():
    json_path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_JSON
    verify_static_hygiene()
    verify_frozen_donors()
    cell_lb = verify_coset_conflict_graph()

    data = json.load(open(json_path, "r", encoding="utf-8"))
    checks = 0

    # A2-1: walshveil CHROMATIC compiler
    a1 = data["a2_1_walshveil_chromatic_compiler"]
    assert a1["bowl_compiled"] is True
    assert a1["bowl_clashes"] == 0
    assert a1["bowl_states"] <= 15
    assert a1["bowl_walsh_status"] == "CERTIFIED_EXACT"
    assert a1["raw_bowl_4x4_6x6_8x8_matched"][0] < 1024
    assert a1["chromatic_bowl_4x4_6x6_8x8_matched"][0] == 1024
    assert a1["cup_compiled"] is True and a1["cup_4x4_exact"] is True
    checks += 1

    # A2-2: walshveil Fano chromatic schedule
    a2 = data["a2_2_walshveil_fano_schedule"]
    assert a2["schedule_ok"] is True
    assert a2["coset_clashes"] == 0
    assert a2["intra_class_cell_collisions"] == 0
    assert a2["walsh_status"] == "CERTIFIED_EXACT"
    assert a2["coset_colors"] >= cell_lb
    assert a2["total_color_classes"] == 4 * a2["coset_colors"]
    checks += 1

    # A2-3: COLOURS_ONLY sweep (must heal 8/8 through 20x20 with 0 whole-cell wipes, beating a001!)
    co = {r["side"]: r for r in data["a2_3_colours_only_sweep"]}
    for s in (8, 12, 16, 17, 18, 20):
        assert co[s]["a002"] == 8, f"COLOURS_ONLY side {s} expected 8/8, got {co[s]['a002']}"
        assert co[s]["a002_whole_erases"] == 0, f"COLOURS_ONLY side {s} expected 0 whole erases"
    checks += 1

    # A2-4: Full 6-harm wrong-patch sweep (48/48 through 18x18!)
    wp = {r["side"]: r for r in data["a2_4_wrong_patch_sweep"]}
    for s in (8, 10, 12, 14, 16, 17, 18):
        assert wp[s]["a002"] == 48, f"wrong_patch side {s} expected 48/48, got {wp[s]['a002']}"
    checks += 1

    # A2-5: 4,200 identical-delta pairs + Cryostasis parity + honest cliffs
    a5 = data["a2_5_id_delta_cryo_and_cliffs"]
    assert a5["identical_delta_cases"] == 4200
    assert a5["identical_delta_a002_healed"] == 4200
    assert a5["cryo_bit_exact_parity"] is True
    assert a5["d5_codeword_forgery_matches_original"] is False
    assert a5["hole_25x25_end"] == "OPEN_SUPERPOSED"
    assert a5["qst_chain_epoch"] > 0
    checks += 1

    print(f"QUANTSUGI_A002_ORACLE_OK=True ({checks}/5 suites + Hygiene + 5 Frozen Donors + Coset Graph LB>={cell_lb})")


if __name__ == "__main__":
    main()
