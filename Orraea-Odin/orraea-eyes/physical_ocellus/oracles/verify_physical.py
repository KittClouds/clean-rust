import argparse
import itertools
import json
import math
import pathlib
import struct

IV = [
    0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
    0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19,
]
MSG_PERM = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]


def rotr32(x, n):
    return ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF


def b3_g(s, a, b, c, d, mx, my):
    s[a] = (s[a] + s[b] + mx) & 0xFFFFFFFF
    s[d] = rotr32(s[d] ^ s[a], 16)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF
    s[b] = rotr32(s[b] ^ s[c], 12)
    s[a] = (s[a] + s[b] + my) & 0xFFFFFFFF
    s[d] = rotr32(s[d] ^ s[a], 8)
    s[c] = (s[c] + s[d]) & 0xFFFFFFFF
    s[b] = rotr32(s[b] ^ s[c], 7)


def b3_round(s, m):
    b3_g(s, 0, 4, 8, 12, m[0], m[1])
    b3_g(s, 1, 5, 9, 13, m[2], m[3])
    b3_g(s, 2, 6, 10, 14, m[4], m[5])
    b3_g(s, 3, 7, 11, 15, m[6], m[7])
    b3_g(s, 0, 5, 10, 15, m[8], m[9])
    b3_g(s, 1, 6, 11, 12, m[10], m[11])
    b3_g(s, 2, 7, 8, 13, m[12], m[13])
    b3_g(s, 3, 4, 9, 14, m[14], m[15])


def b3_compress(cv, blk, counter, blen, flags):
    m = list(struct.unpack("<16I", blk))
    s = list(cv) + IV[:4] + [counter & 0xFFFFFFFF, (counter >> 32) & 0xFFFFFFFF, blen, flags]
    for r in range(7):
        b3_round(s, m)
        if r < 6:
            m = [m[i] for i in MSG_PERM]
    return [s[i] ^ s[i + 8] for i in range(8)]


def blake3_chunk(msg: bytes) -> str:
    cv = list(IV)
    pos = 0
    blk_idx = 0
    while len(msg) - pos > 64:
        fl = 1 if blk_idx == 0 else 0
        cv = b3_compress(cv, msg[pos:pos + 64], 0, 64, fl)
        pos += 64
        blk_idx += 1
    rem = msg[pos:]
    padded = rem + b"\x00" * (64 - len(rem))
    fl = 2 | 8 | (1 if blk_idx == 0 else 0)
    words = b3_compress(cv, padded, 0, len(rem), fl)
    return struct.pack("<8I", *words).hex()


