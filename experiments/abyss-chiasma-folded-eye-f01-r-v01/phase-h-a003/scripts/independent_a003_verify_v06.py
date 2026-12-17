#!/usr/bin/env python3
"""Independent exact checks for the bounded A003 endpoint instrument."""
from __future__ import annotations

import argparse
import hashlib
import json
from fractions import Fraction
from pathlib import Path
import sys


def f32(bits: int) -> Fraction:
    sign = -1 if bits >> 31 else 1
    exponent = (bits >> 23) & 0xFF
    fraction = bits & 0x7FFFFF
    if exponent == 0xFF:
        raise ValueError("nonfinite input")
    mantissa = fraction if exponent == 0 else (1 << 23) | fraction
    power = -149 if exponent == 0 else exponent - 150
    if power >= 0:
        return Fraction(sign * mantissa * (1 << power), 1)
    return Fraction(sign * mantissa, 1 << -power)


def round_even(v: Fraction) -> int:
    q, r = divmod(v.numerator, v.denominator)
    twice = 2 * r
    return q + (twice > v.denominator or (twice == v.denominator and q & 1))


def floor_log2(v: Fraction) -> int:
    e = v.numerator.bit_length() - v.denominator.bit_length()
    if e >= 0:
        if v.numerator < (v.denominator << e):
            e -= 1
    elif (v.numerator << -e) < v.denominator:
        e -= 1
    return e


def rn32(v: Fraction) -> int:
    if v == 0:
        return 0
    sign = 0x80000000 if v < 0 else 0
    a = abs(v)
    min_normal = Fraction(1, 1 << 126)
    if a < min_normal:
        sig = round_even(a * (1 << 149))
        if sig >= 1 << 23:
            return sign | 0x00800000
        return sign | sig
    e = floor_log2(a)
    shift = e - 23
    scaled = a / (1 << shift) if shift >= 0 else a * (1 << -shift)
    sig = round_even(scaled)
    if sig >= 1 << 24:
        sig >>= 1
        e += 1
    exp = e + 127
    if exp >= 255:
        return sign | 0x7F800000
    return sign | (exp << 23) | (sig - (1 << 23))


def dot(q: list[int], x: list[int]) -> Fraction:
    if len(q) != len(x):
        raise ValueError("dimension mismatch")
    return sum((f32(a) * f32(b) for a, b in zip(q, x)), Fraction())


def signed_640(text: str) -> int:
    if len(text) != 160:
        raise ValueError("Fixed<20> hex width mismatch")
    raw = int(text, 16)
    return raw - (1 << 640) if raw >> 639 else raw


def bits_list(text: str) -> list[int]:
    return [] if text == "" else [int(part, 16) for part in text.split(",")]


def edits_list(text: str) -> list[tuple[int, int]]:
    if not text:
        return []
    return [(int(i), int(v, 16)) for i, v in (item.split(":") for item in text.split(","))]


def support_reference(m: int, salt: int) -> int:
    obs = []
    for i in range(m):
        weights = (salt, 1) if i % 2 == 0 else (-1, salt + 1)
        obs.append((i % 3, 1 if i % 2 == 0 else -1, weights))
    total = 0
    events = ((1, 2), (2, 1))
    for event, radii in enumerate(events, 1):
        for k, radius in enumerate(radii):
            value = sum(coeff * weights[k] for anchor, coeff, weights in obs if anchor < event)
            total += abs(value) * radius
    return total


def load_cases(path: Path) -> dict[tuple[str, int], tuple[list[int], list[int], list[tuple[int, int]], list[tuple[int, int]]]]:
    cases = {}
    for line in path.read_text(encoding="ascii").splitlines():
        if not line:
            continue
        pop, case, dim, qv, xv, qe, xe = line.split("|")
        key = (pop, int(case))
        q, x = bits_list(qv), bits_list(xv)
        q_edits, x_edits = edits_list(qe), edits_list(xe)
        if len(q) != int(dim) or len(x) != int(dim):
            raise AssertionError(f"input dimensions {key}")
        cases[key] = (q, x, q_edits, x_edits)
    return cases


