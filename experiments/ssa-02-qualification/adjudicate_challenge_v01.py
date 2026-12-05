"""Independent static adjudication of the Chief-authored SSA-02 bank.

This checks frozen inputs and escrowed references without importing a model,
tokenizer, development rows, or protected material. It is a second code path
from the constructor; it verifies text/role alignment and declared contrasts.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

sys.dont_write_bytecode = True
SSA = Path(__file__).resolve().parent.parent / "ssa-02"
sys.path.insert(0, str(SSA))
from graph_v04 import validate
from registry_v02 import RELATIONS

DEFAULT_ROOT = Path(r"C:\phoenix-data\challenges\ssa-02-chief-20261011-v01\qualification-v01")
ALLOWED_INPUT_KEYS = {"id", "family", "text", "entities", "source_span",
                      "source_status", "reference_time"}


def read_jsonl(path: Path) -> tuple[bytes, list[dict]]:
    raw = path.read_bytes()
    raw.decode("utf-8", errors="strict")
    rows = [json.loads(line) for line in raw.splitlines()]
    return raw, rows


def expect(ok: bool, code: str, errors: list[str]) -> None:
    if not ok:
        errors.append(code)


def refsig(value: dict | None):
    if value is None:
        return None
    if "status" in value:
        return value["status"], value.get("entity_id")
    return tuple(sorted((k, refsig(v)) for k, v in value.items()))


def meaning_signature(graph: dict):
    nodes = {n["id"]: n for key in ("contents", "operators", "groups") for n in graph[key]}

    def visit(node_id: str):
        node = nodes[node_id]
        if "relation" in node:
            return ("CONTENT", node["relation"], tuple(sorted(node["arguments"].items())), node["value"])
        if node.get("type") == "AND":
            return ("AND", tuple(visit(child) for child in node["members"]))
        return (
            "OP", node["type"], node["operator_time"], node["proposition_time"],
            refsig(node["attribution"]), refsig(node["endorsement"]),
            refsig(node["source_authority"]), refsig(node["epistemic"]),
            visit(node["target"]),
        )
    return tuple(visit(root) for root in graph["roots"])


def name_for(row: dict, entity_id: str) -> str:
    return next(e["name"] for e in row["entities"] if e["id"] == entity_id)


def phrase_matches(content: dict, row: dict, errors: list[str]) -> None:
    a, z = content["evidence_intervals"][0]
    phrase = row["text"][a:z]
    args = content["arguments"]
    agent = name_for(row, args["agent"]) if "agent" in args else ""
    recipient = name_for(row, args["recipient"]) if "recipient" in args else ""
    lender = name_for(row, args["lender"]) if "lender" in args else ""
    obj = name_for(row, args["object"]) if "object" in args else ""
    location = name_for(row, args["location"]) if "location" in args else ""
    relation = content["relation"]
    patterns = {
        "HOLDS": (f"{agent} has the {obj}", f"the {obj} is in {agent}'s custody",
                  f"{agent} carries the {obj}", f"{agent} had the {obj}",
                  f"{agent} does not have the {obj}"),
        "OWNS": (f"the {obj} belongs to {agent}", f"{agent} holds title to the {obj}",
                 f"the {obj} belonged to {agent}", f"the {obj} does not belong to {agent}"),
        "AT": (f"{agent} is at {location}", f"{agent} remains at {location}",
               f"{agent} was at {location}", f"{agent} is not at {location}"),
        "OPEN": (f"the {obj} is open", f"the {obj} was open",
                 f"the {obj} stands open", f"the {obj} is not open"),
        "DELIVERED": (f"the {obj} has been delivered", f"the {obj} had been delivered",
                      f"delivery of the {obj} is complete", f"the {obj} has not been delivered"),
        "CONSENT": (f"{agent} has consented", f"{agent} had consented", f"{agent} has given consent",
                    f"{agent} has not consented"),
        "IDENTITY_VERIFIED": (f"{agent}'s identity is verified", f"{agent}'s identity was verified",
                              f"the registry confirms {agent}'s identity",
                              f"{agent}'s identity is not verified"),
        "AUTHENTICATED": (f"{agent} is authenticated", f"{agent} was authenticated",
                          f"{agent} has passed authentication",
                          f"{agent} is not authenticated"),
        "ELIGIBLE": (f"{agent} is eligible", f"{agent} was eligible", f"{agent} qualifies", f"{agent} is not eligible"),
        "REFUND_COMPLETED": (f"{agent}'s refund is complete", f"{agent}'s refund was complete",
                             f"the refund due to {agent} is complete",
                             f"{agent}'s refund is not complete"),
        "PERMITTED": (f"{agent} is permitted to move", f"{agent} was permitted to move",
                      f"movement is allowed for {agent}",
                      f"{agent} is not permitted to move"),
        "REQUESTED": (f"{agent} has requested a refund", f"{agent} had requested a refund",
                      f"{agent} will request a refund",
                      f"{agent} has filed a request for a refund",
                      f"{agent} has not requested a refund"),
        "TRANSFERRED": (f"{agent} has transferred the {obj} to {recipient}",
                        f"{agent} had transferred the {obj} to {recipient}",
                        f"{agent} will transfer the {obj} to {recipient}",
                        f"the {obj} has moved from {agent} to {recipient}",
                        f"{agent} has not transferred the {obj} to {recipient}"),
        "TRUSTS": (f"{agent} trusts {recipient}", f"{agent} trusted {recipient}",
                   f"{recipient} is trusted by {agent}",
                   f"{agent} does not trust {recipient}"),
        "ADVISES": (f"{agent} advises {recipient}", f"{agent} advised {recipient}",
                    f"{recipient} receives advice from {agent}",
                    f"{agent} does not advise {recipient}"),
        "BORROWS": (f"{agent} borrows the {obj} from {lender}",
                    f"{agent} borrowed the {obj} from {lender}",
                    f"{agent} has borrowed the {obj} from {lender}",
                    f"{agent} does not borrow the {obj} from {lender}"),
    }
    expect(relation in RELATIONS and any(x in phrase for x in patterns[relation]),
           f"SURFACE_ROLE_BINDING:{row['id']}:{relation}", errors)


def operator_nodes(graph: dict) -> dict[str, dict]:
    return {n["id"]: n for n in graph["operators"]}


def path_types(graph: dict, node_id: str) -> list[dict]:
    operators = operator_nodes(graph)
    nodes = {n["id"]: n for key in ("contents", "operators", "groups") for n in graph[key]}
    output = []
    while node_id in operators:
        node = operators[node_id]
        output.append(node)
        node_id = node["target"]
    return output


def check_case(row: dict, graph: dict, intent: dict, family_number: int,
               errors: list[str]) -> None:
    validate(row, graph)
    for content in graph["contents"]:
        phrase_matches(content, row, errors)
        for entity_id in content["arguments"].values():
            expect(entity_id in {e["id"] for e in row["entities"]},
                   f"ARGUMENT_NOT_IN_INPUT:{row['id']}:{entity_id}", errors)

    case_number = int(row["id"][-2:])
    stratum = intent["primary_stratum"]
    all_ops = graph["operators"]
    by_type = Counter(n["type"] for n in all_ops)

    if stratum == "source":
        if family_number == 1:
            expected = {
                1: ["ASSERT"], 2: ["REPORT"], 3: ["REPORT", "NEGATE"],
                4: ["ASSERT", "NEGATE", "REPORT"],
            }[case_number]
            expect([n["type"] for n in path_types(graph, graph["roots"][0])] == expected,
                   f"NEGATION_SCOPE:{row['id']}", errors)
        elif case_number == 1:
            expect(by_type["ASSERT"] == 1 and not by_type["REPORT"],
                   f"SOURCE_DIRECT:{row['id']}", errors)
        elif case_number == 2:
            expect(by_type["ASSERT"] == 1 and meaning_signature(graph),
                   f"SOURCE_PARAPHRASE:{row['id']}", errors)
        elif case_number == 3:
            expect(by_type["REPORT"] == 1 and all(o["attribution"]["status"] == "KNOWN" for o in all_ops),
                   f"SOURCE_NAMED_REPORT:{row['id']}", errors)
        else:
            op = all_ops[0]
            expect(op["type"] in ("QUOTE", "REPORT"), f"SOURCE_SPECIAL_OPERATOR:{row['id']}", errors)
            if op["type"] == "QUOTE":
                expect(op["endorsement"]["status"] == "DISAVOWED",
                       f"DISAVOWAL_MISSING:{row['id']}", errors)
            else:
                expect(op["source_authority"]["status"] == "EXPLICITLY_AUTHORIZED",
                       f"AUTHORITY_MISSING:{row['id']}", errors)

    elif stratum == "temporal":
        leaf = graph["contents"][0]
        root_path = path_types(graph, graph["roots"][0])
        root = root_path[-1]
        if case_number == 1:
            expect(root["type"] == "ASSERT" and root["proposition_time"] == "PRESENT",
                   f"CURRENT_TIME:{row['id']}", errors)
        elif case_number == 2 and intent["variant"].startswith("meaning-preserving"):
            expect(root["type"] == "ASSERT" and root["proposition_time"] == "PRESENT",
                   f"CURRENT_PARAPHRASE_TIME:{row['id']}", errors)
        elif case_number == 2 or case_number == 3 and root["operator_time"] == "PRESENT":
            expect(root["proposition_time"] == "PAST", f"PAST_PROPOSITION:{row['id']}", errors)
        if case_number == 4:
            expect(root["type"] == "REPORT" and root["operator_time"] == "PAST"
                   and root["proposition_time"] == "PRESENT",
                   f"PAST_REPORT_PRESENT_PROPOSITION:{row['id']}", errors)
        expect(leaf["relation"] == intent["relation"],
               f"TEMPORAL_RELATION_CHANGED:{row['id']}", errors)

    elif stratum == "epistemic":
        if family_number == 15 and case_number in (1, 2):
            expect(by_type["ASSERT"] == 1, f"POSITIVE_ASSERTION:{row['id']}", errors)
            if case_number == 2:
                expect(by_type["NEGATE"] == 1, f"NEGATIVE_SCOPE:{row['id']}", errors)
        else:
            expected = {1: "UNCERTAIN", 2: "EXPLICIT_UNKNOWN",
                        3: "NOT_STATED", 4: "INSUFFICIENT_EVIDENCE"}[case_number]
            expect(by_type[expected] == 1, f"EPISTEMIC_TARGET:{row['id']}:{expected}", errors)
            if expected == "NOT_STATED":
                expect(all_ops[0]["proposition_time"] == "UNSPECIFIED",
                       f"NOT_STATED_TIME:{row['id']}", errors)

    elif stratum == "goal":
        expect(by_type["GOAL"] == 1, f"GOAL_OPERATOR:{row['id']}", errors)
        goals = [o for o in all_ops if o["type"] == "GOAL"]
        expect(all(g["proposition_time"] == "FUTURE" for g in goals),
               f"GOAL_NOT_FUTURE:{row['id']}", errors)
        if case_number <= 2:
            expect(by_type["ASSERT"] == 1, f"OBSERVATION_ASSERTION:{row['id']}", errors)
        else:
            expect(by_type["REPORT"] == 1, f"REPORTED_GOAL:{row['id']}", errors)

    elif stratum == "conjunction":
        expect(len(graph["contents"]) == 3, f"NARY_ARITY:{row['id']}", errors)
        expect(any(len(g["members"]) == 3 for g in graph["groups"]),
               f"NARY_GROUP:{row['id']}", errors)
        if case_number == 4:
            expect(by_type["REPORT"] == 1 and by_type["ASSERT"] == 2,
                   f"MIXED_SOURCE_SCOPE:{row['id']}", errors)

    elif stratum == "role_reversal":
        if case_number in (2, 4):
            args = graph["contents"][0]["arguments"]
            expect(args.get("agent", "").endswith("_b")
                   and args.get("recipient", args.get("lender", "")).endswith("_a"),
                   f"ROLE_REVERSAL:{row['id']}", errors)
        else:
            args = graph["contents"][0]["arguments"]
            expect(args.get("agent", "").endswith("_a")
                   and args.get("recipient", args.get("lender", "")).endswith("_b"),
                   f"ROLE_FORWARD:{row['id']}", errors)

    elif stratum == "unresolved_identity":
        attribution = next(o["attribution"] for o in all_ops if o["type"] == "REPORT")
        status = {1: "KNOWN", 2: "ANONYMOUS", 3: "UNKNOWN", 4: "UNRESOLVED"}[case_number]
        expect(attribution["status"] == status, f"IDENTITY_STATUS:{row['id']}", errors)
        links = graph["unresolved_identity_links"]
        expect(len(links) == (1 if status == "UNRESOLVED" else 0),
               f"IDENTITY_LINK_COUNT:{row['id']}", errors)
        if status == "UNRESOLVED" and links:
            a, z = links[0]["span"]
            expect(row["text"][a:z] == "She" and links[0]["reference_field"] == "attribution",
                   f"IDENTITY_LINK_SPAN:{row['id']}", errors)

    unresolved_relations = [
        c for c in graph["constituents"]
        if c["status"] == "UNRESOLVED" and c["reason"] == "UNRESOLVED_RELATION"
    ]
    if unresolved_relations:
        expect(len(unresolved_relations) == 1, f"UNKNOWN_RELATION_COUNT:{row['id']}", errors)
        a, z = unresolved_relations[0]["span"]
        phrase = row["text"][a:z]
        expect("calibrates" in phrase and not any(c["relation"] == "CALIBRATES" for c in graph["contents"]),
               f"UNKNOWN_RELATION_NOT_ESCROWED:{row['id']}", errors)


def audit(root: Path) -> dict:
    input_path = root / "input-release-v01" / "inputs.jsonl"
    ref_path = root / "reference-escrow-v01" / "REFERENCES.jsonl"
    intent_path = root / "reference-escrow-v01" / "AUTHORING-INTENTS.jsonl"
    family_path = root / "reference-escrow-v01" / "FAMILIES.json"
    input_bytes, inputs = read_jsonl(input_path)
    reference_bytes, refs = read_jsonl(ref_path)
    intent_bytes, intents = read_jsonl(intent_path)
    family_bytes = family_path.read_bytes()
    family_bytes.decode("utf-8", errors="strict")
    families = json.loads(family_bytes)
    errors: list[str] = []
    expect(len(inputs) == len(refs) == len(intents) == 200,
           "POPULATION_SIZE_200_REQUIRED", errors)
    expect(len({r.get("id") for r in inputs}) == len(inputs), "INPUT_IDS_UNIQUE", errors)
    expect(len({r.get("text") for r in inputs}) == len(inputs), "INPUT_TEXTS_UNIQUE", errors)
    expect(len({r.get("family_id") for r in families["families"]}) == 50,
           "FAMILY_IDS_UNIQUE", errors)
    expect(Counter(f["primary_stratum"] for f in families["families"]) == {
        "source": 7, "temporal": 7, "epistemic": 8, "goal": 7,
        "conjunction": 7, "role_reversal": 7, "unresolved_identity": 7,
    }, "PRIMARY_STRATA_COUNTS", errors)
    ref_by_id = {r["id"]: r["graph"] for r in refs}
    intent_by_id = {r["case_id"]: r for r in intents}
    expect(set(ref_by_id) == {r["id"] for r in inputs}, "REFERENCE_ID_SET", errors)
    expect(set(intent_by_id) == {r["id"] for r in inputs}, "INTENT_ID_SET", errors)
    family_by_id = {f["family_id"]: f for f in families["families"]}
    for row in inputs:
        expect(set(row) == ALLOWED_INPUT_KEYS, f"PUBLIC_FIELD_SET:{row.get('id')}", errors)
        expect(row.get("family") in family_by_id, f"FAMILY_BINDING:{row.get('id')}", errors)
        expect(row.get("source_span") == [0, len(row.get("text", ""))],
               f"SOURCE_SPAN:{row.get('id')}", errors)
        expect(row.get("source_status") == "SOURCE_SELECTED",
               f"SOURCE_STATUS:{row.get('id')}", errors)
        expect(row.get("reference_time") == {
            "value": "2026-10-11T12:00:00Z", "provenance": "PUBLIC_INPUT_METADATA"},
            f"REFERENCE_CLOCK:{row.get('id')}", errors)
        graph = ref_by_id.get(row["id"])
        intent = intent_by_id.get(row["id"])
        if graph and intent:
            family_number = int(row["family"][1:])
            expect(intent["primary_stratum"] == family_by_id[row["family"]]["primary_stratum"],
                   f"STRATUM_BINDING:{row['id']}", errors)
            check_case(row, graph, intent, family_number, errors)

    for family in families["families"]:
        case_ids = family["case_ids"]
        expect(len(case_ids) == 4 and all(x in ref_by_id for x in case_ids),
               f"FAMILY_MEMBERSHIP:{family['family_id']}", errors)
        expect(family["resampling_unit"] == "FAMILY",
               f"RESAMPLING_UNIT:{family['family_id']}", errors)
        paraphrase = False
        n = int(family["family_id"][1:])
        if family["primary_stratum"] == "source" and n != 1:
            paraphrase = True
        if family["primary_stratum"] == "temporal" and n % 2 == 0:
            paraphrase = True
        if family["primary_stratum"] in ("goal", "conjunction"):
            paraphrase = True
        if paraphrase:
            left, right = (ref_by_id[x] for x in case_ids[:2])
            expect(meaning_signature(left) == meaning_signature(right),
                   f"PARAPHRASE_MEANING_CHANGED:{family['family_id']}", errors)

    counts = Counter(
        c["reason"] for refrow in refs
        for c in refrow["graph"]["constituents"] if c["status"] == "UNRESOLVED"
    )
    expect(counts["UNRESOLVED_REFERENCE"] == 7, "UNRESOLVED_REFERENCE_STRATUM", errors)
    expect(counts["UNRESOLVED_RELATION"] == 32, "UNRESOLVED_RELATION_STRATUM", errors)
    expect(counts["NOT_ACQUIRED"] == 7, "PARTIAL_INPUT_STRATUM", errors)
    output = {
        "schema": "SSA02_QUALIFICATION_INDEPENDENT_ADJUDICATION_V01",
        "verdict": "PASS" if not errors else "FAIL",
        "input_sha256": hashlib.sha256(input_bytes).hexdigest(),
        "input_bytes": len(input_bytes),
        "references_sha256": hashlib.sha256(reference_bytes).hexdigest(),
        "references_bytes": len(reference_bytes),
        "intents_sha256": hashlib.sha256(intent_bytes).hexdigest(),
        "families_sha256": hashlib.sha256(family_bytes).hexdigest(),
        "rows": len(inputs), "families": len(families["families"]),
        "unicode_rows": sum(any(ord(ch) > 127 for ch in r["text"]) for r in inputs),
        "unresolved_reasons": dict(counts),
        "semantic_checks": [
            "schema and source extents", "surface-to-role bindings",
            "source/negation scope", "time coordinates", "epistemic and goal types",
            "three-way conjunction and mixed-source scope", "role reversal",
            "known/anonymous/unknown/unresolved attribution", "unregistered-relation escrow",
            "meaning-preserving pair signatures", "family grouping",
        ],
        "model_contact": False, "protected_evaluation_contact": False,
        "errors": errors,
    }
    return output


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT)
    args = parser.parse_args()
    result = audit(args.root)
    print(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2))
    if result["verdict"] != "PASS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
