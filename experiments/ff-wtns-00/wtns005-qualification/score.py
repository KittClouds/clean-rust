"""Score committed predictions with the separate reviewer's frozen judgments."""
import argparse
from collections import Counter, defaultdict
from fractions import Fraction
import math
from pathlib import Path
from statistics import median

from contract import (
    ARMS, SIDES, cases_from, covered_ids, digest, load, pin, require, sources_for,
    verify_definition, write,
)

AXES = ("proposition","attribution","polarity","temporal","adverse")
JUDGMENTS = {"exact","wrong","missing","na"}


def checked_references(record, raw):
    refs = record["excerpts"]
    ids = set()
    adverse = set()
    for excerpt in refs:
        key, side = excerpt["id"], excerpt["side"]
        require(key not in ids and side in SIDES, "invalid reference identity")
        ids.add(key)
        lo, hi = excerpt["start"], excerpt["end"]
        require(type(lo) is int and type(hi) is int and 0 <= lo < hi <= len(raw[side]),
                "reference bounds invalid")
        data = raw[side][lo:hi]
        require(data.strip() and digest(data) == excerpt["sha256"], "reference span changed")
        data.decode()
        if excerpt["adverse"]:
            adverse.add(key)
    require(record["witness_sets"], "no complete witness alternative")
    for group in record["witness_sets"]:
        require(group and set(group) <= ids, "invalid required witness set")
    for pair in record["conflict_pairs"]:
        require(len(pair) == 2 and all(isinstance(group,list) and group and set(group) <= ids
                                       for group in pair), "invalid pair")
    claims = {}
    for claim in record["claims"]:
        require(claim["id"] not in claims and claim["excerpt_ids"] and set(claim["excerpt_ids"]) <= ids,
                "invalid claim references")
        claims[claim["id"]] = claim
    return refs, adverse, claims


def score_arm(case, raw, record, result, reviewed, relevance):
    refs, adverse, claims = checked_references(record,raw)
    menu = covered_ids(case, raw, refs, result["regions"], True)
    cite = covered_ids(case, raw, refs,[{"evidence":p["proposal"]["evidence"][0],"side":p["side"]}
                                       for p in result["proposals"]],False)
    witnesses = [set(ids) for ids in record["witness_sets"]]
    # Count each alternative only through the question-level endpoint.
    has_complete_set = any(required <= menu for required in witnesses)
    proposes_complete_set = any(required <= cite for required in witnesses)
    pairs = [set(a) | set(b) for a,b in record["conflict_pairs"]]
    counts = Counter({
        "cases":1, "complete_witness_cases":int(has_complete_set),
        "complete_witness_cases_cited":int(proposes_complete_set),
        "complete_excerpts":len(menu), "reference_excerpts":len(refs),
        "cited_excerpts":len(cite), "adverse_menu":len(adverse & menu),
        "adverse_cite":len(adverse & cite), "adverse_total":len(adverse),
        "conflict_pairs":len(pairs), "conflict_covered":sum(pair <= menu for pair in pairs),
        "conflict_cited":sum(pair <= cite for pair in pairs),
        "region_count":len(result["regions"]), "source_spans_verified":result["valid_spans"],
        "tokens":result["trace"]["token_charge"], "overhead":result["contextual_overhead"],
        "reviewed_regions":len(relevance), "irrelevant_regions":relevance.count("irrelevant"),
        "unclear_regions":relevance.count("unclear"),
        "emitted_proposals":len(result["proposals"]),
    })
    require(set(reviewed) == set(claims), "semantic reviewer omitted a claim")
    detail = {}
    for claim_id, claim in claims.items():
        labels = reviewed[claim_id]
        require(set(labels) == set(AXES) and set(labels.values()) <= JUDGMENTS and
                labels["proposition"] != "na", "invalid semantic judgment")
        needed = set(claim["excerpt_ids"])
        counts["reference_claims"] += 1
        if not needed <= menu:
            stage = "required_evidence_absent"
        elif not needed <= cite:
            stage = "admitted_not_fully_cited"
        else:
            counts["fully_cited_claims"] += 1
            for axis, value in labels.items():
                if value != "na":
                    counts[f"{axis}_applicable_fully_cited"] += 1
                    counts[f"{axis}_exact_fully_cited"] += value == "exact"
            if "wrong" in labels.values():
                stage = "fully_cited_semantic_error"
            elif "missing" in labels.values():
                stage = "fully_cited_semantic_omission"
            else:
                counts["fully_cited_exact_semantics"] += 1
                # The frozen prose verifier requires an independent structured basis.
                stage = "correct_unverified_documentary_proposal"
        counts[stage] += 1
        detail[claim_id] = {"stage":stage,"axes":labels}
    return {"counts":dict(counts),"menu_excerpts":sorted(menu),"cited_excerpts":sorted(cite),
            "claim_attribution":detail,"reviewer_expected_outcome":record["outcome"]}


