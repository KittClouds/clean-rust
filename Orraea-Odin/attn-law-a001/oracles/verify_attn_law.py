#!/usr/bin/env python3
"""Independent verification oracle for ATTENTION-GEN2 (attn-law-a001). Stdlib only.
Checks:
  1. Static hygiene (zero float, zero `do`, zero `/` or `%` division/mod inside `src/`).
  2. Frozen donor custody (35/35 SHA-256 unchanged).
  3. Snapshot SHA-256 + SplitMix64 receipt chain integrity.
  4. Independent Python recomputation of AT3-T1, AT3-T2, AT3-T5 exact integer outputs.
  5. Exact run1 == run2 determinism (all non-timing fields).
  6. Scientific boundary checks (pure noise false_gov=0, false_contest=0; drift=0; eq7_mm=0; cbwa_ok).
"""
import argparse, hashlib, json, os, re, struct, sys
from pathlib import Path

M64 = (1 << 64) - 1
CHAIN_SEED = 0xA774_1A01_0000_0001
SNAP_MAGIC = 0x414C_5331
AL_MAGIC = 0x414C_0001

SRC_ROOT = r"C:\code land\clean-rust\Orraea-Odin\attn-law-a001"
RUN_ROOT = r"C:\orraea-odin-target\attn-law-a001"


def sha256_file(p: str) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(65536), b""):
            h.update(b)
    return h.hexdigest()


def mix64(v: int) -> int:
    z = v & M64
    z = ((z ^ (z >> 30)) * 0xbf58476d1ce4e5b9) & M64
    z = ((z ^ (z >> 27)) * 0x94d049bb133111eb) & M64
    return z ^ (z >> 31)


def strip_odin_comments_strings(line: str) -> str:
    line = re.sub(r"//.*$", "", line)
    return re.sub(r'"([^"\\]|\\.)*"', '""', line)


def check_hygiene(src_root: str) -> dict:
    float_hits, do_hits, div_hits, mod_hits = [], [], [], []
    for sub in ("src", "cli"):
        d = Path(src_root) / sub
        for p in sorted(d.glob("*.odin")):
            for i, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                s = strip_odin_comments_strings(raw)
                if re.search(r"\b(f16|f32|f64|float|complex32|complex64|complex128)\b", s):
                    float_hits.append(f"{p.name}:{i}")
                if re.search(r"\bdo\b", s):
                    do_hits.append(f"{p.name}:{i}")
                if sub == "src":
                    # Strip block import strings already stripped; detect raw / or % operators
                    if "/" in s:
                        div_hits.append(f"{p.name}:{i}:{s.strip()}")
                    if "%" in s:
                        mod_hits.append(f"{p.name}:{i}:{s.strip()}")
    return {
        "float_hits": float_hits,
        "do_hits": do_hits,
        "src_div_hits": div_hits,
        "src_mod_hits": mod_hits,
        "passed": not (float_hits or do_hits or div_hits or mod_hits),
    }


def check_custody(baseline_path: str) -> dict:
    base = json.loads(Path(baseline_path).read_text(encoding="utf-8"))
    mod, miss = [], []
    for item in base["files"]:
        p = Path(item["path"])
        if not p.exists():
            miss.append(str(p))
        elif sha256_file(str(p)) != item["sha256"]:
            mod.append(str(p))
    return {
        "checked": len(base["files"]),
        "modified": len(mod),
        "missing": len(miss),
        "passed": len(mod) == 0 and len(miss) == 0 and len(base["files"]) == 35,
    }


def check_snapshot(snap_path: str) -> dict:
    data = Path(snap_path).read_bytes()
    magic, nr = struct.unpack_from("<II", data, 0)
    body_len = 8 + 64 + nr * 64
    ok_len = (len(data) == body_len + 32)
    dig_ok = ok_len and (hashlib.sha256(data[:body_len]).digest() == data[body_len:])
    h = CHAIN_SEED
    chain_ok = (magic == SNAP_MAGIC and ok_len and dig_ok)
    for ri in range(nr):
        off = 72 + ri * 64
        words = struct.unpack_from("<8Q", data, off)
        for wi, w in enumerate(words):
            if wi == 5:
                continue
            h = mix64(h ^ w)
        if words[5] != h:
            chain_ok = False
    return {"magic_ok": magic == SNAP_MAGIC, "n_recs": nr, "sha256_ok": dig_ok, "chain_ok": chain_ok,
            "final_root": f"{h:016x}", "passed": chain_ok}


