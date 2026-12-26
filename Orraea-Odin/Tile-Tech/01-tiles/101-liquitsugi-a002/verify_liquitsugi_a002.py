"""Independent clean-room Python 3 oracle for LIQUITSUGI-A002 (Tile #101).

Verifies:
  1. Static hygiene of liquitsugi-a002/src/*.odin (0 float types, 0 `do`, 0 `/` or `%` in code)
  2. All 5 frozen donor trees untouched (liquitsugi-a001, lst-a003, paladin, quantsugi-a001, quantsugi-a002)
  3. Independent binary LKJ2 file verification on disk (magic, version, count, full-body digest, size)
  4. All L2-1..L2-3 invariants in liquitsugi-a002-results.json
"""
import hashlib
import json
import os
import re
import struct
import sys

SRC_DIR = r"C:\code land\clean-rust\Orraea-Odin\liquitsugi-a002\src"
ORRAEA_DIR = r"C:\code land\clean-rust\Orraea-Odin"
DEFAULT_JSON = r"C:\orraea-odin-target\liquitsugi-a002\liquitsugi-a002-results.json"
DEFAULT_LKJ2 = r"C:\orraea-odin-target\liquitsugi-a002\cold_journal.lkj2"

EXPECTED_DONORS = {
    r"liquitsugi-a001\src": "afcbe2df5f24b414840aded4233b60a9a4d932c822e6df8b3d04569de40dc5f1",
    r"liquid_transducer-a003\src": "6f747b60286aa43c0f1b111ebbbac00c17c56480c6dbc6f94ababece6b0b6bbc",
    r"paladin\src": "672b00cc0b780d78df0f43ee0ba97f4710867d5289687198296300b9d99e119e",
    r"quantsugi-a001\src": "c2e620ac0598c4e94fba9a2b55c34f196e6568dbd853d62380a33dc62e58963c",
    r"quantsugi-a002\src": "1b3fdbefa4ddc207a7c6cbc3ac9ed59e3b04b8966155f98b9b921b176754fff5",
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


def verify_lkj2_disk_file(path, expected_bytes, expected_entries):
    raw = open(path, "rb").read()
    assert len(raw) == expected_bytes, f"size {len(raw)} != {expected_bytes}"
    magic, ver, cnt, head_root, want_dig = struct.unpack("<IHHQQ", raw[:24])
    assert magic == 0x324A4B4C, f"bad magic {hex(magic)}"
    assert ver == 1 and cnt == expected_entries
    # Independent body digest matching lk2_bytes_digest
    body = raw[24:]
    h = (0x4C4B4A3244494753 ^ len(body)) & 0xFFFFFFFFFFFFFFFF
    for i, b in enumerate(body):
        w = b | (i << 8)
        h = ((h ^ w) * 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
        h ^= h >> 29
    assert h == want_dig, f"LKJ2 body digest mismatch {hex(h)} != {hex(want_dig)}"
    return head_root


def main():
    json_path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_JSON
    lkj2_path = sys.argv[2] if len(sys.argv) > 2 else DEFAULT_LKJ2
    verify_static_hygiene()
    verify_frozen_donors()

    data = json.load(open(json_path, "r", encoding="utf-8"))
    checks = 0

    # L2-1: Hot/Cold storage & LKJ2 disk file
    l1 = data["l2_1_hot_cold_storage"]
    assert l1["a002_hot_canvas_bytes"] < 52000
    assert l1["a001_canvas_bytes"] > l1["a002_hot_canvas_bytes"] * 9
    assert l1["sparse_lkj2_disk_bytes"] * 5 < l1["dense_entries_bytes"]
    assert l1["disk_deserialize_status"] == "OK"
    assert l1["disk_restore_ok"] is True and l1["disk_restore_slots"] >= 3
    assert l1["tamper_receipt_status"] == "ERR_BAD_DIGEST"
    assert l1["tamper_snapshot_pixel_status"] == "ERR_BAD_DIGEST"
    assert l1["tamper_in_ram_snapshot_rejected"] is True
    assert l1["disk_restored_woke_a_b_c"] == [True, True, True]
    assert l1["e8_2lane_repaired"] is True and l1["e8_illegal_16_16_rejected"] is True
    verify_lkj2_disk_file(lkj2_path, l1["sparse_lkj2_disk_bytes"], l1["journal_entries"])
    checks += 1

    # L2-2: Lifecycle & gold seams
    l2 = data["l2_2_lifecycle_and_gold_seams"]
    assert l2["wake_a_triggered"] is True and l2["wake_a_ticks"] == 64
    assert l2["wake_b_triggered"] is True and l2["wake_b_ticks"] == 64
    assert l2["wake_a_prime_triggered"] is True
    assert l2["wake_a_prime_quarantined_on_wake"] >= 2
    assert l2["wake_a_prime_gold_seams"] == 16
    assert l2["wake_a_prime_exact"] is True
    assert l2["post_edit_12x12_scribble_healed_to_new"] is True
    checks += 1

    # L2-3: Non-broad viscosity adaptation under stuck-black flicker
    v = {r["noise_pct"]: r for r in data["l2_3_viscosity_vs_a001_stuck_black_flicker"]}
    assert v[0]["a002_false_local"] == 0 and v[0]["a002_real_2x2_edit_welded"] == 4
    assert v[15]["a002_mu_q8"] > v[15]["a001_mu_q8"] and v[15]["a002_melt_bar"] >= 6
    assert v[20]["a002_mu_q8"] > v[20]["a001_mu_q8"] and v[20]["a002_melt_bar"] >= 6
    assert v[20]["a002_false_local"] < v[20]["a001_false_local"]
    assert v[25]["a002_false_local"] < v[25]["a001_false_local"]
    checks += 1

    print(f"LIQUITSUGI_A002_ORACLE_OK=True ({checks}/3 suites + LKJ2 Disk Verify + Hygiene + 5 Frozen Donors)")


if __name__ == "__main__":
    main()