def verify_parity(fixture: Path, output: Path) -> dict:
    cases = load_cases(fixture)
    rows = [json.loads(line) for line in output.read_text(encoding="utf-8").splitlines() if line]
    seen = set()
    failures = []
    for row in rows:
        key = (row["population"], int(row["case"]))
        if key in seen or key not in cases:
            failures.append({"case": key, "error": "duplicate or unknown candidate identity"})
            continue
        seen.add(key)
        q, x, qe, xe = cases[key]
        expected_q, expected_x = q.copy(), x.copy()
        for i, b in qe:
            expected_q[i] = b
        for i, b in xe:
            expected_x[i] = b
        before, after = dot(q, x), dot(expected_q, expected_x)
        before_units, after_units = before * (1 << 298), after * (1 << 298)
        path_units = sum(abs(f32(a2) * f32(b2) - f32(a1) * f32(b1))
                         for a1, b1, a2, b2 in zip(q, x, expected_q, expected_x)) * (1 << 298)
        actual = {
            "q": ",".join(f"{v:08x}" for v in q),
            "x": ",".join(f"{v:08x}" for v in x),
            "q_after": ",".join(f"{v:08x}" for v in expected_q),
            "x_after": ",".join(f"{v:08x}" for v in expected_x),
            "before640": f"{int(before_units) % (1 << 640):0160x}",
            "after640": f"{int(after_units) % (1 << 640):0160x}",
            "before_bits": f"{rn32(before):08x}",
            "after_bits": f"{rn32(after):08x}",
        }
        for field, expected in actual.items():
            if row.get(field) != expected:
                failures.append({"case": key, "field": field, "expected": expected, "actual": row.get(field)})
        if signed_640(row["scalar_path_bound640"]) != int(path_units):
            failures.append({"case": key, "field": "scalar_path_bound640"})
        expected_support = {str(m): support_reference(m, int(row["case"])) for m in (2, 4, 8, 16, 32)}
        if row.get("support_by_m") != expected_support:
            failures.append({"case": key, "field": "support_by_m"})
        winner = 1 if after > before else 0
        if row.get("exact_pair_winner_id") != winner:
            failures.append({"case": key, "field": "exact_pair_winner_id", "expected": winner})
        if not row.get("sparse_match") or not row.get("receipt_admitted") or row.get("E3_status") != "EXACT":
            failures.append({"case": key, "field": "candidate_status"})
        if row.get("E5_policy") != ("E0_DIRECT_EXACT" if len(q) <= 32 else "E3_SIGNED_SPARSE_640"):
            failures.append({"case": key, "field": "E5_policy"})
    missing = sorted(set(cases) - seen)
    return {"population": fixture.stem, "cases": len(cases), "candidate_rows": len(rows),
            "missing": len(missing), "mismatches": len(failures), "failures": failures[:20]}


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_baseline(root: Path) -> dict:
    manifest_path = root / "results" / "ARTIFACT-SHA256-MANIFEST-V01.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    errors = []
    if sha256(manifest_path) != "74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979":
        errors.append("pinned manifest digest")
    total_bytes = 0
    dynamic_paths = {"resource/RESOURCE-LEDGER-V01.json", "resource/USAGE-LEDGER-V01.jsonl"}
    dynamic_current = []
    for entry in manifest["files"]:
        path = root / entry["path"].replace("/", "\\")
        total_bytes += entry["bytes"]
        if entry["path"] in dynamic_paths:
            dynamic_current.append({"path": entry["path"], "pinned_sha256": entry["sha256"],
                                   "current_sha256": sha256(path) if path.is_file() else None,
                                   "authorized_mutable_accounting": True})
            continue
        if not path.is_file() or path.stat().st_size != entry["bytes"] or sha256(path) != entry["sha256"]:
            errors.append(f"manifest member: {entry['path']}")
    if len(manifest["files"]) != 163 or total_bytes != 1178569:
        errors.append("manifest cardinality or byte total")
    binaries = json.loads((root / "results" / "RELEASE-BINARY-RECEIPT-V01.json").read_text(encoding="utf-8"))
    for expected in binaries["binaries"]:
        path = Path(expected["path"])
        if not path.is_file() or path.stat().st_size != expected["bytes"] or sha256(path) != expected["sha256"]:
            errors.append(f"pinned binary: {expected['path']}")
    native = json.loads((root / "results" / "NATIVE-VERIFICATION-RECEIPT-V01.json").read_text(encoding="utf-8"))
    if native.get("tests_passed") != 18 or native.get("tests_failed") != 0 or native.get("exit_code") != 0:
        errors.append("prior 18-test receipt")
    prior = json.loads((root / "results" / "INDEPENDENT-PARITY-V02.json").read_text(encoding="utf-8"))
    if prior.get("population_parity", {}).get("rows") != 144:
        errors.append("prior 144-row parity receipt")
    for output in prior["population_parity"]["output_files"]:
        path = root / output["path"].replace("/", "\\")
        if not path.is_file() or sha256(path) != output["sha256"]:
            errors.append(f"prior parity output: {output['path']}")
    ledger_path = root / "resource" / "RESOURCE-LEDGER-V01.json"
    ledger = json.loads(ledger_path.read_text(encoding="utf-8"))
    usage_path = root / "resource" / "USAGE-LEDGER-V01.jsonl"
    usage = [json.loads(line) for line in usage_path.read_text(encoding="utf-8").splitlines() if line]
    opening = [row for row in usage if row.get("schema") == "CHIASMA-F01R-RESOURCE-OPENING-DEBIT-V01"]
    run_usage = [row for row in usage if row.get("schema") != "CHIASMA-F01R-RESOURCE-OPENING-DEBIT-V01"]
    cpu_debits = sum(float(row["conservative_cpu_debit_seconds"]) for row in run_usage)
    wall_debits = sum(float(row["conservative_wall_debit_seconds"]) for row in run_usage)
    run_dirs = {p.name for p in (root / "resource" / "runs").iterdir() if p.is_dir()}
    ledger_errors = []
    if len(opening) != 1 or opening[0].get("cpu_seconds") != 30 or opening[0].get("wall_seconds") != 300:
        ledger_errors.append("opening conservative debit missing or changed")
    if len({row["run_id"] for row in run_usage}) != len(run_usage):
        ledger_errors.append("duplicate usage run id")
    if any(row["run_id"] not in run_dirs for row in run_usage):
        ledger_errors.append("usage row missing run directory")
    if any(row.get("target_dir") != "D:\\abyss-chiasma-folded-eye-f01-r-target" for row in run_usage):
        ledger_errors.append("usage target differs from admitted D target")
    if abs(ledger["cumulative_cpu_upper_seconds"] - (30 + cpu_debits)) > 0.002:
        ledger_errors.append("cumulative CPU debit does not reconcile")
    if abs(ledger["cumulative_wall_upper_seconds"] - (300 + wall_debits)) > 0.002:
        ledger_errors.append("cumulative wall debit does not reconcile")
    if abs(ledger["remaining_cpu_seconds"] - (ledger["cpu_ceiling_seconds"] - ledger["cumulative_cpu_upper_seconds"])) > 0.002:
        ledger_errors.append("remaining CPU does not reconcile")
    if abs(ledger["remaining_wall_seconds"] - (ledger["wall_ceiling_seconds"] - ledger["cumulative_wall_upper_seconds"])) > 0.002:
        ledger_errors.append("remaining wall does not reconcile")
    if ledger["remaining_cpu_seconds"] < 0 or ledger["remaining_wall_seconds"] < 0:
        ledger_errors.append("campaign budget exhausted")
    if ledger["target_directory"] != "D:\\abyss-chiasma-folded-eye-f01-r-target" or ledger["g_drive_disposition"] != "UNAVAILABLE__NO_G_WRITES":
        ledger_errors.append("target or G-drive boundary mismatch")
    return {"manifest_sha256": sha256(manifest_path), "manifest_entries": len(manifest["files"]),
            "manifest_bytes": total_bytes, "prior_tests_passed": native.get("tests_passed"),
            "prior_parity_rows": prior.get("population_parity", {}).get("rows"),
            "dynamic_accounting_entries": dynamic_current, "resource_ledger": {
                "remaining_cpu_seconds": ledger["remaining_cpu_seconds"],
                "remaining_wall_seconds": ledger["remaining_wall_seconds"],
                "usage_rows": len(run_usage), "opening_rows": len(opening), "reconciled": not ledger_errors, "errors": ledger_errors
            }, "errors": errors, "pass": not errors and not ledger_errors}


