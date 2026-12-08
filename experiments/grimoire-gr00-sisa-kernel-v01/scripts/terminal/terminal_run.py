#!/usr/bin/env python3
"""Run the three evaluators on a generated population and apply the exact gates (standard library only).

Usage: python -I terminal_run.py <population-dir> <out-dir> <rust-exe> <v03-py> <r3-py>
"""
import hashlib
import json
import pathlib
import subprocess
import sys

pop, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
cmds = {"A": [sys.argv[3]], "B": [sys.executable, "-I", sys.argv[4]], "C": [sys.executable, "-I", sys.argv[5]]}
sha = lambda b: hashlib.sha256(b).hexdigest()
manifest = json.loads((pop / "manifest.json").read_text(encoding="utf8"))
for name, digest in manifest["files"].items():
    assert sha((pop / name).read_bytes()) == digest, f"population file changed: {name}"
expect = json.loads((pop / "expect.json").read_text(encoding="utf8"))
failures = []


def fail(kind, detail):
    failures.append({"kind": kind, "detail": detail[:400]})


def run(k, path):
    p = subprocess.run(cmds[k] + [str(path)], capture_output=True, timeout=1800)
    return p.returncode, p.stdout


def parse(stdout):
    rows = {}
    for line in stdout.decode("utf8").split("\n"):
        if not line:
            continue
        f = line.split("\t")
        rows.setdefault(f"{f[0]}\t{f[1]}", []).append(f[2:])
    return rows


def kv(fields):
    return dict(x.split("=", 1) for x in fields if "=" in x)


def check_result(label, key, exp, fields):
    got = kv(fields)
    if fields[0] != exp["op"] or fields[1] != exp["completion"] and fields[0] == "ASK":
        return fail(label, f"{key}: expected {exp} got {fields}")
    if exp["op"] == "ASK":
        ok = int(got["steps"]) == exp["steps"]
        if exp["completion"] == "COMPLETE":
            ok = ok and fields[2] == exp["status"] and got["snapshot"] == exp["snapshot"]
    else:
        ok = (fields[1] == exp["completion"] and int(got["steps"]) == exp["steps"] and got["domain"] == exp["domain"]
              and got["classes"] == exp["classes"] and got.get("next") == exp["next"]
              and got["snapshot"] == exp["snapshot"])
    if not ok:
        fail(label, f"{key}: expected {exp} got {fields}")


summary = {"outputs": {}}
rows_by_set = {}
for name in ("valid", "invalid", "meta", "directed"):
    results = {k: run(k, pop / f"{name}.gr00") for k in cmds}
    for k, (code, stdout) in results.items():
        (out / f"{name}.{k}.txt").write_bytes(stdout)
        summary["outputs"][f"{name}.{k}"] = {"exit": code, "lines": stdout.count(b"\n"), "sha256": sha(stdout)}
        if code != 0:
            fail("exit", f"{name} {k} exit {code}")
    if len({stdout for _, stdout in results.values()}) != 1:
        a = results["A"][1].split(b"\n")
        for k in ("B", "C"):
            b = results[k][1].split(b"\n")
            diff = [(x, y) for x, y in zip(a, b) if x != y]
            if diff or len(a) != len(b):
                fail("differential", f"{name} A-{k}: {len(diff)} lines differ; first {diff[:1]}")
    rows_by_set[name] = {k: parse(results[k][1]) for k in cmds}
    if run("A", pop / f"{name}.gr00")[1] != results["A"][1]:
        fail("replay", f"{name}: candidate output differs on replay")

