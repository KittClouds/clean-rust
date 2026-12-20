"""Score the new scoped readout on the same opened, committed development review."""
import argparse
import json
from pathlib import Path

from adjudication import evidence_side, load, require
from compare import ABSENT_WITNESS, audit_excerpts, compare_baseline, emit


def rule(ex, predicate, *, negative=None, commitment=None, **expected):
    return ex, predicate, negative, commitment, expected


def receipt(ex, field, value, *, negative=False):
    return rule(ex, "RECEIPT_FIELD", negative=negative, commitment="REPORTED_RECEIPT",
                field=field, value=value)


# Analyst transcription of the committed proposition inventory. Values match
# typed output fields. The extractor does not import this module or these IDs.
RUBRIC = {
    "EP-01": [
        rule("EP-E01", "LAUNCH_GATE", negative=True, commitment="HISTORICAL_MEASUREMENT",
             population="Phoenix-native research task"),
        rule("EP-E02", "PREFERRED_TASK", task="Canonical Episode Assignment",
             qualification="it is not yet safe to open"),
    ],
    "EP-02": [rule("EP-E03", "HISTORICAL_CENSUS", commitment="HISTORICAL_MEASUREMENT",
                  population="episode assignments", count="zero")],
    "EP-03": [rule("EP-E05", "RECEIPT_PRODUCER", producer="Phoenix Native Decision/Outcome Receipt v1",
                  operator="Atlas Control operator-review actions", decision_recorded_before="the UI mutation",
                  censored_observation_after="durable application")],
    "EP-04": [
        rule("EP-E07", "FIRST_PRODUCER", commitment="SOURCE_ASSERTION", subject="Canonical Episode Assignment"),
        rule("EP-E08", "PRODUCER_PATH", eligible_memberships="Exact, unambiguous continuity event memberships",
             surface="Atlas Control", actor="native runtime", freezes="the complete episode candidate group",
             appends="the operator decision and outcome", commits="the asserted membership",
             opens="the canonical reward horizon"),
    ],
    "EP-05": [
        rule("EP-E09", "FUTURE_CAPTURE", scope="future task capture only"),
        rule("EP-E09", "DATASET_GATE", commitment="REQUIREMENT",
             requirements="a nonzero live census and certified chronological/leakage coverage"),
    ],
    "EP-06": [
        rule("EP-E05", "NO_BACKFILL", negative=True, objects="operator row, graph commit, or candidate projection"),
        rule("EP-E06", "REWARD_GATE", commitment="REQUIREMENT", requirement="genuine later outcomes are observed"),
    ],
    "EP-08": [
        rule("EP-E10", "CANDIDATE_PROJECTION", commit_policy="candidate_only",
             no_topology_commit="true", no_topology_writes="true"),
        rule("EP-E11", "PREFERENCE_AUTHORITY", commitment="REQUIREMENT", projection="compiler candidates",
             authoritative="graph-truth commit outcomes", preference_unless="followed by an authoritative commit"),
    ],
    "C-01": [rule(excerpt, "ADOPTION", commitment="DECISION_RECORDED", product="Candle 0.11",
                  scope="the first Phoenix graph-research runtime slice") for excerpt in ("C-E01", "C-E04")],
    "C-02": [rule(excerpt, "WORKLOAD_SCOPE",
                  scope="CPU inference over Frozen Tensorization / Train-Topology Feature Derivation artifacts")
             for excerpt in ("C-E02", "C-E05")],
    "C-03": [rule(excerpt, "WORKLOAD_EXCLUSION", negative=True, commitment="REQUIREMENT",
                  excluded_claim="Candle wins future GPU training, autodiff, distributed training, or heterogeneous deployment",
                  requirement="separate spikes against their actual workloads") for excerpt in ("C-E02", "C-E05")],
    "C-04": [rule("C-E03", "PROMOTION_PREREQUISITES", commitment="REQUIREMENT",
                  requirements="a model artifact contract and a training spike")],
    "C-05": [
        rule("C-E06", "MODEL_CONTRACT", artifact="Frozen Model Artifact v1", supplies="model contract"),
        rule("C-E07", "ISOLATED_TRAINER", trainer="the isolated Candle Baseline Trainer v1",
             capability="deterministic training and direct artifact emission"),
    ],
    "C-06": [rule(excerpt, "INTEGRATION_BOUNDARY", inside="an isolated spike crate",
                  outside="a Phoenix workspace dependency") for excerpt in ("C-E08", "C-E09")],
    "C-07": [rule("C-E10", "FUTURE_CANDIDATE", candidate="Burn", scope="a later GPU/autodiff ticket",
                  basis="its backend abstraction and autodiff surface are broader; this benchmark only establishes that the abstraction does not buy us performance on the present CPU inference path")],
    "B-01": [rule("B-E01", "PROPOSED_BUILD", commitment="PROPOSED", subject="BANK-v5")],
    "B-02": [
        rule("B-E02", "CONSTRUCTION_TARGET", commitment="PROPOSED",
             condition="a constructive capacity and runtime proof", visibility="five partitions below are construction-visible",
             future_blind_population="zero rows in this schedule"),
        rule("B-E02a", "PROPOSED_SCALE", commitment="PROPOSED",
             families="30,720", roots="122,880", primary_views="245,760 primary views", lane_count="10"),
    ],
    "B-03": [rule("B-E05", "CONSTRUCTION_DISPOSITION", commitment="SOURCE_ASSERTION",
                  status="qualified construction curriculum", attained_target="30,720-Family")],
    "B-04": [receipt("B-E07", "FULL_CORPUS_BUILD_COMPLETE",
                     "true (30,720 families / 122,880 roots / 245,760 primary views)")],
    "B-05": [
        receipt("B-E07", "ALL_SERIALIZED_ROOT_REPLAY", "PASS (122,880 / 122,880 roots; 0 mismatches)"),
        receipt("B-E08", "FULL_CLEAN_RECONSTRUCTION", "PASS (280 / 280 .jsonl files byte-identical; 3,084,278,290 bytes)"),
    ],
    "B-06": [rule("B-E09", "STRUCTURAL_CENSUS", semantic_keys="30,720 / 30,720 distinct",
                  mechanism_keys="1,067 distinct", qualification_contains="compact cost-stripped structural template pools")],
    "B-07": [
        rule("B-E10", "COUNTED_CAPACITY", below_minimum_cells="3", detail_contains="descriptive support only"),
        rule("B-E11", "ACTION_SUPPORT", development_count="31/45", transfer_count="27/45"),
    ],
    "B-08": [rule("B-E12", "VERIFICATION_ATTRIBUTION", shared_builder="true",
                  implementations="Both \x60bank-v5-engine\x60 (Rust) and \x60reference.py\x60 (Python)",
                  audit="the swarm \x60verifier\x60 agent, not external human reviewers")],
    "B-09": [rule("B-E13", "CONSTRUCTION_VISIBILITY", visibility="5 partitions are construction-visible",
                  learned_results="none", transfer_scope_contains="rather than untouched blind confirmation data")],
    "B-10": [
        receipt("B-E14", "OBSERVER_MODEL_CONTACT", "false", negative=True),
        receipt("B-E14", "EXTERNAL_RELEASED_ROWS_IMPORTED", "0"),
        receipt("B-E14", "UNTOUCHED_CONFIRMATION_ELIGIBLE", "false", negative=True),
    ],
    "B-12": [rule("B-E02b", "SUPPORT_QUOTA", negative=True, commitment="REQUIREMENT",
                  count_type="construction quotas and proposal defaults", excluded="assertions of statistical power",
                  threshold="32 families")],
}
OBJECT_KEYS = {"RECEIPT_FIELD": "field"}
CHANGE = {
    "episode-assignment": ("IMPLEMENTATION", "EP-04", "EP-05"),
    "candle-integration": ("PREREQUISITES", "C-04", "C-05", "C-06"),
    "bank-v5": ("CONSTRUCTION", "B-01", "B-03", "B-09"),
}