def verify_checkpoint(root: Path, results: Path) -> dict:
    checkpoint = results / "A003-CHECKPOINT-V03.bin"
    write = json.loads((results / "A003-CHECKPOINT-WRITE-V03.json").read_text(encoding="utf-8"))
    reload = json.loads((results / "A003-CHECKPOINT-VERIFY-V03.json").read_text(encoding="utf-8"))
    first = (root / "data" / "DEV.tsv").read_text(encoding="ascii").splitlines()[0].split("|")
    _, _, _, qv, xv, qev, xev = first
    q, x = bits_list(qv), bits_list(xv)
    for i, b in edits_list(qev):
        q[i] = b
    for i, b in edits_list(xev):
        x[i] = b
    score = dot(q, x)
    units = int(score * (1 << 298)) % (1 << 640)
    problems = []
    if reload.get("generation") != 4 or reload.get("branch") != 9:
        problems.append("checkpoint binding")
    if reload.get("q") != ",".join(f"{b:08x}" for b in q) or reload.get("x") != ",".join(f"{b:08x}" for b in x):
        problems.append("raw-bit endpoint")
    if reload.get("score640") != f"{units:0160x}" or reload.get("roundtrip") is not True:
        problems.append("exact score or roundtrip")
    if checkpoint.stat().st_size != write.get("checkpoint_bytes"):
        problems.append("checkpoint byte length")
    runs = []
    for journal in sorted((root / "resource" / "runs").glob("phase-h-a003-checkpoint-*-v03-*")):
        records = [json.loads(line) for line in journal.joinpath("journal.jsonl").read_text(encoding="utf-8").splitlines()]
        admitted = next((json.loads(r["payload_json"]) for r in records if r["kind"] == "process_admitted"), {})
        exited = next((json.loads(r["payload_json"]) for r in records if r["kind"] == "process_exit"), {})
        runs.append({"run_id": journal.name, "pid": admitted.get("pid"), "exit_code": exited.get("exit_code")})
    if len(runs) != 2 or len({r["pid"] for r in runs}) != 2 or any(r["exit_code"] != 0 for r in runs):
        problems.append("separate-process write/reload receipts")
    return {"bytes": checkpoint.stat().st_size, "sha256": sha256(checkpoint), "processes": runs,
            "errors": problems, "pass": not problems}


