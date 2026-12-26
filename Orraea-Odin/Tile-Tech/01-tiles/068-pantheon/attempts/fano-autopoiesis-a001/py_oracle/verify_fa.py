#!/usr/bin/env python3
"""Clean-room Python oracle for PANTHEON FANO-AUTOPOIESIS-a001."""
import csv
import json
import os
import struct
import sys

def verify(run_dir: str) -> dict:
    errors = []
    checks = {}

    # 1. Topology geometry exact check
    with open(os.path.join(run_dir, "TOPOLOGY-GEOMETRY.csv"), "r", encoding="utf-8") as f:
        trows = {r["topo_id"]: r for r in csv.DictReader(f)}
    fano = trows.get("T5_Fano_PG22", {})
    k7 = trows.get("T6_K7_Full", {})
    sp3 = trows.get("T4_Sparse3_7", {})
    checks["fano_is_sts7"] = (
        int(fano.get("n_triples", -1)) == 7 and
        int(fano.get("pair_covered", -1)) == 21 and
        int(fano.get("lambda_min", -1)) == 1 and
        int(fano.get("lambda_max", -1)) == 1 and
        int(fano.get("min_load", -1)) == 3 and
        int(fano.get("max_load", -1)) == 3 and
        int(fano.get("diameter", -1)) == 1
    )
    checks["k7_is_5x_fano"] = (int(k7.get("n_triples", -1)) == 35 and int(k7.get("pair_covered", -1)) == 21)
    checks["sparse3_non_steiner"] = (int(sp3.get("n_triples", -1)) == 7 and int(sp3.get("pair_covered", -1)) < 21)
    if not checks["fano_is_sts7"]:
        errors.append("Fano geometry mismatch")

    # 2. CSV vs binary receipt parity
    with open(os.path.join(run_dir, "COMBO-MATRIX.csv"), "r", encoding="utf-8") as f:
        crows = list(csv.DictReader(f))
    bin_p = os.path.join(run_dir, "FANO-RECEIPTS.bin")
    with open(bin_p, "rb") as f:
        bdata = f.read()
    checks["row_count_392"] = (len(crows) == 392 and len(bdata) == 392 * 64)
    mm = 0
    for i, r in enumerate(crows):
        rec = bdata[i*64:(i+1)*64]
        topo_id, cfg_id, fault_pct, fid, ex, tr, acc_pm, msgs, work, rep, rej = struct.unpack_from("<BBBBHHIIQII", rec, 0)
        if ex != int(r["exact"]) or tr != int(r["trials"]) or acc_pm != int(r["acc_pm"]) or msgs != int(r["msgs_sent"]) or rep != int(r["repaired"]) or rej != int(r["rejected"]):
            mm += 1
    checks["csv_bin_exact_parity"] = (mm == 0)
    if mm:
        errors.append(f"csv/bin mismatches: {mm}")

    # 3. Live donors actually called
    with open(os.path.join(run_dir, "SUMMARY.json"), "r", encoding="utf-8") as f:
        s = json.load(f)
    ld = s.get("live_donors", {})
    checks["all_4_live_donors_active"] = (
        ld.get("gw_bt12_calls", 0) > 0 and
        ld.get("da_axon_calls", 0) > 0 and
        ld.get("axt_crc32_calls", 0) > 0 and
        ld.get("axt_rejected", 0) > 0 and
        ld.get("tb2_syndrome_calls", 0) > 0 and
        ld.get("tb2_repaired", 0) > 0
    )
    if not checks["all_4_live_donors_active"]:
        errors.append(f"inactive donor: {ld}")

    ok = all(checks.values()) and not errors
    out = {"schema": "fano-autopoiesis-oracle-v1", "pass": ok, "checks": checks, "errors": errors, "live_donors": ld}
    with open(os.path.join(run_dir, "ORACLE-VERIFY.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    return out

if __name__ == "__main__":
    rd = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\pantheon\runs\fano-autopoiesis-a001"
    r = verify(rd)
    print(json.dumps(r, indent=2))
    sys.exit(0 if r["pass"] else 1)