for k in cmds:
    for name in ("valid", "meta"):
        rows = rows_by_set[name][k]
        for key, exp in expect[name].items():
            got = rows.get(key)
            if not got or len(got) != 1:
                fail(f"{name}:{k}", f"{key}: {len(got or [])} lines")
            else:
                check_result(f"{name}:{k}", key, exp, got[0])
        admitted_errors = [key for key, v in rows.items() if any(f[0] == "OP_ERROR" for f in v)]
        if admitted_errors:
            fail(f"{name}:{k}", f"{len(admitted_errors)} unexpected errors, first {admitted_errors[0]}")

    rows = rows_by_set["invalid"][k]
    expected_error_lines = 0
    for key, exp in expect["invalid"].items():
        parts = key.split("\t")
        if parts[1] == "*":
            found = [f for rk, v in rows.items() if rk.split("\t")[0] == parts[0] for f in v if f[0] == "OP_ERROR"]
        else:
            found = [f for f in rows.get(f"{parts[0]}\t{parts[1]}", []) if f[0] == "OP_ERROR"]
        expected_error_lines += 1
        if len(found) != 1 or found[0][1] != exp["class"] or found[0][2] != exp["code"]:
            fail(f"invalid:{k}", f"{key}: expected {exp['class']}:{exp['code']} got {found[:3]}")
    source = (pop / "invalid.gr00").read_text(encoding="ascii").split("\n")
    for key, exp in expect["invalid"].items():
        if "at" not in exp:
            continue
        fid = key.split("\t")[0]
        for rk, v in rows.items():
            if rk.split("\t")[0] == fid and v[0][0] == "OP_ERROR":
                line = source[int(rk.split(":")[1]) - 1]
                if not line.startswith(exp["at"]):
                    fail(f"invalid-line:{k}", f"{fid}: reported on {line[:40]!r}, expected {exp['at']}")
    total_errors = sum(1 for v in rows.values() for f in v if f[0] == "OP_ERROR")
    if total_errors != expected_error_lines:
        fail(f"invalid:{k}", f"{total_errors} error lines for {expected_error_lines} faults")

    rows = rows_by_set["directed"][k]
    for key, want in expect["directed"].items():
        f = rows[key][0]
        got = kv(f).get("classes") if f[0] == "FIND" else f[2]
        if got != want:
            fail(f"directed:{k}", f"{key}: expected {want} got {got}")
    states = [f for key, v in rows.items() if key.startswith("atomicity\t") for f in v if f[0] == "STATE"]
    if len(states) != 2 or states[0] != states[1]:
        fail(f"directed:{k}", "rejection changed state")

    rows = rows_by_set["meta"][k]
    for pair in expect["pairs"]:
        a, b = rows[f"{pair['fixture']}\t{pair['a']}"][0], rows[f"{pair['fixture']}\t{pair['b']}"][0]
        x, y = kv(a), kv(b)
        if pair["same"] == "status":
            ok = a[2] == b[2]
        else:
            status = (x.get("classes") == y.get("classes")) if a[0] == "FIND" else a[2] == b[2]
            ok = status and x["steps"] == y["steps"] and x["semantic"] == y["semantic"]
            if pair["same"] == "whitespace":
                ok = ok and x["source"] != y["source"]
        if not ok:
            fail(f"pair:{k}", f"{pair}")

bad = sorted(p for p in manifest["files"] if p.startswith("format-"))
for name in bad:
    for k in cmds:
        code, stdout = run(k, pop / name)
        if code != 2 or stdout:
            fail(f"format:{k}", f"{name}: exit {code}, {len(stdout)} stdout bytes")

# Uniqueness as declared: distinct semantic identity among counted valid programs.
semantic = [kv(v[0])["semantic"] for key, v in rows_by_set["valid"]["A"].items()
            if key.split("\t")[1][0] in "qf" and "semantic" in kv(v[0])]
summary["distinct_semantic_identities_among_completed_valid"] = len(set(semantic))
summary["completed_valid_with_identity"] = len(semantic)
if len(set(semantic)) != len(semantic):
    fail("uniqueness", "two counted valid programs share a semantic identity")
summary["format_files"] = len(bad)
summary["counts"] = manifest["counts"]
summary["failures_total"] = len(failures)
summary["failures_by_kind"] = {}
for f in failures:
    summary["failures_by_kind"][f["kind"]] = summary["failures_by_kind"].get(f["kind"], 0) + 1
summary["first_failures"] = failures[:30]
summary["pass"] = not failures
(out / "result.json").write_bytes((json.dumps(summary, indent=1) + "\n").encode())
print(json.dumps({k: summary[k] for k in ("pass", "failures_total", "failures_by_kind", "counts",
      "distinct_semantic_identities_among_completed_valid", "completed_valid_with_identity")}))
for f in failures[:12]:
    print(f["kind"], f["detail"])
sys.exit(0 if not failures else 1)