def run_receipt(root: Path, pattern: str) -> tuple[dict, dict, Path]:
    matches = sorted((root / "resource" / "runs").glob(pattern))
    if len(matches) != 1:
        raise AssertionError(f"expected one run matching {pattern}, found {len(matches)}")
    folder = matches[0]
    rows = [json.loads(line) for line in (folder / "journal.jsonl").read_text(encoding="utf-8").splitlines()]
    identity = json.loads(next(row["payload_json"] for row in rows if row["kind"] == "prelaunch_identity"))
    exit_row = json.loads(next(row["payload_json"] for row in rows if row["kind"] == "process_exit"))
    return identity, exit_row, folder


def verify_native_build(root: Path, results: Path) -> dict:
    errors = []
    build_id, build_exit, build_dir = run_receipt(root, "phase-h-a003-observatory-build-v04-anchor-receipt-api-*")
    target = "D:\\abyss-chiasma-folded-eye-f01-r-target"
    if build_exit.get("exit_code") != 0 or target not in build_id.get("arguments", []):
        errors.append("guarded D-target binary build")
    binary = Path(target) / "release" / "f01r-a003-observatory.exe"
    if not binary.is_file() or binary.stat().st_size == 0:
        errors.append("integrated binary missing")
    cargo_test_id, cargo_test_exit, cargo_test_dir = run_receipt(root, "phase-h-a003-cargo-test-v08-anchor-receipt-api-*")
    test_text = (cargo_test_dir / "stdout.log").read_text(encoding="utf-8", errors="replace")
    if cargo_test_exit.get("exit_code") != 0 or "test result: ok. 5 passed; 0 failed" not in test_text:
        errors.append("five native unit tests")
    pre_gate = json.loads((results / "H0-PREEXECUTION-GATE-V01.json").read_text(encoding="utf-8"))
    if not pre_gate.get("H0_pass"):
        errors.append("H0 gate must precede gated H1-H4 runs")
    return {"binary_path": str(binary), "binary_sha256": sha256(binary) if binary.is_file() else None,
            "binary_bytes": binary.stat().st_size if binary.is_file() else None,
            "build_run": build_dir.name, "unit_test_run": cargo_test_dir.name,
            "prior_h0_gate": pre_gate.get("H0_pass"), "errors": errors, "pass": not errors}


