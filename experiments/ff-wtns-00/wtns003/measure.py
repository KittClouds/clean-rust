"""Combine a sealed comparison with independent semantic judgments."""
from collections import Counter
import argparse
import json
from pathlib import Path

from run import pin_case, require, sha, write


def trace(result):
    if "execution_error" in result:
        return []
    if "trace" in result:
        return result["trace"]["spans"]
    return result["trace_spans"]


def admission(case, pair, result):
    states = {}
    for excerpt in case.get("excerpts", []):
        side = pair[excerpt["side"]]
        wanted = set(range(excerpt["start"], excerpt["end"]))
        accepted, excluded = set(), set()
        for row in trace(result):
            e = row["evidence"]
            if (e["source_id"], e["version_id"]) != (side["source_id"], side["version_id"]):
                continue
            a = max(excerpt["start"], e["byte_start"])
            b = min(excerpt["end"], e["byte_end"])
            (excluded if row["admission"] == "EXCLUDED_IRRELEVANT" else accepted).update(range(a, b))
        # WTNS-002 stores trimmed spans line-by-line. Display whitespace does
        # not contribute to the retention denominator.
        raw = Path(side["path"]).read_bytes()
        wanted = {offset for offset in wanted if raw[offset] not in b" \t\r\n"}
        actual = (wanted & accepted) == wanted
        remaining = wanted - accepted
        outcome = "RETAINED" if actual else "EXCLUDED_OR_PARTIAL" if remaining & excluded else "UNACCOUNTED"
        states[excerpt["id"]] = {"adverse": excerpt["adverse"], "admission": outcome}
    return states


def assess(cohort, review, run, root):
    results = {}
    receipt = json.loads((run / "receipt.json").read_bytes())
    for case in cohort["cases"]:
        key = case["id"]
        pair, _ = pin_case(root, case)
        for arm, run_row in receipt["cases"][key].items():
            result = (run / arm / f"{key}.json").read_bytes()
            require(sha(result) == run_row["sha256"], f"output digest {key}/{arm}")
            graded = review["cases"][key][arm]
            raw = json.loads(result)
            counter = results.setdefault(arm, Counter())
            counter["questions"] += 1
            counter["execution_failures"] += run_row["execution_failed"]
            counter["complete"] += graded["complete"]
            facets = graded["facets"]
            require(set(facets) == {f["id"] for f in case["facets"]}, f"facets {key}/{arm}")
            atoms = graded["atoms"]
            require(set(atoms) == {a["id"] for a in case["atoms"]}, f"atoms {key}/{arm}")
            counter["facets_required"] += len(facets)
            counter["facets_discovered"] += sum(state != "MISSING" for state in facets.values())
            counter["facets_correct"] += sum(state == "EXACT" for state in facets.values())
            counter["irrelevant_facets"] += graded["irrelevant_facets"]
            for record in case["facets"]:
                if record["outcome"] in {"UNKNOWN", "CONFLICT"}:
                    continue
                counter["answerable_documentary_facets"] += 1
                counter["unnecessary_documentary_abstentions"] += facets[record["id"]] in {"MISSING", "ABSTAIN"}
            counter["atoms_required"] += len(atoms)
            counter["atoms_exact"] += sum(state == "EXACT" for state in atoms.values())
            counter["atoms_wrong"] += sum(state == "WRONG" for state in atoms.values())
            counter["atoms_partial"] += sum(state == "PARTIAL" for state in atoms.values())
            states = admission(case, pair, raw)
            counter["excerpts"] += len(states)
            counter["excerpts_retained"] += sum(x["admission"] == "RETAINED" for x in states.values())
            adverse = {name: x for name, x in states.items() if x["adverse"]}
            interpreted = graded["adverse"]
            require(set(interpreted) == set(adverse), f"adverse spans {key}/{arm}")
            counter["adverse_required"] += len(adverse)
            counter["adverse_admission_miss"] += sum(x["admission"] != "RETAINED" for x in adverse.values())
            counter["adverse_interpretation_miss_after_admission"] += sum(
                adverse[name]["admission"] == "RETAINED" and mark != "EXACT" for name, mark in interpreted.items()
            )
            counter["adverse_wrong_interpretation"] += sum(mark == "WRONG" for mark in interpreted.values())
            for count in ["documentary_offers", "false_documentary_offers", "governing_offers",
                          "false_governing_offers", "authority_correct"]:
                counter[count] += graded[count]
            counter["verified_output_evidence"] += run_row["verified_evidence_references"]
            group = "authority_established" if case["authority"]["outcome"] == "ESTABLISHED" else "authority_unestablished"
            counter[group] += 1
            counter[f"{group}_correct"] += graded["authority_correct"]
    return {arm: dict(totals) for arm, totals in results.items()}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("cohort", "review", "run", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    cohort = json.loads(args.cohort.read_bytes())
    review = json.loads(args.review.read_bytes())
    root = args.cohort.resolve().parent
    require(sha(args.cohort.read_bytes()) == json.loads((args.run / "receipt.json").read_bytes())["corpus_sha256"],
            "run must use the committed review")
    measures = assess(cohort, review, args.run, root)
    write(args.output.parent, args.output.name, measures)
    print(json.dumps(measures, indent=2))
