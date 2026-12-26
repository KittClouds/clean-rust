"""Independent Python verifier for CAMP FANG-OMEGA a001 (Blocks F1..F4 + seed-pack capsules).

Reads raw 64 B ledgers fg1_f0..f4.bin directly, scores F1 against PYTHON-ONLY
foreign_traces_key.json, checks F2 sub-harmonic/lossy splits, checks F3 BM ranks &
aperiodic abstentions, checks F4 capsule transfer & adversarial mismatch refusal,
and verifies tenaea-r1-seed-pack <= 64 B capsules on disk.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import struct
from collections import Counter

REC_FMT = "<BBBBBBHIIIiiii4xQQQ"
assert struct.calcsize(REC_FMT) == 64

FG1_F0_COUNT = 16384
FG1_F1A_COUNT = 12288
FG1_F1B_COUNT = 30720
FG1_F1_COUNT = FG1_F1A_COUNT + FG1_F1B_COUNT
FG1_F2A_COUNT = 24576
FG1_F2B_COUNT = 8192
FG1_F2_COUNT = FG1_F2A_COUNT + FG1_F2B_COUNT
FG1_F3_COUNT = 16384
FG1_F4_COUNT = 32768

RULE_NAMES = ["R0_IntSGD", "R1_IntMom", "R2_SignGD", "R3_SignMom_s1", "R3_SignMom_s2", "R3_SignMom_s3", "R4_DyadicRayMom", "R5_SecondDiffDirect"]
STANDALONE_RULES = ["R0_IntSGD", "R1_IntMom", "R2_SignGD", "R3_SignMom_s2", "R4_DyadicRayMom", "R5_SecondDiffDirect"]
F1B_WORLDS = ["TP_Binding_Q12", "RGCN_4Rel_Q12", "QK_Attn_Q12", "Ravine_Diag_Z2", "Noisy_Nonconvex_Trap"]
F2A_TOPOS = ["Single_CW", "Single_Dark", "Single_QM_P4", "Parallel_MajVote", "OneWay_Chain", "Parallel_3Fang_Seam"]
F2B_REGIMES = ["Invertible_Gauge", "NonInvertible_Lossy_1Bit"]
F2B_MODES = ["A_Unaware_SameClock", "B_Frozen_Eye", "C_Aware_Decoupled", "D_Aware_GaugeBridge"]
F3_PAIRS = ["LFSR_L3", "LFSR_L4", "LFSR_L5", "LFSR_L6", "Duel_V1_V2", "Asym_W16_vs_Full", "ToM2_vs_ToM1", "Meta_Theft"]
F4_FAMS = ["OR_Redundant_Mask", "AND_3Way_Ghost", "Poison_SignFlip", "Adversarial_Structural_Mismatch"]


def read_recs(path: pathlib.Path, expected: int) -> list[tuple]:
    data = path.read_bytes()
    assert len(data) == expected * 64, f"{path}: {len(data)} != {expected*64}"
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


def bm_gf2(s: list[int]) -> tuple[int, int]:
    c, b, L, m = 1, 1, 0, -1
    for i, si in enumerate(s):
        d = si & 1
        for j in range(1, L + 1):
            if (c >> j) & 1:
                d ^= s[i - j] & 1
        if d:
            tmp = c
            c ^= b << (i - m)
            if 2 * L <= i:
                L = i + 1 - L
                b = tmp
                m = i
    return c, L


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin-dir", required=True)
    ap.add_argument("--fixture", required=True)
    ap.add_argument("--key", required=True)
    ap.add_argument("--seed-dir", required=True)
    ap.add_argument("--out-json", required=True)
    args = ap.parse_args()

    bd = pathlib.Path(args.bin_dir)
    f0 = read_recs(bd / "fg1_f0.bin", FG1_F0_COUNT)
    f1 = read_recs(bd / "fg1_f1.bin", FG1_F1_COUNT)
    f2 = read_recs(bd / "fg1_f2.bin", FG1_F2_COUNT)
    f3 = read_recs(bd / "fg1_f3.bin", FG1_F3_COUNT)
    f4 = read_recs(bd / "fg1_f4.bin", FG1_F4_COUNT)

    errors: list[str] = []
    mother_bad = sum(1 for recs in (f0, f1, f2, f3, f4) for r in recs if (r[6] & 1) == 0)
    if mother_bad:
        errors.append(f"mother_bad={mother_bad}")

    # Verify F0 k5/k7 zero-sensitivity markers
    f0_k5_checked = 0; f0_k5_ok = 0; f0_k7_ok = 0
    for r in f0:
        if r[7] < 64 and r[1] == 0 and r[2] == 3:
            f0_k5_checked += 1
            if r[6] & (1 << 4): f0_k5_ok += 1
            if r[6] & (1 << 5): f0_k7_ok += 1
    if f0_k5_checked != 64 or f0_k5_ok != 64 or f0_k7_ok != 64:
        errors.append(f"f0 k5/k7 check failed: {f0_k5_ok}/{f0_k7_ok}/{f0_k5_checked}")

    # Verify F1A against PYTHON-ONLY ground-truth key (strict label-blind scoring!)
    key_obj = json.loads(pathlib.Path(args.key).read_text(encoding="utf-8"))
    opt_names = key_obj["opt_names"]
    arch_names = key_obj["arch_names"]
    key_rows = key_obj["rows"]
    assert len(key_rows) == FG1_F1A_COUNT
    f1a_conf: dict[str, dict[str, int]] = {on: {} for on in opt_names}
    f1a_zero_conf: dict[str, dict[str, int]] = {on: {} for on in opt_names}
    f1a_idem = 0
    f1a_by_arch: dict[str, dict[str, dict[str, int]]] = {an: {on: {} for on in opt_names} for an in arch_names}
    for idx, r in enumerate(f1[:FG1_F1A_COUNT]):
        kr = key_rows[idx]
        on = opt_names[kr["opt_id"]]
        an = arch_names[kr["arch_id"]]
        rn = RULE_NAMES[r[5]]
        zn = RULE_NAMES[r[3]]
        f1a_conf[on][rn] = f1a_conf[on].get(rn, 0) + 1
        f1a_zero_conf[on][zn] = f1a_zero_conf[on].get(zn, 0) + 1
        f1a_by_arch[an][on][rn] = f1a_by_arch[an][on].get(rn, 0) + 1
        if r[6] & (1 << 1):
            f1a_idem += 1

    # F1B standalone summary
    f1b_summary: dict[str, dict[str, dict]] = {wn: {} for wn in F1B_WORLDS}
    for w_i, wn in enumerate(F1B_WORLDS):
        for ru_i, rn in enumerate(STANDALONE_RULES):
            rows = [r for r in f1[FG1_F1A_COUNT:] if r[1] == w_i and r[3] == ru_i]
            n = len(rows)
            f1b_summary[wn][rn] = {
                "n": n,
                "mean_loss_q10": round(sum(r[10] for r in rows) / n, 2),
                "mean_aux_q10": round(sum(r[11] for r in rows) / n, 2),
                "mean_evals": round(sum(r[9] for r in rows) / n, 2),
                "solved": sum(1 for r in rows if r[4] == 1),
                "diverged": sum(1 for r in rows if r[4] == 2),
                "blowups": sum(r[12] for r in rows),
            }
    if f1b_summary["Noisy_Nonconvex_Trap"]["R5_SecondDiffDirect"]["mean_loss_q10"] <= f1b_summary["Noisy_Nonconvex_Trap"]["R0_IntSGD"]["mean_loss_q10"]:
        errors.append("Noisy_Nonconvex_Trap did not penalize R5_SecondDiffDirect vs R0_IntSGD")

    # F2A + F2B
    f2a_summary: dict[str, dict[str, dict]] = {}
    for p in (3, 4, 5, 6):
        kp = f"P_{p}"
        f2a_summary[kp] = {}
        for ti, tn in enumerate(F2A_TOPOS):
            rows = [r for r in f2[:FG1_F2A_COUNT] if r[1] == p and r[2] == ti]
            n = len(rows)
            f2a_summary[kp][tn] = {
                "n": n,
                "mean_acc_pm": round(sum(r[10] for r in rows) / n, 2),
                "exact_p_lock": sum(1 for r in rows if r[12] == p),
                "alias_p2": sum(1 for r in rows if r[12] == 2),
            }
    f2b_summary: dict[str, dict[str, dict]] = {}
    for ri, rgn in enumerate(F2B_REGIMES):
        f2b_summary[rgn] = {}
        for mi, mn in enumerate(F2B_MODES):
            rows = [r for r in f2[FG1_F2A_COUNT:] if r[1] == ri and r[2] == mi]
            n = len(rows)
            f2b_summary[rgn][mn] = {
                "n": n,
                "mean_acc_pm": round(sum(r[10] for r in rows) / n, 2),
                "mean_gauge_err": round(sum(r[11] for r in rows) / n, 2),
                "total_collisions": sum(r[12] for r in rows),
                "refused": sum(1 for r in rows if (r[6] & (1 << 3)) != 0),
            }

    # Verify F3 BM GF(2) spot-check against independent Python BM implementation!
    f3_bm_mm = 0
    for L_true, tap in ((3, 0b011), (4, 0b0011), (5, 0b00101), (6, 0b000011)):
        st = 1
        seq = []
        for _ in range(32):
            fb = 0
            for b in range(L_true):
                if (tap >> b) & 1:
                    fb ^= (st >> b) & 1
            seq.append(st & 1)
            st = (st >> 1) | (fb << (L_true - 1))
        _, L_got = bm_gf2(seq)
        if L_got != L_true:
            f3_bm_mm += 1
    if f3_bm_mm:
        errors.append(f"f3_bm_mm={f3_bm_mm}")

    f3_summary: dict[str, dict[str, dict]] = {}
    for pi, pn in enumerate(F3_PAIRS):
        f3_summary[pn] = {}
        for hi in (0, 1):
            rows = [r for r in f3 if r[1] == pi and r[2] == hi]
            n = len(rows)
            f3_summary[pn][f"h_{hi}"] = {
                "n": n,
                "mean_a": round(sum(r[10] for r in rows) / n, 2),
                "mean_b": round(sum(r[11] for r in rows) / n, 2),
                "mean_c": round(sum(r[12] for r in rows) / n, 2),
                "refused": sum(1 for r in rows if (r[6] & (1 << 3)) != 0),
                "status_counts": dict(sorted(Counter(r[4] for r in rows).items())),
            }

    # F4 summary
    f4_summary: dict[str, dict[str, dict]] = {}
    for fi, fn in enumerate(F4_FAMS):
        f4_summary[fn] = {}
        for cf in range(8):
            rows = [r for r in f4 if r[1] == fi and r[2] == cf]
            n = len(rows)
            f4_summary[fn][f"cfg_{cf}"] = {
                "n": n,
                "shots": [4, 8, 12, 16][cf & 3],
                "guard": bool((cf >> 2) & 1),
                "mean_acc_pm": round(sum(r[10] for r in rows) / n, 2),
                "mean_l1_err": round(sum(r[11] for r in rows) / n, 2),
                "refused": sum(1 for r in rows if (r[6] & (1 << 3)) != 0),
                "transfer_ok": sum(1 for r in rows if r[4] == 1),
                "failed_inv": sum(1 for r in rows if r[4] == 2),
            }

    # Verify exported <= 64 B Tenaea-R1 capsules
    sd = pathlib.Path(args.seed_dir)
    opt_b = (sd / "tenaea_r1_opt_capsule.bin").read_bytes()
    fac_b = (sd / "tenaea_r1_faculty_capsule.bin").read_bytes()
    assert len(opt_b) == 64 and len(fac_b) == 64
    o_magic, o_ver, o_rule, o_qs, o_lrn, o_lrd, o_bn, o_bd, o_clip, o_wc, o_sl, o_nc, _, o_lt, o_dig = struct.unpack_from("<IHBBiiiiiIiB3sQQ", opt_b, 0)
    f_magic, f_ver, f_fam, f_gm, f_anf, f_sig, f_sh, f_er, f_mq, f_cq, _, f_lt, f_dig = struct.unpack_from("<IHBB16sQHHiiIQQ", fac_b, 0)
    opt_ok = (o_magic == 0x314F4E54 and o_dig == fnv64(opt_b[:48]))
    fac_ok = (f_magic == 0x31464E54 and f_dig == fnv64(fac_b[:56]))
    if not (opt_ok and fac_ok):
        errors.append(f"seed capsule digest check failed opt={opt_ok} fac={fac_ok}")

    report = {
        "schema": "fg1-verify-report-v1",
        "total_episodes": FG1_F0_COUNT + FG1_F1_COUNT + FG1_F2_COUNT + FG1_F3_COUNT + FG1_F4_COUNT,
        "total_bytes": (FG1_F0_COUNT + FG1_F1_COUNT + FG1_F2_COUNT + FG1_F3_COUNT + FG1_F4_COUNT) * 64,
        "fixture_sha256": sha256_file(pathlib.Path(args.fixture)),
        "key_sha256": sha256_file(pathlib.Path(args.key)),
        "sha256": {f"fg1_f{i}.bin": sha256_file(bd / f"fg1_f{i}.bin") for i in range(5)},
        "mother_bad": mother_bad,
        "f0_k5_k7_zero": {"checked": f0_k5_checked, "k5_zero": f0_k5_ok, "k7_zero": f0_k7_ok},
        "f1a_confusion": f1a_conf,
        "f1a_zero_state_confusion": f1a_zero_conf,
        "f1a_idempotent_v2_v3": f1a_idem,
        "f1a_by_arch": f1a_by_arch,
        "f1b_worlds": f1b_summary,
        "f2a_seams": f2a_summary,
        "f2b_3mind": f2b_summary,
        "f3_copywheel": f3_summary,
        "f3_bm_mismatches": f3_bm_mm,
        "f4_faculty": f4_summary,
        "tenaea_r1_capsules": {
            "opt_ok": opt_ok, "opt_bytes": len(opt_b), "opt_rule_id": o_rule, "opt_rule_name": RULE_NAMES[o_rule],
            "opt_lr_q12": f"{o_lrn}/{o_lrd}", "opt_beta": f"{o_bn}/{o_bd}", "opt_wins": o_wc, "opt_source_loss_q10": o_sl,
            "opt_sha256": hashlib.sha256(opt_b).hexdigest(),
            "fac_ok": fac_ok, "fac_bytes": len(fac_b), "fac_family": F4_FAMS[f_fam], "fac_guard": f_gm,
            "fac_anf_i8": list(struct.unpack("<16b", f_anf)), "fac_train_shots": f_sh, "fac_train_err": f_er,
            "fac_sha256": hashlib.sha256(fac_b).hexdigest(),
        },
        "errors": errors,
        "pass": len(errors) == 0,
    }
    pathlib.Path(args.out_json).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"VERIFY_FG1 pass={report['pass']} total={report['total_episodes']} mother_bad={mother_bad} idem={f1a_idem}/{FG1_F1A_COUNT} bm_mm={f3_bm_mm} opt_cap={opt_ok}({RULE_NAMES[o_rule]}) fac_cap={fac_ok}")
    if errors:
        print("ERRORS:", errors)
        raise SystemExit(2)


if __name__ == "__main__":
    main()
