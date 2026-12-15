"""Chief-authored SSA-02 qualification challenge constructor.

This is a fresh, deterministic authoring path. It reads no development corpus,
checkpoint, prediction, or protected evaluation material. Run with --dry-run to
validate the construction in memory; the release path is create-only.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import random
import sys
from collections import Counter
from pathlib import Path

sys.dont_write_bytecode = True
UPSTREAM = Path(__file__).resolve().parent.parent / "ssa-02"
sys.path.insert(0, str(UPSTREAM))
from graph_v02 import operator, ref
from graph_v04 import assemble, validate, validate_input


ROOT = Path(r"C:\phoenix-data\challenges\ssa-02-chief-20261011-v01\qualification-v01")
CLOCK = {"value": "2026-10-11T12:00:00Z", "provenance": "PUBLIC_INPUT_METADATA"}
SEED = 20261011
SCHEMA = "SSA02_CHIEF_AUTHORED_QUALIFICATION_V01"

GIVEN = [
    "Ari", "Maëlys", "Søren", "Chika", "Noura", "Ivo", "Zoë", "Ren",
    "Benoît", "Ipek", "Luz", "Tariq", "Mina", "Noé", "Asha", "Pavel",
    "Yara", "Tomas", "Élodie", "Jun", "Anika", "Rafa", "Mei", "Dario",
    "Inês", "Kofi", "Léonie", "Omar", "Sana", "Márta", "Eli", "Róisín",
    "Vikram", "Aya", "Niko", "Samira", "Étienne", "Lian", "Fatima", "Milo",
    "Jón", "Keiko", "Amir", "Noor", "Hana", "Lucía", "Bora", "Tenzin",
    "Elif", "Marek", "Priya", "Yuki", "Cem", "Amina", "Ravi", "Clara",
    "Oisín", "Salma", "Dmitri", "Nia", "Zain", "Eira", "Mateo", "Farah",
    "Talia", "Hugo", "Leila", "Pia", "Ruben", "Xinyi", "Iris", "Kaito",
    "Mariam", "Andrés", "Suki", "Dara", "Mika", "Aldo", "Hyejin", "Bea",
]
SURNAMES = [
    "Vale", "Okafor", "Sato", "Ribeiro", "Kaya", "Petrov", "Haddad", "Chen",
    "Nwosu", "Lind", "Costa", "Berg", "Alami", "Novak", "Silva", "Park",
    "Mori", "Ionescu", "Fischer", "Rahman", "Dubois", "Quinn", "Tanaka", "Méndez",
    "Eren", "Diallo", "Wong", "Kowalski", "Foley", "Farouk", "Yilmaz", "Serrano",
    "Larsson", "Basu", "Moreau", "Khan", "Marin", "Osei", "Papadakis", "Liu",
]
OBJECTS = [
    "brass key", "sealed parcel", "field tablet", "blue ledger", "silver tag",
    "sample case", "copper seal", "camera card", "spare radio", "canvas pouch",
    "archive token", "glass vial", "route map", "folded permit", "tool roll",
    "cargo pass", "wool blanket", "test handset", "paper docket", "signal lamp",
]
PLACES = [
    "Málaga archive", "north quay", "Tōhoku room", "old turbine hall", "Pier C",
    "Lima depot", "east greenhouse", "Riga platform", "blue stairwell", "Sámi store",
    "winter annex", "Kobe yard", "red workshop", "Milan vault", "Cedar station",
    "Harbor 9", "west observatory", "Dublin shed", "Lower Atrium", "Oslo bay",
]
FRAMES = [
    "At the handover, {sentence}",
    "The side card reads: {sentence}",
    "For the next shift, {sentence}",
    "A margin entry says {sentence}",
    "On the route board: {sentence}",
    "The clerk's note is brief: {sentence}",
    "In the evening packet, {sentence}",
    "The docket's final line reads {sentence}",
    "Under the blue stamp, {sentence}",
    "A voice memo ends with {sentence}",
    "The maintenance sheet records {sentence}",
    "In the quiet-hour summary, {sentence}",
    "At the south entrance, the notice says {sentence}",
    "The handwritten addendum reads {sentence}",
    "From the relay desk: {sentence}",
    "A clerk copied this onto the board: {sentence}",
    "The record for this round says {sentence}",
    "Stamped after inspection, the slip states {sentence}",
    "A short dispatch reads {sentence}",
    "The entry beside the timecode reads {sentence}",
]


def person(index: int) -> str:
    return f"{GIVEN[index % len(GIVEN)]} {SURNAMES[(index * 7 + index // len(GIVEN)) % len(SURNAMES)]}"


def family_data(number: int) -> dict:
    base = number * 4
    return {
        "a": person(base), "b": person(base + 1), "source": person(base + 2),
        "endorser": person(base + 3), "claimant": person(base + 4),
        "object": f"{OBJECTS[number % len(OBJECTS)]} {number + 11:02d}",
        "place": f"{PLACES[number % len(PLACES)]} {number + 1}",
        "record": f"ledger {number + 31:02d}",
        "scope": f"audit packet {number + 41:02d}",
    }


def entity(key: str, name: str, kind: str, family_no: int) -> dict:
    return {"id": f"f{family_no + 1:02d}_{key}", "name": name, "type": kind}


def relation_claim(relation: str, args: dict, value: str | None, family_no: int, tense="present") -> str:
    a = args.get("agent", "")
    b = args.get("recipient", "")
    obj = args.get("object", "")
    loc = args.get("location", "")
    lender = args.get("lender", "")
    words = {
        "HOLDS": {"present": f"{a} has the {obj}", "past": f"{a} had the {obj}", "future": f"{a} will have the {obj}"},
        "OWNS": {"present": f"the {obj} belongs to {a}", "past": f"the {obj} belonged to {a}", "future": f"the {obj} will belong to {a}"},
        "AT": {"present": f"{a} is at {loc}", "past": f"{a} was at {loc}", "future": f"{a} will be at {loc}"},
        "OPEN": {"present": f"the {obj} is open", "past": f"the {obj} was open", "future": f"the {obj} will be open"},
        "DELIVERED": {"present": f"the {obj} has been delivered", "past": f"the {obj} was delivered", "future": f"the {obj} will be delivered"},
        "CONSENT": {"present": f"{a} has consented", "past": f"{a} had consented", "future": f"{a} will consent"},
        "IDENTITY_VERIFIED": {"present": f"{a}'s identity is verified", "past": f"{a}'s identity was verified", "future": f"{a}'s identity will be verified"},
        "AUTHENTICATED": {"present": f"{a} is authenticated", "past": f"{a} was authenticated", "future": f"{a} will be authenticated"},
        "ELIGIBLE": {"present": f"{a} is eligible", "past": f"{a} was eligible", "future": f"{a} will be eligible"},
        "REFUND_COMPLETED": {"present": f"{a}'s refund is complete", "past": f"{a}'s refund was complete", "future": f"{a}'s refund will be complete"},
        "PERMITTED": {"present": f"{a} is permitted to move", "past": f"{a} was permitted to move", "future": f"{a} will be permitted to move"},
        "REQUESTED": {"present": f"{a} requested a {value}", "past": f"{a} had requested a {value}", "future": f"{a} will request a {value}"},
        "TRANSFERRED": {"present": f"{a} transferred the {obj} to {b}", "past": f"{a} transferred the {obj} to {b} earlier", "future": f"{a} will transfer the {obj} to {b}"},
        "TRUSTS": {"present": f"{a} trusts {b}", "past": f"{a} trusted {b}", "future": f"{a} will trust {b}"},
        "ADVISES": {"present": f"{a} advises {b}", "past": f"{a} advised {b}", "future": f"{a} will advise {b}"},
        "BORROWS": {"present": f"{a} borrows the {obj} from {lender}", "past": f"{a} borrowed the {obj} from {lender}", "future": f"{a} will borrow the {obj} from {lender}"},
    }
    phrase = words[relation][tense]
    # A few relation-specific paraphrases add surface diversity without changing roles.
    if tense == "present":
        alternatives = {
            "HOLDS": [f"the {obj} is in {a}'s custody", f"{a} carries the {obj}"],
            "OWNS": [f"{a} holds title to the {obj}"],
            "AT": [f"{a} remains at {loc}"],
            "OPEN": [f"the {obj} stands open"],
            "DELIVERED": [f"delivery of the {obj} is complete"],
            "CONSENT": [f"{a} has given consent"],
            "IDENTITY_VERIFIED": [f"the registry confirms {a}'s identity"],
            "AUTHENTICATED": [f"{a} has passed authentication"],
            "ELIGIBLE": [f"{a} qualifies"],
            "REFUND_COMPLETED": [f"the refund due to {a} is complete"],
            "PERMITTED": [f"movement is allowed for {a}"],
            "REQUESTED": [f"{a} asked for a {value}"],
            "TRANSFERRED": [f"the {obj} moved from {a} to {b}"],
            "TRUSTS": [f"{b} is trusted by {a}"],
            "ADVISES": [f"{b} receives advice from {a}"],
            "BORROWS": [f"{a} has borrowed the {obj} from {lender}"],
        }.get(relation, [])
        if alternatives and family_no % 3 == 1:
            phrase = alternatives[0]
        elif len(alternatives) > 1 and family_no % 3 == 2:
            phrase = alternatives[1]
    return phrase


def relation_leaf(relation: str, args: dict, value: str | None, span_key: str) -> dict:
    return {"kind": "CONTENT", "relation": relation, "arguments": args, "value": value, "span_key": span_key}


def op(kind: str, target: dict, **coordinates) -> dict:
    return {"kind": "OP", "operator": kind, "target": target, **coordinates}


def group(members: list[dict], span_key: str) -> dict:
    return {"kind": "AND", "members": members, "span_key": span_key}


def text_span(text: str, needle: str, start: int = 0) -> list[int]:
    index = text.find(needle, start)
    if index < 0:
        raise ValueError(f"SPAN_NOT_FOUND:{needle!r}")
    return [index, index + len(needle)]


def build_graph(row: dict, expression: dict, spans: dict, extras: list[dict] | None = None) -> dict:
    contents, operators, groups, roots = [], [], [], []
    op_ids: dict[str, str] = {}
    counter = 0

    def walk(spec: dict) -> str:
        nonlocal counter
        node_id = f"n{counter}"
        counter += 1
        if spec["kind"] == "CONTENT":
            contents.append({
                "id": node_id, "relation": spec["relation"], "arguments": spec["arguments"],
                "value": spec["value"], "evidence_intervals": [spans[spec["span_key"]]],
            })
            return node_id
        if spec["kind"] == "AND":
            member_ids = [walk(member) for member in spec["members"]]
            groups.append({"id": node_id, "type": "AND", "members": member_ids,
                           "evidence_intervals": [spans[spec["span_key"]]]})
            return node_id
        target_id = walk(spec["target"])
        evidence_key = spec.get("evidence_key", "main")
        kwargs = dict(
            operator_time=spec.get("operator_time", "PRESENT"),
            proposition_time=spec.get("proposition_time", "PRESENT"),
            attribution=spec.get("attribution"),
            endorsement=spec.get("endorsement", "UNSPECIFIED"),
            endorser=spec.get("endorser"),
            source_authority=spec.get("source_authority", "NOT_ESTABLISHED"),
            authority_claimant=spec.get("authority_claimant"),
            holder=spec.get("holder"), record=spec.get("record"), evidence_scope=spec.get("evidence_scope"),
        )
        operators.append(operator(node_id, spec["operator"], target_id, [spans[evidence_key]], **kwargs))
        if spec.get("label"):
            op_ids[spec["label"]] = node_id
        return node_id

    roots.append(walk(expression))
    base_span = spans["root_constituent"]
    constituents = [dict(id="main", span=base_span, root_ids=roots, status="ACCOUNTED", reason=None)]
    for extra in extras or []:
        constituents.append(dict(id=extra["constituent_id"], span=extra["span"], root_ids=[],
                                 status="UNRESOLVED", reason=extra["reason"]))
    links = []
    for extra in extras or []:
        if extra.get("operator_label"):
            links.append(dict(operator_id=op_ids[extra["operator_label"]],
                              reference_field=extra["reference_field"], span=extra["span"],
                              constituent_id=extra["constituent_id"]))
    result = assemble(row, contents, operators, roots, constituents, groups, links)
    return validate(row, result)


def make_entities(family_no: int, data: dict, text: str) -> list[dict]:
    candidates = [
        ("a", data["a"], "agent"), ("b", data["b"], "agent"), ("source", data["source"], "agent"),
        ("endorser", data["endorser"], "agent"), ("claimant", data["claimant"], "agent"),
        ("object", data["object"], "object"), ("place", data["place"], "location"),
        ("record", data["record"], "record"), ("scope", data["scope"], "evidence_scope"),
    ]
    present = [entity(key, name, kind, family_no) for key, name, kind in candidates if name in text]
    random.Random(SEED + family_no * 1009 + len(text)).shuffle(present)
    return present


def frame(family_no: int, sentence: str) -> str:
    template = FRAMES[(family_no * 7 + len(sentence)) % len(FRAMES)]
    return template.format(sentence=sentence)


def leaf_for(relation: str, data: dict, family_no: int, span_key="claim", value=None, **override) -> dict:
    args = {
        "HOLDS": {"agent": f"f{family_no + 1:02d}_a", "object": f"f{family_no + 1:02d}_object"},
        "OWNS": {"agent": f"f{family_no + 1:02d}_a", "object": f"f{family_no + 1:02d}_object"},
        "AT": {"agent": f"f{family_no + 1:02d}_a", "location": f"f{family_no + 1:02d}_place"},
        "OPEN": {"object": f"f{family_no + 1:02d}_object"},
        "DELIVERED": {"object": f"f{family_no + 1:02d}_object"},
        "CONSENT": {"agent": f"f{family_no + 1:02d}_a"},
        "IDENTITY_VERIFIED": {"agent": f"f{family_no + 1:02d}_a"},
        "AUTHENTICATED": {"agent": f"f{family_no + 1:02d}_a"},
        "ELIGIBLE": {"agent": f"f{family_no + 1:02d}_a"},
        "REFUND_COMPLETED": {"agent": f"f{family_no + 1:02d}_a"},
        "PERMITTED": {"agent": f"f{family_no + 1:02d}_a"},
        "REQUESTED": {"agent": f"f{family_no + 1:02d}_a"},
        "TRANSFERRED": {"agent": f"f{family_no + 1:02d}_a", "object": f"f{family_no + 1:02d}_object", "recipient": f"f{family_no + 1:02d}_b"},
        "TRUSTS": {"agent": f"f{family_no + 1:02d}_a", "recipient": f"f{family_no + 1:02d}_b"},
        "ADVISES": {"agent": f"f{family_no + 1:02d}_a", "recipient": f"f{family_no + 1:02d}_b"},
        "BORROWS": {"agent": f"f{family_no + 1:02d}_a", "object": f"f{family_no + 1:02d}_object", "lender": f"f{family_no + 1:02d}_b"},
    }[relation]
    args.update(override)
    return relation_leaf(relation, args, value, span_key)


def claim_args(relation: str, family_no: int, reverse=False) -> dict:
    f = family_no + 1
    a, b = f"f{f:02d}_a", f"f{f:02d}_b"
    if relation in ("TRUSTS", "ADVISES"):
        return {"agent": b if reverse else a, "recipient": a if reverse else b}
    if relation == "TRANSFERRED":
        return {"agent": b if reverse else a, "object": f"f{f:02d}_object", "recipient": a if reverse else b}
    if relation == "BORROWS":
        return {"agent": b if reverse else a, "object": f"f{f:02d}_object", "lender": a if reverse else b}
    raise ValueError("ROLE_REVERSAL_RELATION")


def content(relation: str, arguments: dict, value: str | None, span_key="claim") -> dict:
    return relation_leaf(relation, arguments, value, span_key)


def operator_spec(kind: str, target: dict, *, op_time="PRESENT", prop_time="PRESENT", **kw) -> dict:
    return op(kind, target, operator_time=op_time, proposition_time=prop_time, **kw)


def variant(family_no: int, tag: str, case_no: int, data: dict) -> tuple[dict, str, dict, list[dict], str, list[str]]:
    """Return row shell, body, graph expression, extra constituents, family subtag, pair ids."""
    family_id = f"F{family_no + 1:02d}"
    ref_source = ref(f"f{family_no + 1:02d}_source", "KNOWN")
    a_id, b_id = f"f{family_no + 1:02d}_a", f"f{family_no + 1:02d}_b"
    object_id = f"f{family_no + 1:02d}_object"
    place_id = f"f{family_no + 1:02d}_place"
    record_ref = ref(f"f{family_no + 1:02d}_record", "KNOWN")
    scope_ref = ref(f"f{family_no + 1:02d}_scope", "KNOWN")
    data_rel = ["HOLDS", "OWNS", "AT", "OPEN", "DELIVERED", "CONSENT", "IDENTITY_VERIFIED", "AUTHENTICATED", "ELIGIBLE", "REFUND_COMPLETED", "PERMITTED", "REQUESTED", "TRANSFERRED", "TRUSTS", "ADVISES", "BORROWS"]
    relation = data_rel[family_no % len(data_rel)]
    value = "refund" if relation == "REQUESTED" else "movement" if relation == "PERMITTED" else None
    args = {
        "HOLDS": {"agent": a_id, "object": object_id}, "OWNS": {"agent": a_id, "object": object_id},
        "AT": {"agent": a_id, "location": place_id}, "OPEN": {"object": object_id},
        "DELIVERED": {"object": object_id}, "CONSENT": {"agent": a_id},
        "IDENTITY_VERIFIED": {"agent": a_id}, "AUTHENTICATED": {"agent": a_id},
        "ELIGIBLE": {"agent": a_id}, "REFUND_COMPLETED": {"agent": a_id},
        "PERMITTED": {"agent": a_id}, "REQUESTED": {"agent": a_id},
        "TRANSFERRED": {"agent": a_id, "object": object_id, "recipient": b_id},
        "TRUSTS": {"agent": a_id, "recipient": b_id}, "ADVISES": {"agent": a_id, "recipient": b_id},
        "BORROWS": {"agent": a_id, "object": object_id, "lender": b_id},
    }[relation]
    phrase = relation_claim(relation, args, value, family_no)
    extra, prefix, subtag = [], "", tag
    props = dict(id=f"ssa02q-{family_id}-c{case_no + 1:02d}", family=family_id,
                 reference_time=CLOCK, source_status="SOURCE_SELECTED")
    claim = phrase

    if tag == "source":
        if case_no == 0:
            sentence = frame(family_no, claim + ".")
            tree = operator_spec("ASSERT", content(relation, args, value), evidence_key="main")
            subtag = "direct-current"
        elif case_no == 1:
            sentence = f"{data['source']} reports that {claim}."
            tree = operator_spec("REPORT", content(relation, args, value), attribution=ref_source,
                                 evidence_key="main", label="source_report")
            subtag = "named-report"
        elif case_no == 2:
            sentence = f"{data['endorser']} disavows this quotation from {data['source']}: “{claim}.”"
            tree = operator_spec("QUOTE", content(relation, args, value), attribution=ref_source,
                                 endorsement="DISAVOWED", endorser=ref(f"f{family_no + 1:02d}_endorser", "KNOWN"),
                                 evidence_key="main")
            subtag = "quoted-disavowed"
        else:
            sentence = f"The signed remit authorizes {data['source']} through {data['claimant']}; {data['source']} reports: {claim}."
            tree = operator_spec("REPORT", content(relation, args, value), attribution=ref_source,
                                 source_authority="EXPLICITLY_AUTHORIZED",
                                 authority_claimant=ref(f"f{family_no + 1:02d}_claimant", "KNOWN"), evidence_key="main")
            subtag = "authorized-source"
        body = sentence

    elif tag == "temporal":
        if case_no == 0:
            phrase = relation_claim(relation, args, value, family_no, "present")
            body = f"At this review time, {phrase}."
            tree = operator_spec("ASSERT", content(relation, args, value), evidence_key="main")
            subtag = "current-proposition"
        elif case_no == 1:
            phrase = relation_claim(relation, args, value, family_no, "past")
            body = f"Before the last inventory, {phrase}."
            tree = operator_spec("ASSERT", content(relation, args, value), prop_time="PAST", evidence_key="main")
            subtag = "past-proposition"
        elif case_no == 2:
            phrase = relation_claim(relation, args, value, family_no, "past")
            body = f"Today {data['source']} reports that {phrase}."
            tree = operator_spec("REPORT", content(relation, args, value), attribution=ref_source,
                                 prop_time="PAST", evidence_key="main")
            subtag = "present-report-past-event"
        else:
            phrase = relation_claim(relation, args, value, family_no, "present")
            body = f"In an archived note from 2024, {data['source']} wrote that {phrase} as of this shift."
            tree = operator_spec("REPORT", content(relation, args, value), attribution=ref_source,
                                 op_time="PAST", prop_time="PRESENT", evidence_key="main")
            subtag = "past-report-present-proposition"

    elif tag == "epistemic":
        if case_no == 0:
            body = f"{data['a']} is unsure whether {claim}."
            tree = operator_spec("UNCERTAIN", content(relation, args, value),
                                 holder=ref(a_id, "KNOWN"), evidence_key="main")
            subtag = "holder-uncertainty"
        elif case_no == 1:
            body = f"The {data['record']} explicitly marks the status UNKNOWN: whether {claim}."
            tree = operator_spec("EXPLICIT_UNKNOWN", content(relation, args, value), record=record_ref,
                                 evidence_key="main")
            subtag = "explicit-unknown-record"
        elif case_no == 2:
            body = f"The {data['record']} makes no statement about whether {claim}."
            tree = operator_spec("NOT_STATED", content(relation, args, value), record=record_ref,
                                 prop_time="UNSPECIFIED", evidence_key="main")
            subtag = "not-stated-record"
        else:
            body = f"The material in {data['scope']} does not establish whether {claim}."
            tree = operator_spec("INSUFFICIENT_EVIDENCE", content(relation, args, value),
                                 evidence_scope=scope_ref, evidence_key="main")
            subtag = "insufficient-evidence-scope"

    elif tag == "goal":
        if case_no == 0:
            body = frame(family_no, claim + ".")
            tree = operator_spec("ASSERT", content(relation, args, value), evidence_key="main")
            subtag = "observed-state"
        elif case_no == 1:
            body = f"For tomorrow's handover, the target is that {claim}."
            tree = operator_spec("GOAL", content(relation, args, value), prop_time="FUTURE", evidence_key="main")
            subtag = "desired-future-state"
        elif case_no == 2:
            body = f"{data['source']} relays the team's goal for tomorrow: {claim}."
            goal_tree = operator_spec("GOAL", content(relation, args, value), prop_time="FUTURE", evidence_key="main")
            tree = operator_spec("REPORT", goal_tree, prop_time="NOT_APPLICABLE", attribution=ref_source,
                                 evidence_key="main")
            subtag = "reported-goal"
        else:
            body = f"The objective card names a later outcome, not a completed condition: {claim}."
            tree = operator_spec("GOAL", content(relation, args, value), prop_time="FUTURE", evidence_key="main")
            subtag = "goal-versus-completion"

    elif tag == "conjunction":
        second_relation = "AT" if relation != "AT" else "HOLDS"
        second_args = {"agent": b_id, "location": place_id} if second_relation == "AT" else {"agent": b_id, "object": object_id}
        second_phrase = relation_claim(second_relation, second_args, None, family_no + 1)
        combined = f"{claim} and {second_phrase}"
        p = content(relation, args, value, "p")
        q = content(second_relation, second_args, None, "q")
        if case_no == 0:
            body = f"Both entries stand together: {combined}."
            tree = group([operator_spec("ASSERT", p, evidence_key="main"),
                          operator_spec("ASSERT", q, evidence_key="main")], "main")
            subtag = "direct-conjunction"
        elif case_no == 1:
            body = f"{data['source']} reports the pair as one entry: {combined}."
            tree = operator_spec("REPORT", group([p, q], "main"), attribution=ref_source,
                                 evidence_key="main")
            subtag = "report-over-whole-conjunction"
        elif case_no == 2:
            body = f"{data['source']} reports that {claim}; the board separately says {second_phrase}."
            tree = group([operator_spec("REPORT", p, attribution=ref_source, evidence_key="main"),
                          operator_spec("ASSERT", q, evidence_key="main")], "main")
            subtag = "report-one-conjunct"
        else:
            body = f"It is false that both {combined}."
            negated = operator_spec("NEGATE", group([p, q], "main"), op_time="NOT_APPLICABLE",
                                    prop_time="PRESENT", evidence_key="main")
            tree = operator_spec("ASSERT", negated, prop_time="NOT_APPLICABLE", evidence_key="main")
            subtag = "negated-whole-conjunction"
        # Store the two controlled proposition spans separately for the graph leaves.
        if case_no == 0:
            ptxt, qtxt = claim, second_phrase
            spans = {"p": text_span(body, ptxt), "q": text_span(body, qtxt), "main": text_span(body, combined)}
        elif case_no == 1:
            spans = {"p": text_span(body, claim), "q": text_span(body, second_phrase), "main": text_span(body, combined)}
        elif case_no == 2:
            spans = {"p": text_span(body, claim), "q": text_span(body, second_phrase), "main": text_span(body, body.split(": ", 1)[1].rstrip("."))}
        else:
            spans = {"p": text_span(body, claim), "q": text_span(body, second_phrase), "main": text_span(body, combined)}
        row = dict(props, text=body, entities=make_entities(family_no, data, body), source_span=[0, len(body)])
        expression = tree
        return row, body, expression, extra, subtag, [f"{family_id}-c01:{family_id}-c02", f"{family_id}-c03:{family_id}-c04"], spans

    elif tag == "role_reversal":
        rel = ["TRUSTS", "ADVISES", "TRANSFERRED", "BORROWS", "TRUSTS", "TRANSFERRED", "ADVISES"][family_no % 7]
        reverse = case_no in (1, 3)
        role_args = claim_args(rel, family_no, reverse)
        if rel == "TRANSFERRED":
            role_value = None
        else:
            role_value = None
        phrase = relation_claim(rel, role_args, role_value, family_no)
        if case_no in (2, 3):
            body = f"A short report from {data['source']} says that {phrase}."
            tree = operator_spec("REPORT", content(rel, role_args, role_value), attribution=ref_source, evidence_key="main")
        else:
            body = f"On the current board: {phrase}."
            tree = operator_spec("ASSERT", content(rel, role_args, role_value), evidence_key="main")
        subtag = f"{rel.lower()}-{'reversed' if reverse else 'forward'}-{'reported' if case_no in (2,3) else 'asserted'}"

    elif tag == "unresolved_identity":
        if case_no == 0:
            body = f"{data['source']} reports that {claim}."
            source_ref = ref_source; link = None; subtag = "named-source"
        elif case_no == 1:
            body = f"An unnamed caller reports that {claim}."
            source_ref = ref(None, "ANONYMOUS"); link = None; subtag = "anonymous-source"
        elif case_no == 2:
            body = f"Someone filed this report: {claim}."
            source_ref = ref(None, "UNKNOWN"); link = None; subtag = "unknown-source"
        else:
            header = f"Possible writers on the roster: {data['a']} and {data['b']}. "
            main = f"She reports that {claim}."
            body = header + main
            source_ref = ref(None, "UNRESOLVED")
            link = {"constituent_id": "ambiguous-source", "span": text_span(body, "She", len(header)),
                    "reason": "UNRESOLVED_REFERENCE", "operator_label": "ambiguous_report",
                    "reference_field": "attribution"}
            extra.append({"constituent_id": "roster-context", "span": [0, len(header)], "reason": "NOT_ACQUIRED"})
            subtag = "ambiguous-pronoun-source"
        report = operator_spec("REPORT", content(relation, args, value), attribution=source_ref,
                               evidence_key="main", label="ambiguous_report" if case_no == 3 else None)
        tree = report
        if link:
            extra.append(link)
        prefix = header if case_no == 3 else ""

    else:
        raise ValueError(f"UNKNOWN_STRATUM:{tag}")

    # Map evidence spans after full text composition. Every case has one semantic
    # constituent, except the unresolved-source case's explicitly unacquired roster.
    spans = {"main": text_span(body, body[len(prefix):] if prefix else body)}
    if tag == "conjunction":
        raise AssertionError("conjunction returns through its dedicated branch")
    row = dict(props, text=body, entities=make_entities(family_no, data, body), source_span=[0, len(body)])
    return row, body, tree, extra, subtag, [f"{family_id}-c01:{family_id}-c02", f"{family_id}-c03:{family_id}-c04"], spans


def build_population() -> tuple[list[dict], list[dict], dict, list[dict]]:
    tag_sequence = (["source"] * 7 + ["temporal"] * 7 + ["epistemic"] * 8 +
                    ["goal"] * 7 + ["conjunction"] * 7 + ["role_reversal"] * 7 +
                    ["unresolved_identity"] * 7)
    inputs, references, family_manifest, ledger = [], [], [], []
    for family_no, tag in enumerate(tag_sequence):
        family_id = f"F{family_no + 1:02d}"; data = family_data(family_no)
        cases, subtags = [], []
        for case_no in range(4):
            row, body, expression, extras, subtag, pairs, spans = variant(family_no, tag, case_no, data)
            row["id"] = f"ssa02q-{family_id}-c{case_no + 1:02d}"
            row["family"] = family_id
            row["source_span"] = [0, len(body)]
            validate_input(row)
            graph = build_graph(row, expression, spans, extras)
            validate(row, graph)
            inputs.append(row); references.append({"id": row["id"], "graph": graph})
            cases.append(row["id"]); subtags.append(subtag)
            ledger.append({"case_id": row["id"], "family_id": family_id,
                           "primary_stratum": tag, "variant": subtag,
                           "source_utf8_sha256": hashlib.sha256(body.encode("utf-8", errors="strict")).hexdigest(),
                           "unicode_codepoints": len(body), "utf8_bytes": len(body.encode("utf-8")),
                           "discarded": False, "adjudication": "schema-valid; exact spans derived from authored source bytes"})
        family_manifest.append({"family_id": family_id, "primary_stratum": tag,
                                "case_ids": cases, "variant_labels": subtags,
                                "pairs": [[cases[0], cases[1]], [cases[2], cases[3]]],
                                "same_entities_across_siblings": True})
    # No-family leakage and denominator assertions are construction invariants.
    assert len(inputs) == len(references) == 200
    assert len({row["id"] for row in inputs}) == 200
    assert len({row["text"] for row in inputs}) == 200
    assert Counter(item["primary_stratum"] for item in family_manifest) == {
        "source": 7, "temporal": 7, "epistemic": 8, "goal": 7,
        "conjunction": 7, "role_reversal": 7, "unresolved_identity": 7,
    }
    assert all(len(f["case_ids"]) == 4 for f in family_manifest)
    return inputs, references, {"schema": SCHEMA, "families": family_manifest}, ledger


def encode_jsonl(rows: list[dict]) -> bytes:
    return ("".join(json.dumps(row, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n" for row in rows)).encode("utf-8", errors="strict")


def write_create_only(path: Path, content: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as stream:
        stream.write(content)
        stream.flush()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    rows, refs, families, ledger = build_population()
    if args.dry_run:
        print(json.dumps({"status": "CONSTRUCTION_DRY_RUN_PASS", "rows": len(rows),
                          "families": len(families["families"]),
                          "strata": dict(Counter(f["primary_stratum"] for f in families["families"])),
                          "unresolved_links": sum(len(r["graph"]["unresolved_identity_links"]) for r in refs),
                          "unicode_rows": sum(any(ord(ch) > 127 for ch in row["text"]) for row in rows),
                          "input_contact": False, "model_contact": False}, indent=2))
        return
    if args.root.exists():
        raise FileExistsError(f"CREATE_ONLY_ROOT_EXISTS:{args.root}")
    input_bytes = encode_jsonl(rows)
    ref_bytes = encode_jsonl(refs)
    family_bytes = (json.dumps(families, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8")
    ledger_bytes = encode_jsonl(ledger)
    input_dir = args.root / "input-release-v01"
    reference_dir = args.root / "reference-escrow-v01"
    custody_dir = args.root / "custody"
    input_manifest = {
        "schema": "SSA02_QUALIFICATION_INPUT_MANIFEST_V01", "status": "PRIVATE_FROZEN_CANDIDATE",
        "rows": len(rows), "ordered_ids": [row["id"] for row in rows],
        "input_path": str(input_dir / "inputs.jsonl"),
        "input_sha256": hashlib.sha256(input_bytes).hexdigest(), "input_bytes": len(input_bytes),
        "family_count": len(families["families"]), "case_ids_only": True,
        "reference_access_authorized": False, "model_contact": False,
    }
    report = {
        "schema": "SSA02_QUALIFICATION_CONSTRUCTION_REPORT_V01",
        "status": "BUILT_NOT_FROZEN_NOT_AUTHORIZED", "author": "chief-agent-authored",
        "generation_seed": SEED, "rows": len(rows), "families": len(families["families"]),
        "strata": dict(Counter(f["primary_stratum"] for f in families["families"])),
        "unique_texts": len({row["text"] for row in rows}),
        "unique_ids": len({row["id"] for row in rows}),
        "unicode_rows": sum(any(ord(ch) > 127 for ch in row["text"]) for row in rows),
        "unresolved_identity_links": sum(len(r["graph"]["unresolved_identity_links"]) for r in refs),
        "construction_discards": 0, "model_contact": False,
        "development_material_used_as_text_or_label": False,
        "reference_release_authorized": False,
    }
    if args.root.exists():
        raise FileExistsError(f"CREATE_ONLY_ROOT_EXISTS:{args.root}")
    write_create_only(input_dir / "inputs.jsonl", input_bytes)
    write_create_only(input_dir / "INPUT-MANIFEST.json", (json.dumps(input_manifest, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8"))
    write_create_only(reference_dir / "REFERENCES.jsonl", ref_bytes)
    write_create_only(reference_dir / "FAMILIES.json", family_bytes)
    write_create_only(custody_dir / "CONSTRUCTION-LEDGER.jsonl", ledger_bytes)
    write_create_only(custody_dir / "CONSTRUCTION-REPORT.json", (json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8"))
    print(json.dumps({"status": report["status"], "root": str(args.root),
                      "input_sha256": input_manifest["input_sha256"], "reference_sha256": hashlib.sha256(ref_bytes).hexdigest(),
                      "families_sha256": hashlib.sha256(family_bytes).hexdigest(), "rows": len(rows)}, indent=2))


if __name__ == "__main__":
    main()