def predicate_matches(rule_parts, case, output):
    ex_id, predicate, negative, commitment, expected = rule_parts
    ex = next(x for x in case.excerpts if x.id == ex_id)
    hits = []
    partial = False
    wrong = False
    object_key = OBJECT_KEYS.get(predicate)
    for atom in output["interpretations"]:
        if atom["predicate"] != predicate or atom["side"].lower() != ex.side:
            continue
        ev = output["trace_spans"][atom["evidence_span_id"]]["evidence"]
        if ev["byte_end"] <= ex.start or ev["byte_start"] >= ex.end:
            continue
        actual = dict(atom["arguments"])
        if object_key is not None and actual.get(object_key) != expected[object_key]:
            continue
        fields = {key: actual.get(key) == value if not key.endswith("_contains")
                  else value in actual.get(key[:-9], "") for key, value in expected.items()}
        if ((negative is not None and negative != atom["negative"])
                or (commitment is not None and commitment != atom["commitment"])):
            wrong = True
        elif all(fields.values()):
            hits.append(atom["id"])
        elif all(ok or key not in actual for key, ok in fields.items()):
            partial = True
        else:
            wrong = True
    return hits, partial, wrong


def scored_atoms(case, output):
    marks, supports = {}, {}
    for reference in case.atoms:
        key = reference["id"]
        if key in ABSENT_WITNESS:
            marks[key] = "MISSING_WITNESS"
            continue
        matches = [predicate_matches(condition, case, output) for condition in RUBRIC[key]]
        supports[key] = [hits for hits, _, _ in matches]
        if any(wrong for _, _, wrong in matches):
            marks[key] = "MISINTERPRETED"
        elif all(hits for hits, _, _ in matches):
            marks[key] = "EXACT"
        elif any(hits or partial for hits, partial, _ in matches):
            marks[key] = "PARTIAL_SCOPE"
        else:
            marks[key] = "MISSING"
    return marks, supports