def verify_economics(root: Path, results: Path) -> dict:
    arm_names = ("E0_DIRECT_EXACT", "E1_SCALAR_ALLOWANCE", "E2_ASYNC_RELATIONAL",
                 "E3_SIGNED_SPARSE_640", "E4_HYBRID_PORTFOLIO", "E5_ADAPTIVE_REBASE")
    fanouts = (1, 4, 16, 64)
    usage = [json.loads(line) for line in (root / "resource" / "USAGE-LEDGER-V01.jsonl").read_text(encoding="utf-8").splitlines() if line]
    usage = {row.get("step"): row for row in usage if row.get("run_id")}
    cells: dict[tuple[str, int, str], list[dict]] = {}
    process_rows = []
    errors = []
    for pop in ("DEV", "SELECT", "STRESS"):
        input_rows = load_cases(root / "data" / f"{pop}.tsv")
        avg_dimension = sum(len(case[0]) for case in input_rows.values()) // len(input_rows)
        expected_retained = {m: m * (80 + 8 * sum(len(case[0]) for case in input_rows.values()) // len(input_rows)) for m in fanouts}
        for rep in range(3):
            path = results / f"A003-ECONOMICS-{pop}-R{rep}-V02.jsonl"
            rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]
            got = {(int(r["fanout"]), r["arm"]): r for r in rows}
            if len(rows) != 24 or len(got) != 24:
                errors.append(f"{pop} rep {rep}: expected 24 unique cells")
            for m in fanouts:
                for arm in arm_names:
                    row = got.get((m, arm))
                    if row is None:
                        errors.append(f"{pop} rep {rep}: missing {m}/{arm}")
                        continue
                    if row.get("sample_count") != 576 or row.get("retained_bytes_estimate") != expected_retained[m]:
                        errors.append(f"{pop} rep {rep}: count or retained estimate {m}/{arm}")
                    if any(int(row.get(k, -1)) < 0 for k in ("p50_ns", "p95_ns", "p99_ns")):
                        errors.append(f"{pop} rep {rep}: invalid timing {m}/{arm}")
                    if row.get("parity_mismatches") != 0:
                        errors.append(f"{pop} rep {rep}: candidate self-check mismatch {m}/{arm}")
                    cells.setdefault((pop, m, arm), []).append(row)
            step = f"phase-h-a003-economics-{pop.lower()}-r{rep}-v02-current"
            run = usage.get(step)
            if not run or run.get("exit_code") != 0 or run.get("target_dir") != "D:\\abyss-chiasma-folded-eye-f01-r-target":
                errors.append(f"{pop} rep {rep}: missing guarded process debit")
                continue
            identity, exited, folder = run_receipt(root, run["run_id"])
            admitted_rows = [json.loads(line) for line in (folder / "journal.jsonl").read_text(encoding="utf-8").splitlines()]
            admitted = json.loads(next(x["payload_json"] for x in admitted_rows if x["kind"] == "process_admitted"))
            if exited.get("exit_code") != 0 or admitted.get("affinity_mask") != "3" or admitted.get("max_active_processes") != 1:
                errors.append(f"{pop} rep {rep}: process admission or exit")
            if sha256(folder / "stdout.log") != sha256(path):
                errors.append(f"{pop} rep {rep}: raw process output differs from copied evidence")
            process_rows.append({"population": pop, "replicate": rep, "run_id": run["run_id"],
                                 "pid": admitted.get("pid"), "cpu_seconds": run["measured_cpu_seconds"],
                                 "wall_seconds": run["measured_wall_seconds"], "peak_rss_bytes": exited.get("peak_rss_bytes")})
    if len({r["pid"] for r in process_rows}) != 9:
        errors.append("nine economics runs were not distinct processes")
    summary = []
    for pop in ("DEV", "SELECT", "STRESS"):
        for m in fanouts:
            per_rep = []
            for rep in range(3):
                by_arm = {}
                for arm in arm_names:
                    row = next((r for r in cells.get((pop, m, arm), []) if int(r["replicate"]) == rep), None)
                    if row:
                        by_arm[arm] = row
                if len(by_arm) != 6:
                    continue
                shared = (by_arm["E3_SIGNED_SPARSE_640"]["producer_admission_p50_ns"]
                          + by_arm["E3_SIGNED_SPARSE_640"]["summary_invalidation_p50_ns"]
                          + by_arm["E3_SIGNED_SPARSE_640"]["condensation_rebase_p50_ns"])
                per_rep.append({"replicate": rep, "E0_direct_kernel_ns": by_arm["E0_DIRECT_EXACT"]["p50_ns"],
                                "E3_sparse_kernel_ns": by_arm["E3_SIGNED_SPARSE_640"]["p50_ns"],
                                "E3_shared_setup_ns": shared,
                                "E3_scoped_total_ns": shared + by_arm["E3_SIGNED_SPARSE_640"]["p50_ns"],
                                "E5_hybrid_kernel_ns": by_arm["E5_ADAPTIVE_REBASE"]["p50_ns"],
                                "E5_shared_setup_ns": shared,
                                "E5_scoped_total_ns": shared + by_arm["E5_ADAPTIVE_REBASE"]["p50_ns"]})
            if per_rep:
                med = lambda key: sorted(x[key] for x in per_rep)[len(per_rep) // 2]
                arm_summary = {}
                for arm in arm_names:
                    values = cells.get((pop, m, arm), [])
                    vals = {int(r["replicate"]): r for r in values}
                    ordered = [vals[i] for i in range(3) if i in vals]
                    arm_summary[arm] = {k: sorted(int(r[k]) for r in ordered)[len(ordered) // 2]
                                        for k in ("p50_ns", "p95_ns", "p99_ns")}
                summary.append({"population": pop, "fanout": m, "replicates": per_rep,
                                "median_E0_direct_ns": med("E0_direct_kernel_ns"),
                                "median_E3_scoped_total_ns": med("E3_scoped_total_ns"),
                                "E3_vs_E0_scoped_warm_resident": "E3_LOWER" if med("E3_scoped_total_ns") < med("E0_direct_kernel_ns") else "E0_LOWER_OR_TIED",
                                "arm_percentiles_median_across_processes": arm_summary})
    limitations = [
        "E1 only returns a scalar path allowance and unresolved status; no full ranking certificate.",
        "E2 times the support primitive and does not implement complete asynchronous relational cancellation.",
        "E4 uses a portfolio control fixture, not a source-bound hybrid interval certificate.",
        "E5 uses a fixed dimension/fanout bypass; the measured rebase gate is not wired into dispatch.",
        "The retained-bytes field is a logical estimate, not an allocation census; overlapping eye generations are not allocated.",
        "The timings are warm-resident kernel measurements; file-backed acquisition, cold I/O, evidence delivery, and host-noise isolation are not measured."
    ]
    return {"processes": process_rows, "process_count": len(process_rows), "cell_count": len(cells),
            "expected_cell_count": 72, "per_population_fanout_summary": summary,
            "matrix_complete": len(cells) == 72 and len(process_rows) == 9 and not errors,
            "complete_lifecycle_economics_pass": False, "limitations": limitations,
            "errors": errors}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", type=Path, required=True)
    ap.add_argument("--results", type=Path, required=True)
    ns = ap.parse_args()
    reports = []
    for pop in ("DEV", "SELECT", "STRESS"):
        reports.append(verify_parity(ns.root / "data" / f"{pop}.tsv", ns.results / f"H0-H4-PARITY-{pop}-V03.jsonl"))
    controls = json.loads((ns.results / "A003-H1-H4-CONTROLS-V04.json").read_text(encoding="utf-8"))
    controls_ok = (controls["receipt_controls"] == controls["receipt_refusals"] == 5
                   and controls["signed_zero_preserved"] is True
                   and controls["HG1_pass"] and controls["HG2_pass"] and controls["HG3_control_pass"]
                   and controls["HG4_control_pass"] and controls["stale_summary_leaks"] == 0
                   and controls["binade_crossing_common_translation"] is True
                   and controls["densifying_low_rebase"] is False and controls["densifying_high_rebase"] is True
                   and controls["clean_readmission_pass"] is True)
    baseline = verify_baseline(ns.root)
    checkpoint = verify_checkpoint(ns.root, ns.results)
    native_build = verify_native_build(ns.root, ns.results)
    economics = verify_economics(ns.root, ns.results)
    result = {"schema": "CHIASMA-F01R-A003-INDEPENDENT-VERIFY-V06", "baseline": baseline,
              "populations": reports, "controls_pass": controls_ok, "checkpoint": checkpoint, "native_build": native_build,
              "economics": economics,
              "all_parity_pass": all(r["mismatches"] == 0 and r["missing"] == 0 for r in reports),
              "H0_pass": baseline["pass"] and native_build["prior_h0_gate"], "H4_checkpoint_pass": checkpoint["pass"],
              "build_pass": native_build["pass"], "H5_matrix_pass": economics["matrix_complete"],
              "HG5_pass": economics["complete_lifecycle_economics_pass"],
              "qualification": "HOLD"}
    print(json.dumps(result, sort_keys=True, separators=(",", ":")))
    return 0 if result["H0_pass"] and result["controls_pass"] and result["all_parity_pass"] and result["H4_checkpoint_pass"] and result["build_pass"] and result["H5_matrix_pass"] else 2


if __name__ == "__main__":
    sys.exit(main())
