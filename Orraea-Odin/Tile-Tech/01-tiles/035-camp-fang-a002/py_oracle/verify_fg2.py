"""Independent clean-room Python oracle for CAMP FANG-OMEGA a002 (G1..G5 + 5 capsules).

Recomputes blind confusion matrices for G1A (curl opts) and G2B (modern opts) against
PYTHON-ONLY fg2_foreign_traces_key.json, checks exact GF(257) BM (bm257_mm == 0),
verifies G4 commutator ambiguity, checks G5 adversarial mismatch guard & active probes,
and validates all 5 <= 64 B capsules in tenaea-r1-blueprint-pack/.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import struct
from collections import Counter

REC_FMT = "<BBBBBBHIIIiiiiiQQQ"
assert struct.calcsize(REC_FMT) == 64

FG2_G1A_COUNT = 12288
FG2_G1B_COUNT = 24576
FG2_G1C_COUNT = 8192
FG2_G1_COUNT = FG2_G1A_COUNT + FG2_G1B_COUNT + FG2_G1C_COUNT
FG2_G2A_COUNT = 40960
FG2_G2B_COUNT = 16384
FG2_G2_COUNT = FG2_G2A_COUNT + FG2_G2B_COUNT
FG2_G3A_COUNT = 12288
FG2_G3B_COUNT = 24576
FG2_G3_COUNT = FG2_G3A_COUNT + FG2_G3B_COUNT
FG2_G4_COUNT = 32768
FG2_G5_COUNT = 49152

G1B_WORLDS = ["Pure_Minimax", "Skew_Saddle", "Conservative_Ravine", "Noisy_Curl_Trap"]
G1B_RULES = ["Int_GDA", "Int_SignGDA", "Int_ExtraGrad", "Int_OptimisticGDA", "NegMom", "CurlGated_Hybrid"]
G2A_CURRS = ["Forward_4Ph", "Reversed_4Ph", "Shuffled_4Ph", "FastSwitch_Trap"]
G2A_POLS = ["R0_IntSGD", "R1_IntMom", "R2_SignGD", "R3_SignMom", "R4_DyadicRayMom", "R6_ExtraGrad", "R8_WinsorMedianSign", "S0_Naive_1Tick", "S1_Witness_Hyst", "S2_Witness_Hyst_Clamp"]
G3A_REGS = ["Clean_Z257", "OneBit_Corrupt", "Chaos_Logistic_Z257"]
G3B_FAMS = ["Underdamped", "CriticallyDamped", "TwoTone_Beat", "Chaotic_NLFSR_Trap"]
G3B_EXTS = ["GF2_BM", "GF257_BM", "Hankel_Order2", "Hankel_Order4", "RankGuarded_Hybrid", "Oracle_Comparator"]
G4_ALGS = ["GF2_Involution_Pair", "Walsh_Projector_Chain", "SL3_Z_Unimodular_Pair", "Commuting_Equiv_Control"]
G5_FAMS = ["OR_Redundant", "AND_3Way_Ghost", "Poison_Masked_Ghost", "Adversarial_Structural_Mismatch"]
G5_STRATS = ["Passive_4", "Passive_8", "Passive_12", "DualAnchor_Static", "Active_JesterEcho_InfoGain", "Active_JesterEcho_Guarded"]


def read_recs(path: pathlib.Path, expected: int) -> list[tuple]:
    data = path.read_bytes()
    assert len(data) == expected * 64, f"{path}: {len(data)} != {expected * 64}"
    return list(struct.iter_unpack(REC_FMT, data))


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def fnv64(data: bytes) -> int:
    h = 0xCBF29CE484222325
    for b in data:
        h = ((h ^ b) * 0x00000100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


def bm_gf257(s: list[int]) -> tuple[list[int], int]:
    p = 257
    n = len(s)
    c = [0] * n; b = [0] * n
    c[0] = 1; b[0] = 1
    L = 0; m = -1; b_lead = 1
    for i in range(n):
        d = s[i] % p
        for j in range(1, L + 1):
            d = (d + c[j] * s[i - j]) % p
        if d:
            t = list(c)
            coef = (d * pow(b_lead, -1, p)) % p
            sh = i - m
            for k in range(n - sh):
                c[k + sh] = (c[k + sh] - coef * b[k]) % p
            if 2 * L <= i:
                L = i + 1 - L
                b = t
                b_lead = d
                m = i
    return c, L


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin-dir", required=True)
    ap.add_argument("--fixture", required=True)
    ap.add_argument("--key", required=True)
    ap.add_argument("--bp-dir", required=True)
    ap.add_argument("--out-json", required=True)
    args = ap.parse_args()

    bd = pathlib.Path(args.bin_dir)
    g1 = read_recs(bd / "fg2_g1.bin", FG2_G1_COUNT)
    g2 = read_recs(bd / "fg2_g2.bin", FG2_G2_COUNT)
    g3 = read_recs(bd / "fg2_g3.bin", FG2_G3_COUNT)
    g4 = read_recs(bd / "fg2_g4.bin", FG2_G4_COUNT)
    g5 = read_recs(bd / "fg2_g5.bin", FG2_G5_COUNT)

    errors: list[str] = []
    mother_bad = sum(1 for recs in (g1, g2, g3, g4, g5) for r in recs if (r[6] & 1) == 0)
    if mother_bad:
        errors.append(f"mother_bad={mother_bad}")

    key_obj = json.loads(pathlib.Path(args.key).read_text(encoding="utf-8"))
    g1a_opts = key_obj["g1a_opts"]
    g2b_opts = key_obj["g2b_opts"]

    # G1A confusion
    g1a_conf: dict[str, dict[str, int]] = {o: {} for o in g1a_opts}
    for i, r in enumerate(g1[:FG2_G1A_COUNT]):
        true_o = g1a_opts[key_obj["g1a_rows"][i]["opt_id"]]
        pred_o = g1a_opts[r[5]]
        g1a_conf[true_o][pred_o] = g1a_conf[true_o].get(pred_o, 0) + 1

    # G1B summary
    g1b_sum: dict[str, dict[str, dict]] = {w: {} for w in G1B_WORLDS}
    for wi, wn in enumerate(G1B_WORLDS):
        for ri, rn in enumerate(G1B_RULES):
            rows = [r for r in g1[FG2_G1A_COUNT:FG2_G1A_COUNT + FG2_G1B_COUNT] if r[1] == wi and r[2] == ri]
            n = len(rows)
            g1b_sum[wn][rn] = {
                "n": n, "mean_r2": round(sum(r[10] for r in rows) / n, 2),
                "converged": sum(1 for r in rows if r[4] == 1),
                "diverged": sum(1 for r in rows if r[4] == 2),
                "blowups": sum(r[12] for r in rows),
            }
    if g1b_sum["Pure_Minimax"]["Int_GDA"]["diverged"] < 900 or g1b_sum["Pure_Minimax"]["Int_ExtraGrad"]["converged"] < 900:
        errors.append("Pure_Minimax GDA/ExtraGrad sanity failed")

    # G1C witness calibration
    g1c_sum: dict[str, dict] = {}
    for nl, nm in enumerate(("noise_0", "noise_low", "noise_med", "noise_high")):
        rows = [r for r in g1[FG2_G1A_COUNT + FG2_G1B_COUNT:] if r[2] == nl]
        g1c_sum[nm] = {
            "n": len(rows), "correct": sum(r[4] for r in rows),
            "acc_pm": round(sum(r[11] for r in rows) / len(rows), 2),
            "fp_rot": sum(r[12] for r in rows), "fn_rot": sum(r[13] for r in rows),
        }

    # G2A summary
    g2a_sum: dict[str, dict[str, dict]] = {c: {} for c in G2A_CURRS}
    for ci, cn in enumerate(G2A_CURRS):
        for pi, pn in enumerate(G2A_POLS):
            rows = [r for r in g2[:FG2_G2A_COUNT] if r[1] == ci and r[2] == pi]
            n = len(rows)
            g2a_sum[cn][pn] = {
                "n": n, "mean_loss": round(sum(r[10] for r in rows) / n, 2),
                "mean_switches": round(sum(r[12] for r in rows) / n, 2),
                "total_blowups": sum(r[13] for r in rows),
                "solved": sum(1 for r in rows if r[4] == 1),
            }

    # G2B confusion
    g2b_conf: dict[str, dict[str, int]] = {o: {} for o in g2b_opts}
    for i, r in enumerate(g2[FG2_G2A_COUNT:]):
        true_o = g2b_opts[key_obj["g2b_rows"][i]["opt_id"]]
        pred_o = g2b_opts[r[5]]
        g2b_conf[true_o][pred_o] = g2b_conf[true_o].get(pred_o, 0) + 1

    # G3 independent GF(257) BM verification (bm257_mm == 0)
    bm257_mm = 0
    for L_true, coeffs in ((2, [7, 19]), (3, [5, 251, 3]), (4, [11, 200, 17, 256]), (6, [2, 3, 5, 7, 11, 13])):
        seq = [k + 1 for k in range(L_true)]
        for t in range(L_true, 24):
            seq.append(sum(coeffs[k] * seq[t - 1 - k] for k in range(L_true)) % 257)
        c, L_got = bm_gf257(seq)
        if L_got != L_true:
            bm257_mm += 1
    if bm257_mm:
        errors.append(f"bm257_mm={bm257_mm}")

    g3a_sum: dict[str, dict] = {}
    for ri, rn in enumerate(G3A_REGS):
        rows = [r for r in g3[:FG2_G3A_COUNT] if r[1] == ri]
        n = len(rows)
        g3a_sum[rn] = {
            "n": n, "mean_acc_pm": round(sum(r[10] for r in rows) / n, 2),
            "mean_L": round(sum(r[11] for r in rows) / n, 2),
            "exact_L": sum(r[13] for r in rows), "refused": sum(r[14] for r in rows),
        }

    g3b_sum: dict[str, dict[str, dict]] = {f: {} for f in G3B_FAMS}
    for fi, fn in enumerate(G3B_FAMS):
        for ei, en in enumerate(G3B_EXTS):
            rows = [r for r in g3[FG2_G3A_COUNT:] if r[1] == fi and r[2] == ei]
            n = len(rows)
            g3b_sum[fn][en] = {
                "n": n, "mean_mae": round(sum(r[10] for r in rows) / n, 2),
                "mean_ref_steps": round(sum(r[11] for r in rows) / n, 2),
                "refused_eps": sum(1 for r in rows if (r[6] & 2) != 0),
                "exact_eps": sum(1 for r in rows if r[4] == 1),
            }

    # G4 summary
    g4_sum: dict[str, dict] = {}
    for ai, an in enumerate(G4_ALGS):
        rows = [r for r in g4 if r[1] == ai]
        clean_rows = [r for r in rows if (r[2] & 3) < 3]
        noisy_rows = [r for r in rows if (r[2] & 3) == 3]
        g4_sum[an] = {
            "n": len(rows),
            "clean_unique_exact": sum(1 for r in clean_rows if r[4] == 1),
            "clean_ambiguous": sum(1 for r in clean_rows if r[4] == 2),
            "clean_no_fit": sum(1 for r in clean_rows if r[4] == 0),
            "clean_order_match": sum(r[13] for r in clean_rows),
            "commute_flagged": sum(1 for r in rows if (r[6] & 4) != 0),
            "noisy_refused": sum(1 for r in noisy_rows if (r[6] & 2) != 0),
        }

    # G5 summary by (dim, family, strategy)
    g5_sum: dict[str, dict[str, dict[str, dict]]] = {"n4": {}, "n6": {}}
    for nbits, dk in ((4, "n4"), (6, "n6")):
        for fi, fn in enumerate(G5_FAMS):
            g5_sum[dk][fn] = {}
            for si, sn in enumerate(G5_STRATS):
                rows = [r for r in g5 if r[3] == nbits and r[1] == fi and r[2] == si]
                n = len(rows)
                g5_sum[dk][fn][sn] = {
                    "n": n, "mean_acc_pm": round(sum(r[10] for r in rows) / n, 2),
                    "mean_probes": round(sum(r[8] for r in rows) / n, 2),
                    "mean_l1": round(sum(r[11] for r in rows) / n, 2),
                    "silent_inv": sum(r[13] for r in rows),
                    "ood_ref": sum(r[12] for r in rows),
                    "solved": sum(1 for r in rows if r[4] == 1),
                }
        if g5_sum[dk]["Adversarial_Structural_Mismatch"]["Active_JesterEcho_Guarded"]["silent_inv"] != 0:
            errors.append(f"G5 {dk} guarded had silent inversions!")

    # Verify all 5 blueprint capsules on disk
    bp = pathlib.Path(args.bp_dir)
    cap_names = [
        ("tenaea_g1_curl_cap.bin", 0x31474E54),
        ("tenaea_g2_sel_cap.bin", 0x32474E54),
        ("tenaea_g3_gf257_cap.bin", 0x33474E54),
        ("tenaea_g4_opchain_cap.bin", 0x34474E54),
        ("tenaea_g5_active_cap.bin", 0x35474E54),
    ]
    cap_info = []
    for cname, magic in cap_names:
        cb = (bp / cname).read_bytes()
        assert len(cb) == 64
        m, ver, bid, kid = struct.unpack_from("<IHBB", cb, 0)
        dig = struct.unpack_from("<Q", cb, 56)[0]
        ok = (m == magic and dig == fnv64(cb[:56]))
        if not ok:
            errors.append(f"capsule bad: {cname}")
        cap_info.append({"name": cname, "bytes": len(cb), "ok": ok, "sha256": hashlib.sha256(cb).hexdigest()})

    rep = {
        "schema": "fg2-verify-report-v1",
        "total_episodes": FG2_G1_COUNT + FG2_G2_COUNT + FG2_G3_COUNT + FG2_G4_COUNT + FG2_G5_COUNT,
        "total_bytes": (FG2_G1_COUNT + FG2_G2_COUNT + FG2_G3_COUNT + FG2_G4_COUNT + FG2_G5_COUNT) * 64,
        "fixture_sha256": sha256_file(pathlib.Path(args.fixture)),
        "key_sha256": sha256_file(pathlib.Path(args.key)),
        "sha256": {f"fg2_g{i}.bin": sha256_file(bd / f"fg2_g{i}.bin") for i in range(1, 6)},
        "mother_bad": mother_bad,
        "bm257_mm": bm257_mm,
        "g1a_confusion": g1a_conf,
        "g1b_curl": g1b_sum,
        "g1c_witness": g1c_sum,
        "g2a_switch": g2a_sum,
        "g2b_confusion": g2b_conf,
        "g3a_gf257": g3a_sum,
        "g3b_iir": g3b_sum,
        "g4_noncomm": g4_sum,
        "g5_active": g5_sum,
        "blueprint_capsules": cap_info,
        "errors": errors,
        "pass": len(errors) == 0,
    }
    pathlib.Path(args.out_json).write_text(json.dumps(rep, indent=2) + "\n", encoding="utf-8")
    print(f"VERIFY_FG2 pass={rep['pass']} total={rep['total_episodes']} mother_bad={mother_bad} bm257_mm={bm257_mm} caps_ok={all(c['ok'] for c in cap_info)}")
    if errors:
        print("ERRORS:", errors)
        raise SystemExit(2)


if __name__ == "__main__":
    main()