def recompute_t1_t2_t5(r1: dict) -> dict:
    # AT3-T1 independent recompute
    T, M, ST = 64, 8, 21
    zK = [[0] * M for _ in range(T)]
    for p in range(T):
        if p % 8 != 0: zK[p][0] = 3 if p == ST else 2
        if p in (4, ST, 39, 55): zK[p][1] = 4
        if p != ST and (p % 8) < 5: zK[p][2] = 2
        if p % 16 != 0: zK[p][3] = 2
    zQ = [2, 3, 2, 2, 0, 0, 0, 0]
    Mm = [[0] * M for _ in range(M)]
    Mm[0][0] = 20; Mm[1][1] = 5; Mm[2][2] = -3; Mm[3][3] = -3
    sum_k = [sum(zK[p][b] for p in range(T)) for b in range(M)]
    # Allowed under asym cap (excit <= 1/8, inhib <= 3/4): neuron 1 (4/64) and neuron 2 (39/64)
    allowed = {b for b in range(M) if (sum(1 for p in range(T) if zK[p][b] > 0) * (4 if b in (2, 3) else 8)) <= T * (3 if b in (2, 3) else 1)}
    exc = sil = net = abv = 0
    for a in allowed:
        for b in range(M):
            if Mm[a][b] == 0: continue
            cab = zQ[a] * (T * zK[ST][b] - sum_k[b]) * Mm[a][b]
            net += cab; abv += abs(cab)
            if cab > 0:
                if zK[ST][b] > 0: exc += cab
                else: sil += cab
    t1_ok = (r1["at3_t1"]["asym_silent_credit"] == sil and r1["at3_t1"]["asym_excit_credit"] == exc
             and r1["at3_t1"]["asym_net_adv"] == net and r1["at3_t1"]["asym_abs_adv"] == abv
             and r1["at3_t1"]["sym_silent_credit"] == 0 and r1["at3_t1"]["dense_monopolist_killed"]
             and r1["at3_t1"]["dense_inhib_fp_killed"] and r1["at3_t1"]["self_derived_inhib_match"])

    # AT3-T2 independent check
    toks = [1, 7, 9, 4, 2, 7, 12, 5, 3, 7]
    best = max(((8 + s, s, toks[s]) for s in range(1, len(toks) - 1) if toks[s - 1] == toks[-1]))
    t2_ok = (r1["at3_t2"]["unigram_pred"] == best[2] and r1["at3_t2"]["unigram_pos"] == best[1]
             and r1["at3_t2"]["bigram_pred"] == 11 and r1["at3_t2"]["no_match_pred"] == -1
             and r1["at3_t2"]["br_flat_hits"] == 3 and r1["at3_t2"]["br_both_hits"] == 6
             and r1["at3_t2"]["depth6_both_hits"] == 7 and r1["at3_t2"]["unbal_flagged"])

    # AT3-T5 independent check
    p_sc = [10, 10] + [2] * 10
    ov_v = [10, 10] + [1, -1, 1, -1, 1, -1, 1, -1, 1, 1]
    base = sum(a * b for a, b in zip(p_sc, ov_v))
    dw = abs(base - sum(p_sc[i] * ov_v[i] for i in (0, 1)))
    ds = abs(base - sum(p_sc[i] * ov_v[i] for i in range(2, 12)))
    t5_ok = (r1["at3_t5"]["drop_weak_err"] == dw and r1["at3_t5"]["drop_strong_err"] == ds
             and r1["at3_t5"]["belnap_noninterf"] and r1["at3_t5"]["belnap_veto_refuse"])
    return {"t1_exact": t1_ok, "t2_exact": t2_ok, "t5_exact": t5_ok, "passed": t1_ok and t2_ok and t5_ok}


