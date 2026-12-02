"""Compare pinned WITNESS outputs against the precommitted source review."""
import argparse
from collections import Counter
import json
from pathlib import Path

from adjudication import MANIFEST_SHA256, evidence_side, load, require

ABSENT_WITNESS = {"EP-07", "C-08", "B-11"}


def rows(output, arm):
    if arm == "wtns002":
        trace = output["trace"]
        atom_spans = {atom["evidence_span_id"] for atom in trace["interpretations"]}
        return [
            (span["evidence"], span["admission"], span["id"] in atom_spans)
            for span in trace["spans"]
        ]
    decision = output["decision"]
    return [
        (item, "UNRESOLVED_RELEVANT", False) for item in decision["unread_spans"]
    ] + [
        (item["evidence"], "CONTEXT_ANCHOR" if item["reason"] == "section_heading"
         else "EXCLUDED_IRRELEVANT", False) for item in output["excluded_spans"]
    ] + [
        (item["evidence"], "CLAIM_CANDIDATE", True) for item in
        decision["prior_claims"] + decision["replacement_claims"]
        + output["negative_claims"] + output["proposed_claims"]
    ]


def audit_excerpts(case, trace):
    spans = [(evidence_side(ev, case), ev, admission, atom) for ev, admission, atom in trace]
    aud = {}
    for ex in case.excerpts:
        nonblank = {ex.start + j for j, b in enumerate(ex.raw) if b not in b" \t\r\n"}
        tiers = {}
        interpreted = False
        for side, ev, tier, atom in spans:
            if side != ex.side or ev["byte_start"] >= ex.end or ev["byte_end"] <= ex.start:
                continue
            overlap = nonblank.intersection(range(max(ev["byte_start"], ex.start), min(ev["byte_end"], ex.end)))
            if overlap:
                tiers.setdefault(tier, set()).update(overlap)
                interpreted |= atom
        retained = set().union(*(bits for tier, bits in tiers.items() if tier != "EXCLUDED_IRRELEVANT"))
        excluded = tiers.get("EXCLUDED_IRRELEVANT", set()) - retained
        unseen = nonblank - retained - excluded
        if retained == nonblank:
            admission = "RETAINED"
        elif excluded == nonblank:
            admission = "WRONGLY_EXCLUDED"
        elif excluded:
            admission = "PARTLY_EXCLUDED"
        else:
            admission = "UNACCOUNTED"
        aud[ex.id] = {
            "side": ex.side, "byte_start": ex.start, "byte_end": ex.end, "role": ex.role,
            "primary_excerpt": ex.id[-1].isdigit(),
            "admission": admission, "trace_tiers": sorted(tiers),
            "any_interpretation_cited": interpreted,
            "retained_uninterpreted": admission == "RETAINED" and not interpreted,
            "unaccounted_nonblank_bytes": len(unseen),
        }
    return aud


def baseline_atoms(case, output, arm):
    marks = {atom["id"]: ("MISSING_WITNESS" if atom["id"] in ABSENT_WITNESS else "MISSING")
             for atom in case.atoms}
    if "B-01" not in marks:
        return marks
    envelope = output["resolved"] if arm == "wtns002" else output
    old = envelope["proposed_claims"]
    new = envelope["decision"]["replacement_claims"]
    require(len(old) == len(new) == 1 and old[0]["value"] == "proposed"
            and new[0]["value"] == "qualified construction curriculum", "frozen BANK output mismatch")
    for item, excerpt in [(old[0], "B-E01"), (new[0], "B-E05")]:
        ev = item["evidence"]
        ex = next(ex for ex in case.excerpts if ex.id == excerpt)
        require(evidence_side(ev, case) == ex.side and ev["byte_start"] == ex.start
                and ev["byte_end"] == ex.end, excerpt)
    # Exact proposal commitment. The normalized disposition omits full-target
    # attainment and neither arm emits a scoped change from proposal to report.
    marks["B-01"] = "EXACT"
    marks["B-03"] = "PARTIAL_SCOPE"
    return marks


def summarize(by_arm):
    result = {}
    for arm, cases in by_arm.items():
        summary = Counter()
        for details in cases.values():
            excerpts = details["excerpts"]
            for excerpt in excerpts.values():
                if not excerpt["primary_excerpt"]:
                    summary["supplemental_excerpts"] += 1
                    summary["supplemental_" + excerpt["admission"].lower()] += 1
                    continue
                summary[excerpt["admission"]] += 1
                summary["excerpts"] += 1
                summary["retained_uninterpreted"] += excerpt["retained_uninterpreted"]
                if "QUALIFIES" in excerpt["role"]:
                    summary["adverse_excerpts"] += 1
                    summary["adverse_retained"] += excerpt["admission"] == "RETAINED"
            summary.update("atoms_" + mark.lower() for mark in details["atoms"].values())
            for key, count in details["decisions"].items():
                if type(count) is int or isinstance(count, bool):
                    summary[key] += count
        result[arm] = dict(summary)
    return result


def compare_baseline(cases):
    compared = {}
    for arm in ("wtns01", "wtns002"):
        per_case = {}
        for name, case in cases.items():
            output = case.outputs[arm]
            envelope = output.get("resolved", output)
            decision = envelope["decision"]
            offered = decision["current_state"] is not None
            per_case[name] = {
                "excerpts": audit_excerpts(case, rows(output, arm)),
                "atoms": baseline_atoms(case, output, arm),
                "decisions": {
                    "scalar_outcome": decision["outcome"],
                    "supported_reported_changes": 1, "missed_reported_changes": 1,
                    "supported_unchanged_conclusions": int(name == "candle-integration"),
                    "missed_unchanged_conclusions": int(name == "candle-integration"),
                    "correct_governing_abstentions": not offered,
                    "explicit_authority_abstentions": decision["outcome"] == "AUTHORITY_UNRESOLVED",
                    "governing_assertions": offered,
                    "unsupported_governing_assertions": offered,
                    "scoped_answers_offered": 0, "false_scoped_answers": 0,
                    "output_contract_limited": 1,
                },
            }
        compared[arm] = per_case
    return compared


def emit(path, compared):
    summary = summarize(compared)
    with path.open("x", encoding="utf-8", newline="\n") as output:
        json.dump({"adjudication_sha256": MANIFEST_SHA256, "summary": summary, "cases": compared},
                  output, indent=2, ensure_ascii=False)
        output.write("\n")
    print(json.dumps(summary, indent=2))


def args_for_comparison():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("adjudication", type=Path)
    parser.add_argument("freeze", type=Path)
    parser.add_argument("output", type=Path)
    return parser.parse_args()


if __name__ == "__main__":
    args = args_for_comparison()
    emit(args.output, compare_baseline(load(args.adjudication, args.freeze)))