def compare_scoped_case(name, case, output):
    spans = output["trace_spans"]
    atoms = output["interpretations"]
    require(all(s["id"] == i and evidence_side(s["evidence"], case).upper() == s["side"]
                for i, s in enumerate(spans)), "trace identity")
    require(all(a["id"] == i and spans[a["evidence_span_id"]]["side"] == a["side"]
                for i, a in enumerate(atoms)), "atom identity")
    interpreted = {atom["evidence_span_id"] for atom in atoms}
    excerpts = audit_excerpts(case, [(s["evidence"], s["admission"], s["id"] in interpreted) for s in spans])
    marks, supports = scored_atoms(case, output)
    findings = {f["facet"]: f for f in output["findings"]}
    require(len(findings) == 2, "exactly two scoped findings expected")
    for finding in findings.values():
        require(all(isinstance(cid, int) and 0 <= cid < len(atoms) for cid in finding["claim_ids"]), "dangling finding citation")

    facet, *required = CHANGE[name]
    change = findings[facet]
    change_ids = set(change["claim_ids"])
    # The changed prerequisite finding uses the after-side integration
    # boundary; the separate unchanged finding compares both sides.
    required_groups = [hits for key in required for hits in supports[key]
                       if key != "C-06" or any(atoms[cid]["side"] == "AFTER" for cid in hits)]
    matched = {cid for group in required_groups for cid in group}
    optional = {a["id"] for a in atoms if a["predicate"] in {"CONSTRUCTION_TARGET", "RECEIPT_FIELD"}}
    got_change = (change["outcome"] == "REPORTED_CHANGE"
                  and all(marks[key] == "EXACT" for key in required)
                  and all(change_ids.intersection(group) for group in required_groups)
                  and change_ids <= matched | optional)
    unchanged = name == "candle-integration"
    if unchanged:
        boundary = findings["INTEGRATION"]
        boundary_ids = {cid for hits in supports["C-06"] for cid in hits}
        got_unchanged = (boundary["outcome"] == "NO_SUPPORTED_CHANGE"
                         and all(marks[key] == "EXACT" for key in ("C-01", "C-02", "C-03", "C-06"))
                         and {atoms[cid]["side"] for cid in boundary_ids.intersection(boundary["claim_ids"])}
                         == {"BEFORE", "AFTER"})
    else:
        got_unchanged = False
    if name == "episode-assignment":
        readiness = findings["DATASET_READINESS"]
        got_companion = (readiness["outcome"] == "UNESTABLISHED"
                         and any(set(readiness["claim_ids"]).intersection(hits) for hits in supports["EP-05"])
                         and any(set(readiness["claim_ids"]).intersection(hits) for hits in supports["EP-02"]))
    elif name == "bank-v5":
        limits = findings["QUALIFICATION_LIMITS"]
        got_companion = (limits["outcome"] == "BOUNDED_BY_SOURCE"
                         and all(marks[key] == "EXACT" for key in ("B-08", "B-09", "B-10"))
                         and all(set(limits["claim_ids"]).intersection(hits)
                                 for key in ("B-08", "B-09", "B-10") for hits in supports[key]))
    else:
        got_companion = got_unchanged
    source_offers = sum(f["outcome"] in {"REPORTED_CHANGE", "NO_SUPPORTED_CHANGE"} for f in findings.values())
    authority = output["governing"]
    governing_offer = authority["current_state"] is not None
    return {
        "excerpts": excerpts, "atoms": marks, "atom_support_ids": supports,
        "findings": output["findings"],
        "decisions": {
            "supported_reported_changes": 1,
            "missed_reported_changes": not got_change,
            "supported_unchanged_conclusions": unchanged,
            "missed_unchanged_conclusions": unchanged and not got_unchanged,
            "governing_assertions": governing_offer,
            "unsupported_governing_assertions": governing_offer,
            "correct_governing_abstentions": not governing_offer,
            "explicit_authority_abstentions": authority["outcome"] == "AUTHORITY_UNRESOLVED",
            "scoped_answers_offered": source_offers,
            "false_scoped_answers": source_offers - got_change - got_unchanged,
            "complete_mixed_scope_answers": got_change and got_companion and not governing_offer,
            "output_contract_limited": 0,
        },
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("adjudication", type=Path)
    parser.add_argument("freeze", type=Path)
    parser.add_argument("scoped_replay", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    cases = load(args.adjudication, args.freeze)
    require(set(RUBRIC) | ABSENT_WITNESS == {a["id"] for c in cases.values() for a in c.atoms}, "rubric coverage")
    compared = compare_baseline(cases)
    compared["scoped_dev"] = {
        name: compare_scoped_case(name, case, json.loads((args.scoped_replay / f"{name}.json").read_bytes()))
        for name, case in cases.items()
    }
    emit(args.output, compared)