def check_det_and_gates(r1_p: str, r2_p: str, snap_root: str) -> dict:
    r1 = json.loads(Path(r1_p).read_text(encoding="utf-8"))
    r2 = json.loads(Path(r2_p).read_text(encoding="utf-8"))
    k1 = {k: v for k, v in r1.items() if k != "elapsed_us"}
    k2 = {k: v for k, v in r2.items() if k != "elapsed_us"}
    det = (k1 == k2)
    t3 = r1["at3_t3"]
    t4 = r1["at3_t4"]
    gates = (
        t3["noisy_status"] == 1 and t3["noisy_axis"] == 1 and t3["noisy_mask"] == 3
        and t3["multi_status"] == 2 and t3["multi_axis"] == 4 and t3["multi_mask"] == 7
        and t3["oblique_status"] == 3 and t3["oblique_axis"] == 5 and t3["oblique_conserved_100"]
        and t3["noise_status"] == 4 and t3["noise_64_false_gov"] == 0 and t3["noise_64_false_contest"] == 0
        and t3["drift_total"] == 0
        and t4["eq7_mismatches"] == 0 and t4["targets_in_shortlist"] == 6
        and t4["overflow_guard_status"] == 5
        and t4["cryo_hits_300"] > t4["stateless_hits_300"]
        and t4["cryo_glitch_surv_12"] == 12
        and t4["cryo_64_drift"] == 0
        and t4["cbwa_ok"] is True and t4["cbwa_bytes"] == 512
        and r1["final_chain_root"] == snap_root
    )
    return {"determinism_exact": det, "gates_passed": gates, "final_chain_root": r1["final_chain_root"],
            "passed": det and gates}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=SRC_ROOT)
    ap.add_argument("--run1", default=os.path.join(RUN_ROOT, "run1"))
    ap.add_argument("--run2", default=os.path.join(RUN_ROOT, "run2"))
    ap.add_argument("--out-json", default=os.path.join(SRC_ROOT, "ORACLE-VERIFY.json"))
    args = ap.parse_args()

    hyg = check_hygiene(args.src)
    cus = check_custody(os.path.join(args.src, "CUSTODY-BASELINE.json"))
    snp1 = check_snapshot(os.path.join(args.run1, "attn_law_snapshot.bin"))
    snp2 = check_snapshot(os.path.join(args.run2, "attn_law_snapshot.bin"))
    r1 = json.loads(Path(os.path.join(args.run1, "attn_law_results.json")).read_text(encoding="utf-8"))
    rec = recompute_t1_t2_t5(r1)
    dg = check_det_and_gates(
        os.path.join(args.run1, "attn_law_results.json"),
        os.path.join(args.run2, "attn_law_results.json"),
        snp1["final_root"],
    )
    snap_eq = (sha256_file(os.path.join(args.run1, "attn_law_snapshot.bin")) ==
               sha256_file(os.path.join(args.run2, "attn_law_snapshot.bin")))
    all_ok = hyg["passed"] and cus["passed"] and snp1["passed"] and snp2["passed"] and snap_eq and rec["passed"] and dg["passed"]
    rep = {
        "campaign": "attn-law-a001",
        "hygiene": hyg,
        "custody": cus,
        "snapshot_run1": snp1,
        "snapshot_byte_eq": snap_eq,
        "recompute_t1_t2_t5": rec,
        "det_and_gates": dg,
        "all_passed": all_ok,
    }
    Path(args.out_json).write_text(json.dumps(rep, indent=2), encoding="utf-8")
    print(f"ATTN-LAW-A001 PYTHON ORACLE: {'PASS' if all_ok else 'FAIL'}")
    print(f"  Hygiene     : {hyg}")
    print(f"  Custody     : {cus}")
    print(f"  Snapshot    : pass={snp1['passed']} byte_eq={snap_eq} root={snp1['final_root']}")
    print(f"  Recompute   : {rec}")
    print(f"  Det & Gates : {dg}")
    sys.exit(0 if all_ok else 1)


if __name__ == "__main__":
    main()
