import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


VERIFIER = Path(__file__).with_name("verify_fixture_result_v03.py")
SPEC = importlib.util.spec_from_file_location("verify_fixture_result_v03", VERIFIER)
VERIFICATION = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(VERIFICATION)


def logged_evidence():
    values = [[0.0, 1.0, 2.0, 3.0]]
    views = []
    for name in ("anchor", "fact"):
        keys = [
            {"view": name, "history": "synthetic-h0", "neighborhood": "synthetic-n0",
             "candidate": f"candidate-{i}"}
            for i in range(4)
        ]
        view = {"view": name, "donor_keys": keys, "recipient_keys": keys}
        for head, other in (("1x", "half"), ("half", "1x")):
            for kind in ("intact", "functional", "original", "mid"):
                view[f"{kind}_{head}"] = values
            view[f"full_{head}_from_{other}"] = values
        views.append(view)
    from verify_fixture_result_v02 import expected_residuals

    return {
        "views": views,
        "residuals": [
            {"check": check, "max_abs": 0.0, "max_excess": -atol, "atol": atol, "rtol": rtol}
            for check, (atol, rtol) in expected_residuals().items()
        ],
    }


class FixtureVerifierTest(unittest.TestCase):
    def test_consistent_logged_evidence(self):
        VERIFICATION.cross_check_residuals(logged_evidence())

    def test_contradictory_absolute_residual(self):
        evidence = logged_evidence()
        evidence["residuals"][0]["max_abs"] = 1.0
        with self.assertRaisesRegex(ValueError, "absolute tolerance"):
            VERIFICATION.cross_check_residuals(evidence)

    def test_forged_absolute_excess(self):
        evidence = logged_evidence()
        evidence["residuals"][0]["max_excess"] = -1.0
        with self.assertRaisesRegex(ValueError, "absolute residual inconsistency"):
            VERIFICATION.cross_check_residuals(evidence)

    def test_raw_logit_comparison_disagrees_with_report(self):
        evidence = logged_evidence()
        for row in evidence["residuals"]:
            if row["check"] == "view1 functional parity 1x":
                row["max_abs"] = 3e-6
        with self.assertRaisesRegex(ValueError, "reported functional parity"):
            VERIFICATION.cross_check_residuals(evidence)

    def test_isolated_cli_replays_record(self):
        from verify_fixture_result_v02 import CHECKS

        evidence = logged_evidence()
        order = [f"candidate-{i}" for i in range(4)]
        permutation = [0, 2, 1, 3]
        evidence.update({
            "contrast": dict.fromkeys(("D", "W", "A_full", "B_full", "absolute_identity_residual"), 0.0),
            "join_negative": {
                "permutation": permutation,
                "recipient_candidates": order,
                "donor_candidates": [order[i] for i in permutation],
                "observed_rejection": True,
            },
            "interval_and_gate": {
                "reference_index": 49, "ordered_interval": [49, 78, 49],
                "tied_interval": [3.0, 3.0, 49], "positive_gate": True,
                "wrong_direction_gate": False, "actual_coverage": 0.9899098601905614,
                "narrower_coverage": 0.9833292657303027,
            },
        })
        fixture = {
            "schema": "jev-l1-stage-a-fixtures-v04", "status": "PASS", "seed": 20261112,
            "checks": dict.fromkeys(CHECKS, "PASS"), "head_vectors": 38, "evidence": evidence,
            "vectors_by_fixture": {"matrix": 28, "independent-parity": 4,
                                   "original-head-parity": 4, "candidate-permutation": 2},
        }
        with tempfile.TemporaryDirectory(prefix="jev-verifier-test-") as root:
            path = Path(root, "fabricated.json")
            path.write_text(json.dumps(fixture), encoding="utf-8")
            proc = subprocess.run(
                [sys.executable, "-I", "-B", str(VERIFIER), str(path)],
                cwd=root, check=True, capture_output=True, text=True, timeout=10,
            )
        self.assertEqual(json.loads(proc.stdout)["reported_residuals_validated"], 23)


if __name__ == "__main__":
    unittest.main()