def gap_mask(a, b):
    if b <= a + 1:
        return 0
    return ((1 << (b - a - 1)) - 1) << (a + 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    d = json.loads(pathlib.Path(args.candidate).read_text(encoding="utf-8"))
    errors = []

    # 1. Struct caps
    st = d["structs"]
    if st["fossil_bed_bytes"] > 65536 or st["cell_header_bytes"] != 64 or st["ocellus_receipt_bytes"] != 64:
        errors.append(f"Struct constraint failed: {st}")

    # 2. Independent BLAKE3 vector verification
    bv = d["blake3_vectors"]
    exp_empty = "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"
    exp_abc = "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"
    exp_128 = blake3_chunk(bytes(range(128)))
    if bv["empty"] != exp_empty or bv["abc"] != exp_abc or bv["seq128"] != exp_128:
        errors.append(f"BLAKE3 mismatch: got={bv}")

    # 3. PO-G1 Galois, floor & entropy
    g1 = d["po_g1_galois"]
    if g1["header_mismatches"] != 0 or g1["fast_path_pct"] < 90.0 or not g1["simd_screen_match"]:
        errors.append(f"PO-G1 galois check failed: {g1}")
    if g1["warm_cap_enabled"] or not g1["cold_cap_enabled"]:
        errors.append("Tier subspace cap toggle mismatch")
    if g1["error_floor_viol"] != 0 or g1["entropy_viol"] != 0 or g1["entropy_max_gap"] >= 1e-13:
        errors.append("PO-G1 error floor or entropy check failed")
    fl_checked = 0
    for s in g1["error_floor_samples"]:
        s0, s1, fl, mid = s["s0"], s["s1"], s["fl"], s["mid"]
        true_opt = abs(s1 - s0) / 2.0
        if fl > true_opt or max(abs(s0 + mid), abs(s1 + mid)) < fl:
            errors.append(f"Error floor violation: {s}")
        fl_checked += 1

    # 4. PO-G2 2D product tiles + independent 35-partition 8-item parity proof
    g2 = d["po_g2_tiles_hypergraph"]
    if g2["row_major"] != [1.0, 16.0] or g2["col_major"] != [16.0, 1.0] or g2["tile_4x4"] != [4.0, 4.0]:
        errors.append(f"Tile optimality mismatch: {g2}")
    even_e = [0b01010101, 0b10100101, 0b10011001, 0b01101001, 0b10010110, 0b01100110, 0b01011010, 0b10101010]
    odd_e = [0b10010101, 0b01100101, 0b01011001, 0b10101001, 0b01010110, 0b10100110, 0b10011010, 0b01101010]
    # Check identical single & pair marginals independently
    for i in range(8):
        if sum((e >> i) & 1 for e in even_e) != sum((e >> i) & 1 for e in odd_e):
            errors.append(f"Single marginal mismatch i={i}")
        for j in range(i + 1, 8):
            pm = (1 << i) | (1 << j)
            if sum((e & pm) == pm for e in even_e) != sum((e & pm) == pm for e in odd_e):
                errors.append(f"Pair marginal mismatch ({i},{j})")
    parts = [sum(1 << i for i in comb) for comb in itertools.combinations(range(8), 4) if 0 in comb]
    assert len(parts) == 35
    def touches(edges, p):
        return sum((1 if (e & p) else 0) + (1 if (e & (~p & 0xFF)) else 0) for e in edges)
    oe = min(touches(even_e, p) for p in parts)
    oo = min(touches(odd_e, p) for p in parts)
    common = sum(1 for p in parts if touches(even_e, p) == oe and touches(odd_e, p) == oo)
    if (oe, oo, common) != (g2["opt_even_touches"], g2["opt_odd_touches"], g2["common_optima"]) or common != 0:
        errors.append(f"Parity 35-partition mismatch: py=({oe},{oo},{common}) odin={g2}")

    # 5. PO-G3 Merkle occupancy exact independent recompute (100 exported masks)
    g3 = d["po_g3_merkle"]
    if g3["occupancy_mismatches"] != 0 or g3["verify_mismatches"] != 0:
        errors.append(f"Merkle mismatches: {g3}")
    if not (not g3["hot_hit_1"] and g3["hot_hit_2"] and not g3["gen_bump_hit"] and not g3["cold_hit_1"] and not g3["cold_hit_2"] and g3["cold_rehashes"] == 16):
        errors.append(f"Cache/audit contract failed: {g3}")
    mp_checked = 0
    for s in g3["samples"]:
        m = [int(x) for x in s["m"]]
        active_leaves = [i for i in range(256) if (m[i >> 6] >> (i & 63)) & 1]
        k = len(active_leaves)
        # Recompute active nodes at internal levels l=1..7 from scratch
        lvl = {i >> 1 for i in active_leaves}
        sa = 0
        for _ in range(7):
            sa += len(lvl)
            lvl = {x >> 1 for x in lvl}
        if s["k"] != k or s["p"] != 2 + sa - k or s["hi"] != 1 + sa or s["sa"] != sa:
            errors.append(f"Merkle occupancy mismatch: py k={k}, sa={sa} vs {s}")
        mp_checked += 1

    # 6. PO-G4 Authority-aware coalescing exhaustive 2^(k-1) oracle (200 exported samples)
    g4 = d["po_g4_coalescer_regen"]
    if g4["coalesce_mismatches"] != 0 or g4["illegal_gaps_blocked"] <= 500:
        errors.append(f"Coalescer checks failed: {g4['coalesce_mismatches']}, blocked={g4['illegal_gaps_blocked']}")
    coal_checked = 0
    for idx, c in enumerate(g4["coalesce_samples"]):
        blks = c["blocks"]
        perm = int(c["perm"])
        B, lam = c["B"], c["lam"]
        best = None
        for cm in range(1 << (len(blks) - 1)):
            ok = True
            cost = 0
            rs = re = blks[0]
            for i in range(len(blks) - 1):
                if (cm >> i) & 1:
                    if gap_mask(blks[i], blks[i + 1]) & ~perm:
                        ok = False
                        break
                    re = blks[i + 1]
                else:
                    cost += lam + (re - rs + 1) * B
                    rs = re = blks[i + 1]
            if ok:
                cost += lam + (re - rs + 1) * B
                if best is None or cost < best:
                    best = cost
        if best != int(c["cost"]):
            errors.append(f"Coalesce mismatch idx={idx}: py={best} odin={c['cost']}")
        coal_checked += 1
    if not (g4["be_pos_admit"] and g4["be_neg_refused"] and g4["be_low_h_refused"] and g4["fossil_pin_overflow_refused"] and g4["ewma_flicker_switches"] == 0 and g4["ewma_aba_reactivated"]):
        errors.append("Break-Even / Fossil / EWMA invariant failed")

    # 7. PO-G5 Spider dialect
    g5 = d["po_g5_dialect"]
    if not (g5["inf_rejected"] and g5["belnap_contested"] and g5["nb2_g1_invariant"] and g5["ocellus_kind_ok"] and g5["probe_cost_billed"] == 4104):
        errors.append(f"PO-G5 dialect failed: {g5}")

    out = {
        "schema": "PHYSICAL-OCELLUS-A001-ORACLE-VERIFY-V01",
        "pass": len(errors) == 0,
        "mismatch_count": len(errors),
        "errors": errors,
        "blake3_vectors_verified": 3,
        "error_floor_samples_checked": fl_checked,
        "parity_partitions_checked": 35,
        "parity_common_optima": common,
        "multiproofs_recomputed": mp_checked,
        "coalesce_exhaustive_checked": coal_checked,
        "oracle": "Clean-room Python spec BLAKE3 + exhaustive 35-partition + exact Merkle occupancy + exhaustive 2^(k-1) authority coalescer",
    }
    pathlib.Path(args.out).write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(out, indent=2))
    if errors:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