def summarise(cases, results, predictions):
    outcome = {}
    for arm in ARMS:
        sums = Counter()
        timings = []
        peak = 0
        for case_id in cases:
            sums.update(results[case_id][arm]["counts"])
            raw = predictions[case_id][arm]
            timings.extend(raw["timings_ms"])
            peak = max(peak,raw["peak_python_traced_bytes"])
        timings.sort()
        outcome[arm] = {**sums, "median_ms":median(timings), "p95_ms":timings[math.ceil(len(timings)*0.95)-1],
                        "peak_python_traced_bytes":peak}
    return outcome


def pair(cases, results, predictions):
    families = defaultdict(list)
    exact_spend = []
    spends = {}
    for case_id, case in cases.items():
        families[case["family"]].append(case_id)
        a,b = (predictions[case_id][arm]["trace"]["token_charge"] for arm in ("incumbent","matched"))
        require(b <= a, "matched selector exceeded actual incumbent spend")
        spends[case_id] = {"incumbent":a,"matched":b,"unused":a-b}
        if a == b:
            exact_spend.append(case_id)
    family_results = {}
    effects = []
    for family, members in sorted(families.items()):
        fields = {arm:sum(results[c][arm]["counts"]["complete_witness_cases"] for c in members)
                  for arm in ARMS}
        effect = Fraction(fields["matched"] - fields["incumbent"], len(members))
        effects.append(effect)
        family_results[family] = {**fields,"cases":len(members),"paired_effect":float(effect)}
    effect = sum(effects)/len(effects)
    return {
        "families":family_results,"family_macro_paired_effect":float(effect),
        "families_improved":sum(e > 0 for e in effects),"families_regressed":sum(e < 0 for e in effects),
        "families_tied":sum(e == 0 for e in effects),"spend_by_case":spends,
        "same_exact_actual_spend_cases":exact_spend,
        "same_exact_actual_spend_results":{
            arm:sum(results[c][arm]["counts"]["complete_witness_cases"] for c in exact_spend)
            for arm in ("incumbent","matched")
        },
        "positive_menu_qualification":effect > 0,
        "qualification_scope":"this independently selected finite source suite",
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("packet","commitment","references","evaluator","run","judgments","out"):
        parser.add_argument(name,type=Path)
    args = parser.parse_args()
    verify_definition(args.evaluator)
    receipt = load(args.run/"prediction-receipt.json")
    paths = {"packet":args.packet,"reviewer_commitment":args.commitment,
             "evaluator":args.evaluator,"predictions":args.run/"predictions.json",
             "review_input":args.run/"review-input.json","score_map":args.run/"score-map.json"}
    for key,path in paths.items():
        require(pin(path) == receipt[f"{key}_sha256"], f"{key} changed after prediction commit")
    require(receipt["references_sha256_from_commitment"] == pin(args.references), "reference pin mismatch")
    case_rows = cases_from(args.packet)
    refs = load(args.references)["cases"]
    review = load(args.judgments)
    require(review["review_input_sha256"] == receipt["review_input_sha256"] and
            review["references_sha256"] == receipt["references_sha256_from_commitment"],
            "reviewer judgments do not bind frozen predictions and references")
    mapping = load(paths["score_map"])["cases"]
    predictions = load(paths["predictions"])["cases"]
    results = {}
    require(set(case_rows) == set(refs) == set(review["cases"]) == set(mapping) == set(predictions),
            "prediction and review cases differ")
    for case_id,case in case_rows.items():
        raw = sources_for(case,args.packet.parent.resolve())
        judges = review["cases"][case_id]
        require(set(judges["bundles"]) == set(mapping[case_id]), "bundle judgments absent")
        require(set(judges["regions"]) == {region for row in mapping[case_id].values()
                                          for region in row["region_sample"]}, "region judgments absent")
        require(set(judges["regions"].values()) <= {"relevant","irrelevant","unclear"}, "bad relevance label")
        results[case_id] = {}
        for arm_key,row in mapping[case_id].items():
            arm = row["arm"]
            results[case_id][arm] = score_arm(case,raw,refs[case_id],predictions[case_id][arm],
                                              judges["bundles"][arm_key],
                                              [judges["regions"][k] for k in row["region_sample"]])
    stats = {
        "evaluation_receipt_sha256":pin(args.run/"prediction-receipt.json"),
        "independent_judgments_sha256":pin(args.judgments),
        "aggregate":summarise(case_rows,results,predictions),
        "primary":pair(case_rows,results,predictions),
        "case_results":results,
    }
    write(args.out,stats)


if __name__ == "__main__":
    main()
