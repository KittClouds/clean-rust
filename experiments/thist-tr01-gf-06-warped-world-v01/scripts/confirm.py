"""Confirmation on fresh seeds, after the source was fixed.  The criteria below are written before the run and the
source hash is recorded.  Seeds here were used by no earlier run.

usage: python -B confirm.py
writes results/confirm/{lock.json, *.json, verdict.json}
"""
import hashlib
import json
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "results" / "confirm"
GF02 = "D:/thist-tr01-gf-02-data"
SEEDS = {"e_numeric": 990001, "e_forest": 990002, "e_validity": 990003, "e_real": 990004}
CRITERIA = [
    "C1 numerics: no enclosure, closed-form, parameter-box, hostile-containment, angle-envelope or word-envelope failure",
    "C2 forest: front DP equals enumeration, no order certificate contradicted, dwell filter rejects no improving case",
    "C3 validity: every sound engine has zero wrong rankings, zero stored-bound violations, exact portal front, no false immunity",
    "C4 negative control: immunity-validates-cache returns at least one wrong ranking on the adversarial sequences",
    "C5 real tree: every engine has zero wrong rankings",
    "C6 reference: separately written Python agrees on the fresh traces",
]


def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    if (OUT / "verdict.json").exists():
        raise SystemExit("already scored once; a rerun needs a new directory and new seeds")
    files = sorted(p for d in ["native/src", "native/tests", "native-tq4/src", "scripts"] for p in (ROOT / d).rglob("*")
                   if p.is_file() and "__pycache__" not in p.parts)
    lock = {"criteria": CRITERIA, "seeds": SEEDS, "sources": {p.relative_to(ROOT).as_posix(): sha(p) for p in files}}
    (OUT / "lock.json").write_text(json.dumps(lock, indent=1))

    nat = ROOT / "native"
    def run(cmd, cwd=nat):
        p = subprocess.run([str(c) for c in cmd], cwd=cwd, capture_output=True, text=True)
        if p.returncode:
            raise SystemExit(f"{cmd}\n{p.stdout[-2000:]}\n{p.stderr[-2000:]}")

    exe = lambda n: nat / "target" / "release" / f"{n}.exe"
    run(["cargo", "build", "--release", "--offline", "-j", "3"])
    run(["cargo", "test", "--release", "--offline", "-j", "3"])
    run([exe("e_numeric"), OUT / "r05a.json", OUT / "ref-numeric.json", SEEDS["e_numeric"]])
    run([exe("e_forest"), OUT / "r05b.json", OUT / "ref-forest.json", SEEDS["e_forest"]])
    run([exe("e_validity"), OUT / "r05c.json", OUT / "ref-validity.json", SEEDS["e_validity"]])
    run([exe("e_real"), f"{GF02}/r01/h0scale-tree.json", f"{GF02}/r00/h0scale-hybrid-docs.f32", OUT / "r05e-real.json", SEEDS["e_real"]])
    run([sys.executable, "-I", "-B", ROOT / "scripts" / "ref_independent.py", OUT, OUT / "reference.json"], ROOT)

    load = lambda n: json.loads((OUT / n).read_text())
    a, b, c, e, r = (load(n) for n in ["r05a.json", "r05b.json", "r05c.json", "r05e-real.json", "reference.json"])
    cert, fc, lo = a["certificates"], a["frame_coupling"], a["log_observations"]
    sound = [x for s in c["sequences"] for x in s["engines"] if x["engine"] != "unsound_control"]
    unsound = sum(x["wrong_rankings"] for s in c["sequences"] if s["adversarial"] for x in s["engines"] if x["engine"] == "unsound_control")
    re = c["reattachment"]
    observed = {
        "C1": [cert["f64_enclosure_failures_vs_exact_140bit"], cert["closed_form"]["failures"], cert["parameter_boxes"]["failures"],
               cert["hostile"]["containment_failures"], lo["quantized_anchor_envelope"]["failures"],
               fc["intrinsic_envelope"]["envelope_violations"]],
        "C2": [sum(x["mismatches"] for x in b["fronts"]), sum(x["contradicted_by_diagnostic"] for x in b["dominance"]["methods"]),
               b["dwell_filter"]["improving_but_rejected"]],
        "C3": [sum(x["wrong_rankings"] for x in sound), sum(s["stored_bound_violations"] for s in c["sequences"]),
               re["portal_front_wrong"], re["portal_test_false_immunity"], re["structural_false_immunity"],
               c["envelopes"]["net_ratio_violations"]],
        "C4": unsound,
        "C5": sum(x["wrong"] for run_ in e["runs"] for x in run_["engines"]),
        "C6": [r["forest"]["discretised_paths_below_formula"], r["forest"]["max_relative_difference"],
               r["validity"]["differing"], r["numeric"]["outside_interval"]],
    }
    passed = {
        "C1": not any(observed["C1"]), "C2": not any(observed["C2"]), "C3": not any(observed["C3"]),
        "C4": unsound > 0, "C5": observed["C5"] == 0,
        "C6": observed["C6"][0] == 0 and observed["C6"][1] < 1e-12 and observed["C6"][2] == 0 and observed["C6"][3] == 0,
    }
    verdict = {"passed": passed, "observed": observed, "all_passed": all(passed.values()),
               "lock_sha256": sha(OUT / "lock.json")}
    (OUT / "verdict.json").write_text(json.dumps(verdict, indent=1))
    print(json.dumps(verdict, indent=1))


main()
