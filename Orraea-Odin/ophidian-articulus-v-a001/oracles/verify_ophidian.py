#!/usr/bin/env python3
"""Independent verification oracle for OPHIDIAN ARTICULUS V (ophidian-articulus-v-a001)."""
import argparse, hashlib, json, os, re, sys
from pathlib import Path

SRC_ROOT = r"C:\code land\clean-rust\Orraea-Odin\ophidian-articulus-v-a001"
RUN_ROOT = r"C:\orraea-odin-target\ophidian-articulus-v-a001"


def sha256_file(p: str) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(65536), b""):
            h.update(b)
    return h.hexdigest()


def strip_cs(line: str) -> str:
    return re.sub(r'"([^"\\]|\\.)*"', '""', re.sub(r"//.*$", "", line))


def check_hygiene(src_root: str) -> dict:
    fh, dh, divh, modh = [], [], [], []
    for sub in ("src", "cli"):
        for p in sorted((Path(src_root) / sub).glob("*.odin")):
            for i, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                s = strip_cs(raw)
                if re.search(r"\b(f16|f32|f64|float|complex32|complex64|complex128)\b", s):
                    fh.append(f"{p.name}:{i}")
                if re.search(r"\bdo\b", s):
                    dh.append(f"{p.name}:{i}")
                if sub == "src":
                    if "/" in s: divh.append(f"{p.name}:{i}:{s.strip()}")
                    if "%" in s: modh.append(f"{p.name}:{i}:{s.strip()}")
    return {"float_hits": fh, "do_hits": dh, "src_div_hits": divh, "src_mod_hits": modh,
            "passed": not (fh or dh or divh or modh)}


def check_custody(baseline_path: str) -> dict:
    base = json.loads(Path(baseline_path).read_text(encoding="utf-8"))
    mod, miss = [], []
    for item in base["files"]:
        p = Path(item["path"])
        if not p.exists(): miss.append(str(p))
        elif sha256_file(str(p)) != item["sha256"]: mod.append(str(p))
    return {"checked": len(base["files"]), "modified": len(mod), "missing": len(miss),
            "passed": len(mod) == 0 and len(miss) == 0 and len(base["files"]) == 59}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=SRC_ROOT)
    ap.add_argument("--run1", default=os.path.join(RUN_ROOT, "run1"))
    ap.add_argument("--run2", default=os.path.join(RUN_ROOT, "run2"))
    ap.add_argument("--out-json", default=os.path.join(SRC_ROOT, "ORACLE-VERIFY.json"))
    args = ap.parse_args()

    hyg = check_hygiene(args.src)
    cus = check_custody(os.path.join(args.src, "CUSTODY-BASELINE.json"))
    r1 = json.loads(Path(os.path.join(args.run1, "ophidian_results.json")).read_text(encoding="utf-8"))
    r2 = json.loads(Path(os.path.join(args.run2, "ophidian_results.json")).read_text(encoding="utf-8"))
    det = ({k: v for k, v in r1.items() if k != "elapsed_ms"} ==
           {k: v for k, v in r2.items() if k != "elapsed_ms"})
    sa = r1["stage_a"]
    sa_ok = bool(sa["passed"] and sa["drc_ok"] and sa["h5_obs_equiv_exact"] and sa["pkts_bad_crc"] == 0 and sa["pkts_verified"] == sa["pkts_sealed"])
    cbwa_ok = bool(r1["cbwa_ok"])
    all_ok = hyg["passed"] and cus["passed"] and det and sa_ok and cbwa_ok
    rep = {
        "campaign": "ophidian-articulus-v-a001",
        "hygiene": hyg, "custody": cus, "determinism_exact": det,
        "stage_a_ok": sa_ok, "cbwa_ok": cbwa_ok,
        "final_chain_root": r1["final_chain_root"],
        "total_stage_c_ticks": r1["total_stage_c_ticks"],
        "all_passed": all_ok,
    }
    Path(args.out_json).write_text(json.dumps(rep, indent=2), encoding="utf-8")
    print(f"OPHIDIAN-ARTICULUS-V PYTHON ORACLE: {'PASS' if all_ok else 'FAIL'}")
    print(f"  Hygiene     : {hyg}")
    print(f"  Custody     : {cus}")
    print(f"  Determinism : {det} | Stage A: {sa_ok} | cbwa: {cbwa_ok} | root={r1['final_chain_root']}")
    sys.exit(0 if all_ok else 1)


if __name__ == "__main__":
    main()
