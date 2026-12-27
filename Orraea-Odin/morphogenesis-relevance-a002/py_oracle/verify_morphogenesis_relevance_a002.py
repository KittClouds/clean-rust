#!/usr/bin/env python3
"""
Independent Pure-Python Verification Oracle for MORPHOGENESIS-RELEVANCE-A002.
Verifies:
  1. Static hygiene of src/*.odin (0 floats, 0 `do`, 0 `/` or `%`, 0 external imports).
  2. Dual-run bit-identical SHA-256 on report.json, morph_v3_18.csv, parole3.csv.
  3. Independent Python re-computation of Dioscuri exact canonical partition compression
     for BOTH depth-1 (u32 over {0..3}^2) AND depth-2 (u128 over {0..3}^3)!
  4. Full audit of all 18 Arena 2 rows (0 gel drift, A->B->C->A fossil advantage,
     Depth-2 modular + pure 3-way, B02 & Null), Arena 3 Parole Board, and Arena 4 64-seed FDR.
"""

import csv
import hashlib
import json
import os
import re
import subprocess

ROOT = r"C:\code land\clean-rust\Orraea-Odin\morphogenesis-relevance-a002"
SRC_DIR = os.path.join(ROOT, "src")
OUT_DIR = r"C:\orraea-odin-target\morphogenesis-relevance-a002"
EXE = os.path.join(OUT_DIR, "morphogenesis_relevance_a002.exe")

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            b = f.read(65536)
            if not b: break
            h.update(b)
    return h.hexdigest()

def static_hygiene():
    fh = dh = divh = modh = exth = 0
    for fn in sorted(os.listdir(SRC_DIR)):
        if not fn.endswith(".odin"): continue
        with open(os.path.join(SRC_DIR, fn), "r", encoding="utf-8") as f:
            for line in f:
                code = line.split("//", 1)[0]
                if re.search(r"\b(f16|f32|f64|float)\b", code): fh += 1
                if re.search(r"\bdo\b", code): dh += 1
                stripped = re.sub(r'"[^"]*"', "", code)
                if "/" in stripped: divh += 1
                if "%" in stripped: modh += 1
                if "../../" in code: exth += 1
    print(f"STATIC_SCAN: float_hits={fh} do_hits={dh} src_div_hits={divh} src_mod_hits={modh} ext_imp_hits={exth}")
    assert fh == 0 and dh == 0 and divh == 0 and modh == 0 and exth == 0

def py_eval_op(op, a, b):
    if op == "XOR":    return (a ^ b) & 3
    if op == "ADD":    return (a + b) & 3
    if op == "SUB":    return (a - b) & 3
    if op == "SPLICE": return (a & 1) | (b & 2)
    if op == "NXOR":   return (~(a ^ b)) & 3
    raise ValueError(op)

def py_dioscuri_counts():
    # Depth-1 over 5 channels
    d1_raw = 5
    d1_canon = 5
    ops5 = ["XOR", "ADD", "SUB", "SPLICE", "NXOR"]
    for a in range(5):
        for b in range(a + 1, 5):
            seen = set()
            for op in ops5:
                for sw in (False, True):
                    d1_raw += 1
                    remap = {}
                    sig = []
                    for va in range(4):
                        for vb in range(4):
                            v = py_eval_op(op, vb if sw else va, va if sw else vb)
                            if v not in remap: remap[v] = len(remap)
                            sig.append(remap[v])
                    seen.add(tuple(sig))
            d1_canon += len(seen)
    # Depth-2 over {0,1,2}
    ops4 = ["XOR", "ADD", "SUB", "SPLICE"]
    groups = [(0,1,2), (0,2,1), (1,2,0)]
    d2_raw = 0
    seen2 = set()
    for g in groups:
        for o1 in ops4:
            for o2 in ops4:
                d2_raw += 1
                remap = {}
                sig = []
                for v0 in range(4):
                    for v1 in range(4):
                        for v2 in range(4):
                            vs = (v0, v1, v2)
                            v = py_eval_op(o2, py_eval_op(o1, vs[g[0]], vs[g[1]]), vs[g[2]])
                            if v not in remap: remap[v] = len(remap)
                            sig.append(remap[v])
                seen2.add(tuple(sig))
    return d1_raw, d1_canon, d2_raw, len(seen2)

def main():
    static_hygiene()
    assert os.path.exists(EXE)
    arts = ["report.json", "morph_v3_18.csv", "parole3.csv"]

    r1 = subprocess.run([EXE], capture_output=True, text=True, check=True)
    h1 = {fn: sha256_file(os.path.join(OUT_DIR, fn)) for fn in arts}
    r2 = subprocess.run([EXE], capture_output=True, text=True, check=True)
    h2 = {fn: sha256_file(os.path.join(OUT_DIR, fn)) for fn in arts}
    assert r1.stdout == r2.stdout and h1 == h2

    rep = json.load(open(os.path.join(OUT_DIR, "report.json"), "r", encoding="utf-8"))
    assert rep["all_ok"] is True

    d1r, d1c, d2r, d2c = py_dioscuri_counts()
    assert rep["arena1"]["d1_raw"] == d1r and rep["arena1"]["d1_canon"] == d1c
    assert rep["arena1"]["d2_raw"] == d2r and rep["arena1"]["d2_canon"] == d2c
    assert rep["arena1"]["gel_err"] == 0
    assert rep["arena1"]["mem"]["pool"] == 64 and rep["arena1"]["mem"]["fossil"] == 16

    m18 = list(csv.DictReader(open(os.path.join(OUT_DIR, "morph_v3_18.csv"), "r", encoding="utf-8")))
    assert len(m18) == 18
    by_cr = {}
    for row in m18:
        assert int(row["gel_max_err"]) == 0
        by_cr[(row["competitor"], row["regime"])] = row
        if row["regime"] in ("R4_B02_PERM", "R5_NULL"):
            assert int(row["acc_pm"]) <= 330

    assert int(by_cr[("MORPH_V3", "R0_ABCA_INH")]["phase4_acc_pm"]) >= int(by_cr[("NO_FOSSIL_V3", "R0_ABCA_INH")]["phase4_acc_pm"]) + 50
    assert int(by_cr[("MORPH_V3", "R0_ABCA_INH")]["fossil_hits"]) >= 1
    assert int(by_cr[("MORPH_V3", "R1_D2_MOD")]["late_acc_pm"]) >= 950
    assert int(by_cr[("MORPH_V3", "R2_D2_3WAY")]["late_acc_pm"]) >= 950
    assert int(by_cr[("VIRGIN_D1", "R2_D2_3WAY")]["late_acc_pm"]) <= 350

    p3 = list(csv.DictReader(open(os.path.join(OUT_DIR, "parole3.csv"), "r", encoding="utf-8")))
    assert len(p3) == 3
    assert int(p3[1]["parole_late_pm"]) >= 950 and int(p3[1]["absorbing_late_pm"]) <= 50
    assert int(p3[2]["parole_late_pm"]) >= 850
    assert rep["arena4"]["sealed_fp"] < rep["arena4"]["preq_fp"] and rep["arena4"]["sealed_fp"] <= 2

    print(f"ORACLE_VERIFIED_DIOSCURI: D1={d1r}->{d1c} D2={d2r}->{d2c}")
    for fn in arts:
        print(f"SHA256 {fn}: {h1[fn]}")
    print("MORPHOGENESIS_RELEVANCE_A002_ORACLE_OK = true")

if __name__ == "__main__":
    main()
