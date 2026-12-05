"""Chief-authored, deterministic SSA-02 challenge constructor.

This path uses only this source, public schema code, and fixed construction
metadata. It never reads development rows, checkpoints, predictions, or model
outputs. The references stay in a separate escrow directory.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import tempfile
import unicodedata
from collections import Counter
from pathlib import Path

sys.dont_write_bytecode = True
SSA = Path(__file__).resolve().parent.parent / "ssa-02"
sys.path.insert(0, str(SSA))
from graph_v02 import operator, ref
from graph_v04 import assemble, validate, validate_input
from registry_v02 import RELATIONS

ROOT = Path(r"C:\phoenix-data\challenges\ssa-02-chief-20261011-v01\qualification-v02")
SEED = 20261011
NOW = {"value": "2026-10-11T12:00:00Z", "provenance": "PUBLIC_INPUT_METADATA"}
STRATA = (
    ("source", 7), ("temporal", 7), ("epistemic", 8), ("goal", 7),
    ("conjunction", 7), ("role_reversal", 7), ("unresolved_identity", 7),
)
UNKNOWN_RELATION_FAMILIES = {2, 11, 18, 23, 30, 37, 44, 49}

GIVEN = (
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
)
SURNAMES = (
    "Vale", "Okafor", "Sato", "Ribeiro", "Kaya", "Petrov", "Haddad", "Chen",
    "Nwosu", "Lind", "Costa", "Berg", "Alami", "Novak", "Silva", "Park",
    "Mori", "Ionescu", "Fischer", "Rahman", "Dubois", "Quinn", "Tanaka", "Méndez",
    "Eren", "Diallo", "Wong", "Kowalski", "Foley", "Farouk", "Yilmaz", "Serrano",
    "Larsson", "Basu", "Moreau", "Khan", "Marin", "Osei", "Papadakis", "Liu",
)
OBJECTS = (
    "brass key", "sealed parcel", "field tablet", "blue ledger", "silver tag",
    "sample case", "copper seal", "camera card", "spare radio", "canvas pouch",
    "archive token", "glass vial", "route map", "folded permit", "tool roll",
    "cargo pass", "wool blanket", "test handset", "paper docket", "signal lamp",
)
PLACES = (
    "Málaga archive", "north quay", "Tōhoku room", "old turbine hall", "Pier C",
    "Lima depot", "east greenhouse", "Riga platform", "blue stairwell", "Sámi store",
    "winter annex", "Kobe yard", "red workshop", "Milan vault", "Cedar station",
    "Harbor 9", "west observatory", "Dublin shed", "Lower Atrium", "Oslo bay",
)
DIRECT_FRAMES = (
    "At handover, {claim}.", "During intake, {claim}.",
    "At the next checkpoint, {claim}.", "For this review, {claim}.",
    "At the depot, {claim}.", "As of the morning shift, {claim}.",
    "At the close of the round, {claim}.", "Within the current turn, {claim}.",
    "At the service desk, {claim}.",
)


def person(index: int) -> str:
    given = GIVEN[index % len(GIVEN)]
    if index % 13 == 0:
        given = unicodedata.normalize("NFD", given)
    return f"{given} {SURNAMES[(index * 7 + index // len(GIVEN)) % len(SURNAMES)]}"


def family_data(number: int) -> dict:
    rels = tuple(RELATIONS)
    relation = rels[number % len(rels)]
    obj_kind = "door" if relation == "OPEN" else "parcel" if relation == "DELIVERED" else "object"
    return {
        "a": person(number * 4), "b": person(number * 4 + 1),
        "source": person(number * 4 + 2), "endorser": person(number * 4 + 3),
        "claimant": person(number * 4 + 4),
        "object": f"{OBJECTS[number % len(OBJECTS)]} {number + 11:02d}",
        "object_type": obj_kind, "place": f"{PLACES[number % len(PLACES)]} {number + 1}",
        "record": f"incident file {number + 31:02d}",
        "scope": f"audit packet {number + 41:02d}",
        "relation": relation,
    }


def ent_id(family: int, role: str) -> str:
    return f"f{family + 1:02d}_{role}"


def entities_for(family: int, data: dict, text: str) -> list[dict]:
    candidates = (
        ("a", data["a"], "agent"), ("b", data["b"], "agent"),
        ("source", data["source"], "source"), ("endorser", data["endorser"], "agent"),
        ("claimant", data["claimant"], "agent"), ("object", data["object"], data["object_type"]),
        ("place", data["place"], "location"), ("record", data["record"], "record"),
        ("scope", data["scope"], "evidence_scope"),
    )
    folded = text.casefold()
    return [
        {"id": ent_id(family, key), "name": name, "type": kind}
        for key, name, kind in candidates if name.casefold() in folded
    ]


def span(text: str, needle: str, start: int = 0) -> list[int]:
    at = text.find(needle, start)
    if at < 0:
        raise ValueError(f"SPAN_NOT_FOUND:{needle!r}")
    return [at, at + len(needle)]


def direct_sentence(family: int, claim: str) -> str:
    return DIRECT_FRAMES[family % len(DIRECT_FRAMES)].format(claim=claim)


def base_args(relation: str, family: int, reverse: bool = False) -> dict:
    a, b, obj, place = (ent_id(family, key) for key in ("a", "b", "object", "place"))
    if relation in ("HOLDS", "OWNS"):
        return {"agent": a, "object": obj}
    if relation == "AT":
        return {"agent": a, "location": place}
    if relation in ("OPEN", "DELIVERED"):
        return {"object": obj}
    if relation in ("CONSENT", "IDENTITY_VERIFIED", "AUTHENTICATED", "ELIGIBLE",
                    "REFUND_COMPLETED", "PERMITTED", "REQUESTED"):
        return {"agent": a}
    if relation in ("TRUSTS", "ADVISES"):
        return {"agent": b if reverse else a, "recipient": a if reverse else b}
    if relation == "TRANSFERRED":
        return {"agent": b if reverse else a, "object": obj, "recipient": a if reverse else b}
    if relation == "BORROWS":
        return {"agent": b if reverse else a, "object": obj, "lender": a if reverse else b}
    raise ValueError(f"UNKNOWN_RELATION:{relation}")


def realize(relation: str, args: dict, data: dict, *, tense="present", style=0) -> str:
    by_id = {
        ent_id_from_name: value
        for ent_id_from_name, value in (
            (data.get("a_id"), data["a"]), (data.get("b_id"), data["b"]),
            (data.get("object_id"), data["object"]), (data.get("place_id"), data["place"]),
        ) if ent_id_from_name is not None
    }
    # Role direction comes from the bound entity IDs, including reversed pairs.
    by_id = {
        **by_id,
        **{ent_id_from_name: value for ent_id_from_name, value in data.get("bindings", {}).items()},
    }
    a = by_id.get(args.get("agent"), data["a"])
    b = by_id.get(args.get("recipient"), data["b"])
    obj = by_id.get(args.get("object"), data["object"])
    loc = by_id.get(args.get("location"), data["place"])
    lender = by_id.get(args.get("lender"), data["b"])
    value = "a refund" if relation == "REQUESTED" else "to move"
    table = {
        "HOLDS": (f"{a} has the {obj}", f"{a} had the {obj}", f"{a} will have the {obj}"),
        "OWNS": (f"the {obj} belongs to {a}", f"the {obj} belonged to {a}", f"the {obj} will belong to {a}"),
        "AT": (f"{a} is at {loc}", f"{a} was at {loc}", f"{a} will be at {loc}"),
        "OPEN": (f"the {obj} is open", f"the {obj} was open", f"the {obj} will be open"),
        "DELIVERED": (f"the {obj} has been delivered", f"the {obj} had been delivered", f"the {obj} will be delivered"),
        "CONSENT": (f"{a} has consented", f"{a} had consented", f"{a} will consent"),
        "IDENTITY_VERIFIED": (f"{a}'s identity is verified", f"{a}'s identity was verified", f"{a}'s identity will be verified"),
        "AUTHENTICATED": (f"{a} is authenticated", f"{a} was authenticated", f"{a} will be authenticated"),
        "ELIGIBLE": (f"{a} is eligible", f"{a} was eligible", f"{a} will be eligible"),
        "REFUND_COMPLETED": (f"{a}'s refund is complete", f"{a}'s refund was complete", f"{a}'s refund will be complete"),
        "PERMITTED": (f"{a} is permitted to move", f"{a} was permitted to move", f"{a} will be permitted to move"),
        "REQUESTED": (f"{a} has requested {value}", f"{a} had requested {value}", f"{a} will request {value}"),
        "TRANSFERRED": (f"{a} has transferred the {obj} to {b}", f"{a} had transferred the {obj} to {b}", f"{a} will transfer the {obj} to {b}"),
        "TRUSTS": (f"{a} trusts {b}", f"{a} trusted {b}", f"{a} will trust {b}"),
        "ADVISES": (f"{a} advises {b}", f"{a} advised {b}", f"{a} will advise {b}"),
        "BORROWS": (f"{a} borrows the {obj} from {lender}", f"{a} borrowed the {obj} from {lender}", f"{a} will borrow the {obj} from {lender}"),
    }
    idx = {"present": 0, "past": 1, "future": 2}[tense]
    phrase = table[relation][idx]
    if style:
        alternatives = {
            "HOLDS": (f"the {obj} is in {a}'s custody", f"{a} carries the {obj}"),
            "OWNS": (f"{a} holds title to the {obj}",),
            "AT": (f"{a} remains at {loc}",),
            "OPEN": (f"the {obj} stands open",),
            "DELIVERED": (f"delivery of the {obj} is complete",),
            "CONSENT": (f"{a} has given consent",),
            "IDENTITY_VERIFIED": (f"the registry confirms {a}'s identity",),
            "AUTHENTICATED": (f"{a} has passed authentication",),
            "ELIGIBLE": (f"{a} qualifies",),
            "REFUND_COMPLETED": (f"the refund due to {a} is complete",),
            "PERMITTED": (f"movement is allowed for {a}",),
        "REQUESTED": (f"{a} has filed a request for a refund",),
        "TRANSFERRED": (f"the {obj} has moved from {a} to {b}",),
            "TRUSTS": (f"{b} is trusted by {a}",),
            "ADVISES": (f"{b} receives advice from {a}",),
            "BORROWS": (f"{a} has borrowed the {obj} from {lender}",),
        }.get(relation, ())
        if alternatives:
            phrase = alternatives[(style - 1) % len(alternatives)]
    return phrase


def C(relation: str, arguments: dict, value: str | None, evidence: list[int]) -> dict:
    return {"kind": "CONTENT", "relation": relation, "arguments": arguments,
            "value": value, "evidence": evidence}


def O(kind: str, target: dict, evidence: list[int], **coords) -> dict:
    return {"kind": "OP", "operator": kind, "target": target, "evidence": evidence, **coords}


def G(members: list[dict], evidence: list[int]) -> dict:
    return {"kind": "AND", "members": members, "evidence": evidence}


def coord(op_time="PRESENT", prop_time="PRESENT", **fields) -> dict:
    return {"operator_time": op_time, "proposition_time": prop_time, **fields}


def rel_value(relation: str) -> str | None:
    return "refund" if relation == "REQUESTED" else "movement" if relation == "PERMITTED" else None


def make_case(family: int, stratum: str, case: int, data: dict) -> tuple[dict, dict, dict]:
    fid = f"F{family + 1:02d}"
    relation = data["relation"]
    data = {
        **data,
        "a_id": ent_id(family, "a"), "b_id": ent_id(family, "b"),
        "object_id": ent_id(family, "object"), "place_id": ent_id(family, "place"),
        "bindings": {
            ent_id(family, "a"): data["a"], ent_id(family, "b"): data["b"],
            ent_id(family, "object"): data["object"], ent_id(family, "place"): data["place"],
            ent_id(family, "source"): data["source"], ent_id(family, "endorser"): data["endorser"],
            ent_id(family, "claimant"): data["claimant"],
        },
    }
    args = base_args(relation, family)
    value = rel_value(relation)
    claim = realize(relation, args, data)
    source_ref = ref(ent_id(family, "source"), "KNOWN")
    body = ""
    expr = None
    extras: list[dict] = []
    unresolved_links: list[dict] = []
    variant = ""
    expected_pair_tag = ""

    if stratum == "source" and family == 0:
        if case == 0:
            body = direct_sentence(family, claim)
            leaf = C(relation, args, value, span(body, claim))
            expr = O("ASSERT", leaf, span(body, body), **coord())
            variant = "direct-assertion"
        elif case == 1:
            body = f"{data['source']} reports that {claim}."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("REPORT", leaf, span(body, body), **coord(),
                     attribution=source_ref)
            variant = "reported-positive"
        elif case == 2:
            neg_claim = negative_claim(relation, args, data)
            body = f"{data['source']} reports that {neg_claim}."
            leaf = C(relation, args, value, span(body, neg_claim))
            neg = O("NEGATE", leaf, span(body, neg_claim),
                    **coord("NOT_APPLICABLE", "PRESENT"))
            expr = O("REPORT", neg, span(body, body),
                     **coord("PRESENT", "NOT_APPLICABLE"), attribution=source_ref)
            variant = "report-of-negative-proposition"
        else:
            body = f"It is not the case that {data['source']} reports that {claim}."
            leaf = C(relation, args, value, span(body, claim))
            report = O("REPORT", leaf, span(body, body),
                       **coord("PRESENT", "PRESENT"), attribution=source_ref)
            neg = O("NEGATE", report, span(body, body),
                    **coord("NOT_APPLICABLE", "NOT_APPLICABLE"))
            expr = O("ASSERT", neg, span(body, body),
                     **coord("PRESENT", "NOT_APPLICABLE"))
            variant = "negated-report"
        expected_pair_tag = "negation-scope"

    elif stratum == "source":
        if case == 0:
            body = direct_sentence(family, claim)
            leaf = C(relation, args, value, span(body, claim))
            expr = O("ASSERT", leaf, span(body, body), **coord())
            variant = "direct-assertion"
        elif case == 1:
            body = f"Current entry: {realize(relation, args, data, style=1)}."
            paraphrase = realize(relation, args, data, style=1)
            leaf = C(relation, args, value, span(body, paraphrase))
            expr = O("ASSERT", leaf, span(body, body), **coord())
            variant = "meaning-preserving-paraphrase"
        elif case == 2:
            body = f"{data['source']} reports that {claim}."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("REPORT", leaf, span(body, body), **coord(),
                     attribution=source_ref)
            variant = "named-report"
        elif family % 2:
            body = f"{data['endorser']} disavows this quotation from {data['source']}: “{claim}.”"
            leaf = C(relation, args, value, span(body, claim))
            expr = O("QUOTE", leaf, span(body, body),
                     **coord(), attribution=source_ref, endorsement="DISAVOWED",
                     endorser=ref(ent_id(family, "endorser"), "KNOWN"))
            variant = "disavowed-quote"
        else:
            body = (f"The signed remit authorizes {data['source']} through "
                    f"{data['claimant']}; {data['source']} reports: {claim}.")
            leaf = C(relation, args, value, span(body, claim))
            expr = O("REPORT", leaf, span(body, body), **coord(),
                     attribution=source_ref, source_authority="EXPLICITLY_AUTHORIZED",
                     authority_claimant=ref(ent_id(family, "claimant"), "KNOWN"))
            variant = "authorized-source"
        expected_pair_tag = "source-and-endorsement"

    elif stratum == "temporal":
        if case == 0:
            body = f"At this checkpoint, {claim}."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("ASSERT", leaf, span(body, body), **coord())
            variant = "current-proposition"
        elif case == 1 and family % 2:
            alt = realize(relation, args, data, style=1)
            body = f"The current entry gives the same status: {alt}."
            leaf = C(relation, args, value, span(body, alt))
            expr = O("ASSERT", leaf, span(body, body), **coord())
            variant = "meaning-preserving-current-paraphrase"
        elif case == 1:
            old = realize(relation, args, data, tense="past")
            body = f"Before the prior shift, {old}."
            leaf = C(relation, args, value, span(body, old))
            expr = O("ASSERT", leaf, span(body, body),
                     **coord("PRESENT", "PAST"))
            variant = "past-proposition"
        elif case == 2 and family % 2 == 0:
            old = realize(relation, args, data, tense="past")
            body = f"Today {data['source']} reports that {old}."
            leaf = C(relation, args, value, span(body, old))
            expr = O("REPORT", leaf, span(body, body),
                     **coord("PRESENT", "PAST"), attribution=source_ref)
            variant = "present-report-past-event"
        elif case == 2:
            old = realize(relation, args, data, tense="past")
            body = f"Before the prior shift, {old}."
            leaf = C(relation, args, value, span(body, old))
            expr = O("ASSERT", leaf, span(body, body),
                     **coord("PRESENT", "PAST"))
            variant = "past-proposition"
        else:
            body = f"In an archived note from 2024, {data['source']} wrote that {claim} as of this shift."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("REPORT", leaf, span(body, body),
                     **coord("PAST", "PRESENT"), attribution=source_ref)
            variant = "past-report-present-proposition"

    elif stratum == "epistemic":
        if family == 14 and case < 2:
            if case == 0:
                body = direct_sentence(family, claim)
                leaf = C(relation, args, value, span(body, claim))
                expr = O("ASSERT", leaf, span(body, body), **coord())
                variant = "positive-current"
            else:
                neg_claim = negative_claim(relation, args, data)
                body = direct_sentence(family, neg_claim)
                leaf = C(relation, args, value, span(body, neg_claim))
                neg = O("NEGATE", leaf, span(body, neg_claim),
                        **coord("NOT_APPLICABLE", "PRESENT"))
                expr = O("ASSERT", neg, span(body, body),
                         **coord("PRESENT", "NOT_APPLICABLE"))
                variant = "negative-current"
        elif case == 0:
            body = f"{data['a']} is unsure whether {claim}."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("UNCERTAIN", leaf, span(body, body), **coord(),
                     holder=ref(ent_id(family, "a"), "KNOWN"))
            variant = "holder-uncertainty"
        elif case == 1:
            body = f"The {data['record']} marks UNKNOWN for whether {claim}."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("EXPLICIT_UNKNOWN", leaf, span(body, body), **coord(),
                     record=ref(ent_id(family, "record"), "KNOWN"))
            variant = "explicit-unknown-record"
        elif case == 2:
            body = f"The {data['record']} contains no entry saying whether {claim}."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("NOT_STATED", leaf, span(body, body),
                     **coord("PRESENT", "UNSPECIFIED"),
                     record=ref(ent_id(family, "record"), "KNOWN"))
            variant = "not-stated-record"
        else:
            body = f"The material in {data['scope']} is not enough to establish whether {claim}."
            leaf = C(relation, args, value, span(body, claim))
            expr = O("INSUFFICIENT_EVIDENCE", leaf, span(body, body), **coord(),
                     evidence_scope=ref(ent_id(family, "scope"), "KNOWN"))
            variant = "insufficient-evidence-scope"

    elif stratum == "goal":
        if case in (0, 1):
            surface = claim if case == 0 else realize(relation, args, data, style=1)
            body = (direct_sentence(family, surface) if case == 0
                    else f"Current status, stated another way: {surface}.")
            leaf = C(relation, args, value, span(body, surface))
            expr = O("ASSERT", leaf, span(body, body), **coord())
            variant = "observed-state" if case == 0 else "meaning-preserving-observation-paraphrase"
        elif case == 2:
            future = realize(relation, args, data, tense="future")
            body = f"The target for tomorrow's handover is that {future}."
            leaf = C(relation, args, value, span(body, future))
            expr = O("GOAL", leaf, span(body, body),
                     **coord("PRESENT", "FUTURE"))
            variant = "desired-future-state"
        else:
            future = realize(relation, args, data, tense="future")
            body = f"{data['source']} relays the team's goal for tomorrow: {future}."
            leaf = C(relation, args, value, span(body, future))
            goal = O("GOAL", leaf, span(body, body),
                     **coord("PRESENT", "FUTURE"))
            expr = O("REPORT", goal, span(body, body),
                     **coord("PRESENT", "NOT_APPLICABLE"), attribution=source_ref)
            variant = "reported-goal"

    elif stratum == "conjunction":
        p_args = args
        p = realize(relation, p_args, data)
        q_args = {"agent": ent_id(family, "b"), "location": ent_id(family, "place")}
        q = f"{data['b']} is at {data['place']}"
        r_args = {"agent": ent_id(family, "b")}
        r = f"{data['b']} has consented"
        if case == 1:
            p = realize(relation, p_args, data, style=1)
            q = f"{data['b']} remains at {data['place']}"
            r = f"{data['b']} has given consent"
            lead = "The same three entries, in another wording: "
            variant = "meaning-preserving-three-way-paraphrase"
        elif case == 2:
            lead = f"{data['source']} reports this three-part group: "
            variant = "reported-whole-conjunction"
        elif case == 3:
            lead = f"{data['source']} reports "
            variant = "mixed-source-conjunction"
        else:
            lead = "Three entries: "
            variant = "direct-three-way-conjunction"
        if case == 3:
            body = lead + p + f"; the board separately records {q} and {r}."
        else:
            body = lead + p + "; " + q + "; and " + r + "."
        p_span = span(body, p, len(lead))
        q_span = span(body, q, p_span[1])
        r_span = span(body, r, q_span[1])
        group_span = [p_span[0], r_span[1]]
        cp = C(relation, p_args, value, p_span)
        cq = C("AT", q_args, None, q_span)
        cr = C("CONSENT", r_args, None, r_span)
        if case in (0, 1):
            members = [O("ASSERT", node, node["evidence"], **coord()) for node in (cp, cq, cr)]
            expr = G(members, group_span)
        elif case == 2:
            inner_group = G([cp, cq, cr], group_span)
            expr = O("REPORT", inner_group, span(body, body),
                     **coord("PRESENT", "PRESENT"), attribution=source_ref)
        else:
            report = O("REPORT", cp, [0, p_span[1]],
                       **coord("PRESENT", "PRESENT"), attribution=source_ref)
            current_q = O("ASSERT", cq, q_span, **coord())
            current_r = O("ASSERT", cr, r_span, **coord())
            expr = G([report, current_q, current_r], group_span)

    elif stratum == "role_reversal":
        role_relations = ("TRUSTS", "ADVISES", "TRANSFERRED", "BORROWS")
        role_relation = role_relations[(family - 29) % len(role_relations)]
        reverse = case in (1, 3)
        role_args = base_args(role_relation, family, reverse=reverse)
        role_claim = realize(role_relation, role_args, data)
        if case in (2, 3):
            body = f"A relay from {data['source']} says that {role_claim}."
            expr = O("REPORT", C(role_relation, role_args, None, span(body, role_claim)),
                     span(body, body), **coord("PRESENT", "PRESENT"),
                     attribution=source_ref)
        else:
            body = f"On the current board: {role_claim}."
            expr = O("ASSERT", C(role_relation, role_args, None, span(body, role_claim)),
                     span(body, body), **coord())
        variant = f"{role_relation.lower()}-{'reverse' if reverse else 'forward'}-{'reported' if case in (2,3) else 'asserted'}"

    elif stratum == "unresolved_identity":
        if case == 0:
            lead = f"{data['source']} reports that "
            source = ref(ent_id(family, "source"), "KNOWN")
            variant = "named-source"
        elif case == 1:
            lead = "An unnamed caller reports that "
            source = ref(None, "ANONYMOUS")
            variant = "anonymous-source"
        elif case == 2:
            lead = "Someone filed this report: "
            source = ref(None, "UNKNOWN")
            variant = "unknown-source"
        else:
            header = f"Possible writers on the roster: {data['a']} and {data['b']}. "
            lead = "She reports that "
            source = ref(None, "UNRESOLVED")
            variant = "ambiguous-pronoun-source"
            extras.append({"id": "roster-context", "span": [0, len(header)],
                           "status": "UNRESOLVED", "reason": "NOT_ACQUIRED"})
        body = (header if case == 3 else "") + lead + claim + "."
        claim_span = span(body, claim, len(header) if case == 3 else 0)
        report_span = [len(header), len(body)] if case == 3 else [0, len(body)]
        expr = O("REPORT", C(relation, args, value, claim_span), report_span,
                 **coord("PRESENT", "PRESENT"), attribution=source,
                 label="ambiguous_report" if case == 3 else None)
        if case == 3:
            source_span = span(body, "She", len(header))
            extras.append({"id": "ambiguous-source", "span": source_span,
                           "status": "UNRESOLVED", "reason": "UNRESOLVED_REFERENCE",
                           "operator_label": "ambiguous_report",
                           "reference_field": "attribution"})

    else:
        raise ValueError(f"UNKNOWN_STRATUM:{stratum}")

    main_start = len(header) if stratum == "unresolved_identity" and case == 3 else 0
    main_span = [main_start, len(body)]
    if family in UNKNOWN_RELATION_FAMILIES:
        unknown = f"Additional margin: {data['a']} calibrates the {data['object']}."
        offset = len(body) + 1
        body += "\n" + unknown
        extras.append({"id": "unknown-relation", "span": [offset, offset + len(unknown)],
                       "status": "UNRESOLVED", "reason": "UNRESOLVED_RELATION"})

    row = {
        "id": f"ssa02q-{fid}-c{case + 1:02d}", "family": fid, "text": body,
        "entities": entities_for(family, data, body), "source_span": [0, len(body)],
        "source_status": "SOURCE_SELECTED", "reference_time": NOW,
    }
    validate_input(row)
    graph = compile_graph(row, expr, extras, main_span)
    validate(row, graph)
    intent = {
        "case_id": row["id"], "family_id": fid, "primary_stratum": stratum,
        "variant": variant,
        "relation": graph["contents"][0]["relation"] if graph["contents"] else None,
        "semantic_arguments": graph["contents"][0]["arguments"] if graph["contents"] else None,
        "semantic_value": graph["contents"][0]["value"] if graph["contents"] else None,
        "evidence_unicode_codepoints": len(body),
        "expected_unresolved_reasons": [x["reason"] for x in extras],
        "expected_pairing_role": expected_pair_tag,
    }
    return row, graph, intent


def negative_claim(relation: str, args: dict, data: dict) -> str:
    positive = realize(relation, args, data)
    forms = {
        "HOLDS": positive.replace(" has ", " does not have "),
        "OWNS": positive.replace(" belongs to ", " does not belong to "),
        "AT": positive.replace(" is at ", " is not at "),
        "OPEN": positive.replace(" is open", " is not open"),
        "DELIVERED": positive.replace(" has been delivered", " has not been delivered"),
        "CONSENT": positive.replace(" has consented", " has not consented"),
        "IDENTITY_VERIFIED": positive.replace(" is verified", " is not verified"),
        "AUTHENTICATED": positive.replace(" is authenticated", " is not authenticated"),
        "ELIGIBLE": positive.replace(" is eligible", " is not eligible"),
        "REFUND_COMPLETED": positive.replace(" is complete", " is not complete"),
        "PERMITTED": positive.replace(" is permitted ", " is not permitted "),
        "REQUESTED": positive.replace(" has requested ", " has not requested "),
        "TRANSFERRED": positive.replace(" has transferred ", " has not transferred "),
        "TRUSTS": positive.replace(" trusts ", " does not trust "),
        "ADVISES": positive.replace(" advises ", " does not advise "),
        "BORROWS": positive.replace(" borrows ", " does not borrow "),
    }
    result = forms[relation]
    if result == positive:
        raise ValueError(f"NEGATION_REALIZATION_FAILED:{relation}")
    return result


def compile_graph(row: dict, expression: dict, extra: list[dict], main_span: list[int]) -> dict:
    contents, operators, groups, roots, links = [], [], [], [], []
    labels: dict[str, str] = {}
    counter = 0

    def visit(spec: dict) -> str:
        nonlocal counter
        node_id = f"n{counter}"
        counter += 1
        evidence = [spec["evidence"]]
        if spec["kind"] == "CONTENT":
            contents.append({"id": node_id, "relation": spec["relation"],
                             "arguments": spec["arguments"], "value": spec["value"],
                             "evidence_intervals": evidence})
            return node_id
        if spec["kind"] == "AND":
            members = [visit(child) for child in spec["members"]]
            groups.append({"id": node_id, "type": "AND", "members": members,
                           "evidence_intervals": evidence})
            return node_id
        target = visit(spec["target"])
        operators.append(operator(
            node_id, spec["operator"], target, evidence,
            operator_time=spec["operator_time"],
            proposition_time=spec["proposition_time"],
            attribution=spec.get("attribution"),
            endorsement=spec.get("endorsement", "UNSPECIFIED"),
            endorser=spec.get("endorser"),
            source_authority=spec.get("source_authority", "NOT_ESTABLISHED"),
            authority_claimant=spec.get("authority_claimant"),
            holder=spec.get("holder"), record=spec.get("record"),
            evidence_scope=spec.get("evidence_scope"),
        ))
        if spec.get("label"):
            labels[spec["label"]] = node_id
        return node_id

    roots.append(visit(expression))
    constituents = [{"id": "main", "span": main_span, "root_ids": roots,
                     "status": "ACCOUNTED", "reason": None}]
    for item in extra:
        constituents.append({"id": item["id"], "span": item["span"], "root_ids": [],
                             "status": "UNRESOLVED", "reason": item["reason"]})
        if item.get("operator_label"):
            links.append({"operator_id": labels[item["operator_label"]],
                          "reference_field": item["reference_field"],
                          "span": item["span"], "constituent_id": item["id"]})
    return assemble(row, contents, operators, roots, constituents, groups, links)


def build_population() -> tuple[list[dict], list[dict], list[dict], dict]:
    inputs: list[dict] = []
    references: list[dict] = []
    intents: list[dict] = []
    families: list[dict] = []
    number = 0
    for stratum, count in STRATA:
        for _ in range(count):
            data = family_data(number)
            family_id = f"F{number + 1:02d}"
            case_rows, case_graphs, case_intents = [], [], []
            for case in range(4):
                try:
                    row, graph, intent = make_case(number, stratum, case, data)
                except Exception as error:
                    raise ValueError(
                        f"CONSTRUCTION_CASE_FAILED:{family_id}:{stratum}:c{case + 1:02d}:{error}"
                    ) from error
                case_rows.append(row); case_graphs.append(graph); case_intents.append(intent)
                inputs.append(row); references.append({"id": row["id"], "graph": graph})
                intents.append(intent)
            cases = [x["id"] for x in case_rows]
            if stratum == "role_reversal":
                pair_design = [
                    {"ids": cases[:2], "contrast": "ROLE_DIRECTION", "changed": ["content.arguments"],
                     "invariant": ["relation", "entity_inventory", "operator_scope"]},
                    {"ids": cases[2:], "contrast": "ROLE_DIRECTION_UNDER_REPORT",
                     "changed": ["content.arguments"], "invariant": ["relation", "attribution", "operator_scope"]},
                ]
            elif stratum == "unresolved_identity":
                pair_design = [
                    {"ids": cases[:2], "contrast": "KNOWN_VS_ANONYMOUS_SOURCE",
                     "changed": ["attribution.status"], "invariant": ["proposition", "report_scope"]},
                    {"ids": cases[2:], "contrast": "UNKNOWN_VS_UNRESOLVED_SOURCE",
                     "changed": ["attribution.status", "identity_link"],
                     "invariant": ["proposition", "report_scope"]},
                ]
            elif stratum == "temporal":
                time_change = (
                    ["operator_time", "proposition_time"]
                    if case_intents[2]["variant"] == "present-report-past-event"
                    else ["operator_type", "operator_time", "proposition_time"]
                )
                pair_design = [
                    {"ids": cases[:2], "contrast": "CURRENT_OR_PARAPHRASE_VS_TEMPORAL_VARIANT",
                     "changed": ["surface"] if case_intents[1]["variant"].startswith("meaning-preserving") else ["proposition_time"],
                     "invariant": ["relation", "arguments"]},
                    {"ids": cases[2:], "contrast": "REPORTING_AND_PROPOSITION_TIME",
                     "changed": time_change,
                     "invariant": ["relation", "arguments"]},
                ]
            elif stratum == "goal":
                pair_design = [
                    {"ids": cases[:2], "contrast": "MEANING_PRESERVING_OBSERVATION_PARAPHRASE",
                     "changed": ["surface", "evidence_offsets"], "invariant": ["complete_graph_without_evidence"]},
                    {"ids": cases[2:], "contrast": "GOAL_VS_REPORTED_GOAL",
                     "changed": ["report_wrapper", "attribution"], "invariant": ["goal", "future_proposition"]},
                ]
            elif stratum == "conjunction":
                pair_design = [
                    {"ids": cases[:2], "contrast": "MEANING_PRESERVING_NARY_PARAPHRASE",
                     "changed": ["surface", "evidence_offsets"], "invariant": ["complete_graph_without_evidence"]},
                    {"ids": cases[2:], "contrast": "WHOLE_GROUP_REPORT_VS_MIXED_SOURCE",
                     "changed": ["operator_scope"], "invariant": ["three_content_claims"]},
                ]
            elif stratum == "source" and number == 0:
                pair_design = [
                    {"ids": cases[:2], "contrast": "DIRECT_ASSERTION_VS_REPORTED_ASSERTION",
                     "changed": ["operator_type", "attribution"], "invariant": ["content_claim"]},
                    {"ids": cases[2:], "contrast": "NEGATION_SCOPE_REPORT_NEGATION_VS_NEGATED_REPORT",
                     "changed": ["operator_scope"], "invariant": ["source", "content_claim"]},
                ]
            elif stratum == "source":
                source_change = (
                    ["operator_type", "endorsement"]
                    if case_intents[3]["variant"] == "disavowed-quote"
                    else ["source_authority"]
                )
                pair_design = [
                    {"ids": cases[:2], "contrast": "MEANING_PRESERVING_DIRECT_PARAPHRASE",
                     "changed": ["surface", "evidence_offsets"],
                     "invariant": ["complete_graph_without_evidence"]},
                    {"ids": cases[2:], "contrast": "SOURCE_ENDORSEMENT_OR_AUTHORITY",
                     "changed": source_change,
                     "invariant": ["content_claim", "attribution_identity"]},
                ]
            elif stratum == "epistemic":
                second_contrast = (
                    ("EXPLICIT_UNKNOWN_VS_UNCERTAIN", ["epistemic_type", "holder_or_record"])
                    if number == 14 else
                    ("NOT_STATED_VS_INSUFFICIENT_EVIDENCE", ["epistemic_type", "evidence_scope"])
                )
                pair_design = [
                    {"ids": cases[:2],
                     "contrast": "POSITIVE_VS_NEGATIVE" if number == 14 else "UNCERTAIN_VS_EXPLICIT_UNKNOWN",
                     "changed": ["polarity_or_epistemic_status"],
                     "invariant": ["content_claim", "content_entities"]},
                    {"ids": cases[2:], "contrast": second_contrast[0],
                     "changed": second_contrast[1],
                     "invariant": ["content_claim", "content_entities"]},
                ]
            else:
                pair_design = [
                    {"ids": cases[:2], "contrast": "SOURCE_OR_SCOPE_CONTRAST",
                     "changed": ["operator_scope", "source_coordinates"],
                     "invariant": ["content_relation", "content_arguments"]},
                    {"ids": cases[2:], "contrast": "PROSPECTIVE_SEMANTIC_CONTRAST",
                     "changed": ["operator_coordinates", "surface"], "invariant": ["family_entities"]},
                ]
            families.append({
                "family_id": family_id, "primary_stratum": stratum,
                "secondary_strata": (["UNREGISTERED_RELATION", "PARTIAL_INPUT"]
                                     if number in UNKNOWN_RELATION_FAMILIES else []),
                "case_ids": cases, "pairs": pair_design,
                "resampling_unit": "FAMILY",
                "entity_ids_stable_where_referenced": True,
                "adjudication_basis": "Chief-authored case intent plus separate schema and contrast audit",
            })
            number += 1

    assert len(inputs) == len(references) == len(intents) == 200
    assert len({row["id"] for row in inputs}) == 200
    assert len({row["text"] for row in inputs}) == 200
    assert Counter(f["primary_stratum"] for f in families) == dict(STRATA)
    assert all(len(f["case_ids"]) == 4 and len(f["pairs"]) == 2 for f in families)
    return inputs, references, intents, {"schema": "SSA02_FAMILY_MANIFEST_V03", "families": families}


def jsonl_bytes(records: list[dict]) -> bytes:
    return ("".join(json.dumps(x, ensure_ascii=False, sort_keys=True,
                               separators=(",", ":")) + "\n" for x in records)
            .encode("utf-8", errors="strict"))


def write_file(root: Path, relative: str, payload: bytes) -> None:
    path = root / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("xb") as stream:
        stream.write(payload)
        stream.flush()
        os.fsync(stream.fileno())


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    rows, references, intents, family_manifest = build_population()
    strata = dict(Counter(f["primary_stratum"] for f in family_manifest["families"]))
    stats = {
        "rows": len(rows), "families": len(family_manifest["families"]),
        "strata": strata, "unique_texts": len({r["text"] for r in rows}),
        "unicode_rows": sum(any(ord(c) > 127 for c in r["text"]) for r in rows),
        "decomposed_unicode_rows": sum(any(unicodedata.normalize("NFD", c) != c for c in r["text"]) for r in rows),
        "unresolved_links": sum(len(r["graph"]["unresolved_identity_links"]) for r in references),
        "unknown_relation_constituents": sum(
            any(c["reason"] == "UNRESOLVED_RELATION" for c in r["graph"]["constituents"])
            for r in references),
        "model_contact": False, "development_material_used": False,
    }
    if args.dry_run:
        print(json.dumps({"status": "AUTHORING_CONSTRUCTION_CHECK_PASS", **stats}, indent=2))
        return

    if args.root.exists():
        raise FileExistsError(f"CREATE_ONLY_ROOT_EXISTS:{args.root}")
    args.root.parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix=args.root.name + ".staging-", dir=args.root.parent))
    input_payload = jsonl_bytes(rows)
    reference_payload = jsonl_bytes(references)
    intent_payload = jsonl_bytes(intents)
    family_payload = (json.dumps(family_manifest, ensure_ascii=False, sort_keys=True,
                                 indent=2) + "\n").encode("utf-8")
    input_manifest = {
        "schema": "SSA02_QUALIFICATION_INPUT_MANIFEST_V02",
        "status": "PRIVATE_FROZEN_CANDIDATE_NOT_AUTHORIZED",
        "rows": len(rows), "ordered_ids": [r["id"] for r in rows],
        "input_sha256": hashlib.sha256(input_payload).hexdigest(),
        "input_bytes": len(input_payload), "family_count": len(family_manifest["families"]),
        "reference_access_authorized": False, "model_contact": False,
    }
    construction_report = {
        "schema": "SSA02_QUALIFICATION_CONSTRUCTION_REPORT_V02",
        "status": "BUILT_AWAITING_INDEPENDENT_ADJUDICATION_AND_FREEZE",
        "author": "Chief-agent-authored", "seed": SEED, **stats,
        "references_sha256": hashlib.sha256(reference_payload).hexdigest(),
        "intents_sha256": hashlib.sha256(intent_payload).hexdigest(),
        "family_manifest_sha256": hashlib.sha256(family_payload).hexdigest(),
        "reference_release_authorized": False,
    }
    ledger = [{
        "case_id": r["id"], "family_id": r["family"],
        "source_utf8_sha256": hashlib.sha256(r["text"].encode("utf-8", errors="strict")).hexdigest(),
        "codepoints": len(r["text"]), "utf8_bytes": len(r["text"].encode("utf-8")),
        "unicode_normalization_applied": False, "discarded": False,
        "construction": "authored from frozen intent tables; schema validation passed",
    } for r in rows]
    try:
        write_file(stage, "input-release-v01/inputs.jsonl", input_payload)
        write_file(stage, "input-release-v01/INPUT-MANIFEST.json",
                   (json.dumps(input_manifest, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8"))
        write_file(stage, "reference-escrow-v01/REFERENCES.jsonl", reference_payload)
        write_file(stage, "reference-escrow-v01/AUTHORING-INTENTS.jsonl", intent_payload)
        write_file(stage, "reference-escrow-v01/FAMILIES.json", family_payload)
        write_file(stage, "custody/CONSTRUCTION-LEDGER.jsonl", jsonl_bytes(ledger))
        write_file(stage, "custody/CONSTRUCTION-REPORT.json",
                   (json.dumps(construction_report, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8"))
        stage.rename(args.root)
    except Exception:
        print(f"INCOMPLETE_STAGING_PRESERVED={stage}", file=sys.stderr)
        raise
    print(json.dumps({"status": construction_report["status"], "root": str(args.root),
                      "input_sha256": input_manifest["input_sha256"],
                      "references_sha256": construction_report["references_sha256"],
                      **stats}, indent=2))


if __name__ == "__main__":
    main()
