"""Negative controls of the frozen adjudicator and driver rules, on synthetic seed directories."""
import json
import pathlib
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import adjudicate  # noqa: E402
import run_terminal  # noqa: E402

KINDS = ([("beneficial", "instance")] * 32 + [("irrelevant", "applicable-vocabulary")] * 32
         + [("harmful", "near-miss")] * 11 + [("harmful", "cost-level-competitor")] * 11
         + [("harmful", "observational-mimic")] * 10 + [("ambiguous", "sharing-pattern")] * 32)


def fixture():
    certs, rows = [], []
    for i, (cls, kind) in enumerate(KINDS):
        identified = kind not in adjudicate.UNIDENTIFIED_BY_DESIGN
        certs.append({"task": f"t{i}", "class": cls, "kind": kind, "consistent": 1,
                      "identified": identified, "equivalence_sampled": False})
        for arm, cost in (("B0", 1000), ("B2", 100), ("P", 2000)):
            rows.append({"task": f"t{i}", "arm": arm, "class": cls, "kind": kind,
                         "outcome": "MINIMAL_CONSISTENT" if identified else "MINIMAL_AMBIGUOUS",
                         "correct": identified, "holds_target": True, "evaluated": cost, "generated": cost,
                         "expansions": 0, "k0_steps": 0, "classes_sampled": False,
                         "wall_seconds": cost / 1000, "recruit_seconds": 0.0})
    acquisition = {"discovery_seconds": 0.0, "methods": [
        {"method": "B0", "total_bits": 1000}, {"method": "B2", "total_bits": 600, "seconds": 1.0}]}
    reconstruction = [{"arm": "B2", "checks": 2, "passed": 2}]
    return certs, rows, acquisition, reconstruction


def run(change=lambda *_: None):
    certs, rows, acquisition, reconstruction = fixture()
    change(certs, rows, reconstruction)
    with tempfile.TemporaryDirectory() as t:
        d = pathlib.Path(t)
        (d / "w4-certificates.json").write_text(json.dumps(certs))
        (d / "w4-rows.jsonl").write_text("".join(json.dumps(r) + "\n" for r in rows))
        (d / "w1-acquisition.json").write_text(json.dumps(acquisition))
        (d / "reconstruction.json").write_text(json.dumps(reconstruction))
        return adjudicate.adjudicate_seed(d)


def row(rows, arm, task):
    return next(r for r in rows if r["arm"] == arm and r["task"] == task)


def verdicts(s):
    return {k: v["verdict"] for k, v in s["claims"].items()}


def main():
    clean = run()
    assert set(verdicts(clean).values()) == {"PASS"}, verdicts(clean)
    assert adjudicate.disposition([clean] * 3)["label"] == "QUALIFIED"
    assert adjudicate.disposition([clean] * 2)["label"] == "INCONCLUSIVE"

    def wrong_on_identified(c, rows, r):
        row(rows, "B2", "t0").update(holds_target=False, correct=False)
    s = run(wrong_on_identified)
    assert s["correctness"]["C1"] == "FAIL" and s["claims"]["T3"]["verdict"] == "FAIL"
    assert adjudicate.disposition([clean, clean, s])["label"] == "CORRECTNESS_FAILED"

    def mimic_guess(c, rows, r):
        row(rows, "B2", "t86").update(outcome="MINIMAL_CONSISTENT", holds_target=False)
    s = run(mimic_guess)
    assert s["correctness"]["C1"] == "PASS" and s["harm_on_unidentified"]["B2"]["incorrect_unique"] == 1

    def truncated(c, rows, r):
        row(rows, "B2", "t40").update(outcome="INCOMPLETE", correct=False, holds_target=False)
    s = run(truncated)
    assert s["claims"]["T5"]["verdict"] == "NOT_ESTABLISHED" and s["claims"]["T3"]["verdict"] == "NOT_ESTABLISHED"

    def costly_total(c, rows, r):
        row(rows, "B2", "t40").update(evaluated=200_000)
    s = run(costly_total)
    assert s["claims"]["T5"]["verdict"] == "FAIL" and s["claims"]["T2"]["verdict"] == "PASS"
    assert adjudicate.disposition([clean, clean, s])["label"] == "QUALIFIED_SCOPED_WITHOUT_MIXED_NET_UTILITY"

    def bad_reconstruction(c, rows, r):
        r[0]["passed"] = 1
    assert run(bad_reconstruction)["correctness"]["C2"] == "FAIL"

    def shortfall(c, rows, r):
        for i in range(4):
            c[i]["identified"] = False
    assert run(shortfall)["validity"]["shortfalls"] == ["beneficial"]

    def sampled(c, rows, r):
        for i in range(4):
            c[i]["equivalence_sampled"] = True
    assert not run(sampled)["validity"]["valid"]

    def mimic_identified(c, rows, r):
        c[86]["identified"] = True
    s = run(mimic_identified)
    assert s["validity"]["defects"] and adjudicate.disposition([clean, clean, s])["label"] == "HALTED_HARNESS_DEFECT"

    a = run_terminal.derive("m" * 64, "nonce", 1)
    assert a == run_terminal.derive("m" * 64, "nonce", 1) and len(set(a)) == 3
    assert a != run_terminal.derive("m" * 64, "nonce", 2) and a != run_terminal.derive("m" * 64, "other", 1)
    assert not set(a) & set(run_terminal.DEVELOPMENT_SEEDS)
    print("adjudicator and driver controls: all passed")


if __name__ == "__main__":
    main()
