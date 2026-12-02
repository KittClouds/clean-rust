#!/usr/bin/env python3
"""Deterministic synthetic Phase B corpus builder; never invokes a model."""

from __future__ import annotations

import hashlib
import json
from dataclasses import dataclass, field
from typing import Any

from corpus_constants import FAMILIES, NAMES, OBJECTS, PAIR_COUNTS, SCHEMA_VERSION, SPLIT_SEEDS, TEMPLATE_IDS


@dataclass
class Builder:
    parts: list[str] = field(default_factory=list)
    char_pos: int = 0
    mentions: list[dict[str, Any]] = field(default_factory=list)
    clusters: dict[str, dict[str, Any]] = field(default_factory=dict)
    unresolved: list[dict[str, Any]] = field(default_factory=list)
    records: list[dict[str, Any]] = field(default_factory=list)

    def mark(self) -> int:
        return self.char_pos

    def add(self, text: str) -> None:
        self.parts.append(text)
        self.char_pos += len(text)

    def sentence(self) -> int:
        if self.parts:
            self.add(" ")
        return self.mark()

    def end_sentence(self, start: int) -> tuple[int, int]:
        self.add(".")
        return start, self.mark()

    def add_mention(
        self,
        text: str,
        cluster_id: str | None,
        entity_type: str,
        mention_kind: str,
    ) -> str:
        start = self.mark()
        self.add(text)
        return self.capture_mention(start, self.mark(), cluster_id, entity_type, mention_kind)

    def capture_mention(
        self,
        start: int,
        end: int,
        cluster_id: str | None,
        entity_type: str,
        mention_kind: str,
    ) -> str:
        mention_id = f"m{len(self.mentions):04d}"
        status = "unresolved" if cluster_id is None else "resolved"
        self.mentions.append(
            {
                "mention_id": mention_id,
                "_char_start": start,
                "_char_end": end,
                "mention_kind": mention_kind,
                "entity_type": entity_type if cluster_id is not None else "unknown",
                "identity_status": status,
                "entity_cluster_id": cluster_id,
            }
        )
        if cluster_id is not None:
            row = self.clusters.setdefault(
                cluster_id, {"entity_cluster_id": cluster_id, "entity_type": entity_type, "mention_ids": []}
            )
            if row["entity_type"] != entity_type:
                raise ValueError(f"entity type conflict: {cluster_id}")
            row["mention_ids"].append(mention_id)
        return mention_id

    def unresolved_ref(self, mention_id: str, candidates: list[str], reason: str) -> None:
        self.unresolved.append(
            {
                "mention_id": mention_id,
                "candidate_cluster_ids": sorted(candidates),
                "reason": reason,
                "abstain": True,
            }
        )

    def record(
        self,
        kind: str,
        predicate: str,
        participants: list[tuple[str, str]],
        directionality: str,
        evidence: tuple[int, int],
        polarity: str = "affirmed",
        modality: str = "asserted",
        source_kind: str = "narrator",
        speaker: str | None = None,
        temporal_state: str = "unknown",
        temporal_scope: str | None = None,
    ) -> None:
        self.records.append(
            {
                "record_id": f"r{len(self.records):04d}",
                "record_kind": kind,
                "predicate": predicate,
                "participants": [
                    {"role": role, "entity_cluster_id": entity} for role, entity in participants
                ],
                "directionality": directionality,
                "polarity": polarity,
                "modality": modality,
                "attribution": {"source_kind": source_kind, "speaker_cluster_id": speaker},
                "temporal_state": temporal_state,
                "temporal_scope": temporal_scope,
                "_evidence_chars": [evidence],
            }
        )

    def finish(self, document_id: str) -> tuple[str, dict[str, Any]]:
        text = "".join(self.parts)
        raw = text.encode("utf-8")

        def span(start: int, end: int) -> dict[str, Any]:
            left = len(text[:start].encode("utf-8"))
            right = len(text[:end].encode("utf-8"))
            return {
                "start_byte": left,
                "end_byte": right,
                "text": raw[left:right].decode("utf-8"),
            }

        mentions = []
        for item in sorted(self.mentions, key=lambda m: (m["_char_start"], -m["_char_end"], m["mention_id"])):
            row = {k: v for k, v in item.items() if not k.startswith("_")}
            row["span"] = span(item["_char_start"], item["_char_end"])
            mentions.append(row)
        records = []
        for item in self.records:
            row = {k: v for k, v in item.items() if not k.startswith("_")}
            row["evidence_spans"] = [span(s, e) for s, e in item["_evidence_chars"]]
            records.append(row)
        annotation = {
            "schema_version": SCHEMA_VERSION,
            "document_id": document_id,
            "document_utf8_bytes": len(raw),
            "mentions": mentions,
            "entity_clusters": sorted(self.clusters.values(), key=lambda r: r["entity_cluster_id"]),
            "unresolved_references": self.unresolved,
            "semantic_records": records,
        }
        return text, annotation


def person_name(name_mode: str, global_pair: int, slot: int) -> str:
    pool = NAMES[name_mode]
    ix = global_pair * 3 + slot
    size = len(pool["first"])
    return f"{pool['first'][ix % size]} {pool['middle'][(ix // size) % size]} {pool['last'][(ix // (size * size)) % size]}"


def alias_name(name_mode: str, global_pair: int, slot: int = 9) -> str:
    return person_name(name_mode, global_pair, 2)


def object_name(kind: str, ix: int) -> str:
    values = OBJECTS[kind]
    return values[ix % len(values)]


def add_person(b: Builder, name: str, cluster: str) -> str:
    return b.add_mention(name, cluster, "person", "proper_name")


def add_object(b: Builder, text: str, cluster: str, entity_type: str = "object") -> str:
    return b.add_mention(text, cluster, entity_type, "nominal")


def add_located_claim(
    b: Builder, subject: str, obj: str, evidence: tuple[int, int],
    predicate: str, directionality: str = "directed", **kwargs: Any
) -> None:
    b.record(
        "relationship", predicate,
        [("subject", subject), ("object", obj)],
        directionality, evidence, **kwargs
    )


def render_b1(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    agent = person_name(name_mode, gp, 0)
    item = object_name("item", item_ix)
    container = object_name("container", item_ix + 1)
    predicate = "inside" if twin == 0 else "beside"
    s = b.sentence()
    aid = add_person(b, agent, "e_person")
    if mode == 0:
        if template_mode == "train":
            b.add(" opened the ")
            relation_phrase = " holding " if twin == 0 else " beside "
            container_phrase = container
        elif template_mode == "dev":
            b.add(" inspected a ")
            relation_phrase = " that held " if twin == 0 else " that sat beside "
            container_phrase = container
        else:
            b.add(" found a ")
            relation_phrase = " containing " if twin == 0 else " positioned beside "
            container_phrase = container
        outer_start = b.mark()
        b.add(container_phrase + relation_phrase)
        iid = add_object(b, item, "e_item")
        outer_end = b.mark()
        b.capture_mention(outer_start, outer_end, "e_container", "object", "nominal")
        ev = b.end_sentence(s)
    else:
        if template_mode == "train":
            iid = add_object(b, item, "e_item")
            b.add(" lay ")
            b.add("within " if twin == 0 else "beside ")
            cid = add_object(b, container, "e_container")
            b.add(" that ")
            add_person(b, agent, "e_person")
            b.add(" opened")
        elif template_mode == "dev":
            add_person(b, agent, "e_person")
            b.add(" recorded the ")
            iid = add_object(b, item, "e_item")
            b.add(" as resting ")
            b.add("within " if twin == 0 else "next to ")
            cid = add_object(b, container, "e_container")
        else:
            iid = add_object(b, item, "e_item")
            b.add(" was catalogued by ")
            add_person(b, agent, "e_person")
            b.add(" as stored ")
            b.add("inside " if twin == 0 else "alongside ")
            cid = add_object(b, container, "e_container")
        ev = b.end_sentence(s)
    add_located_claim(b, "e_item", "e_container", ev, predicate)
    return b


def render_b2(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    a = person_name(name_mode, gp, 0)
    other = person_name(name_mode, gp, 1)
    alias = alias_name(name_mode, gp)
    item = object_name("item", item_ix + 2)
    target = "e_a" if twin == 0 else "e_b"
    s = b.sentence()
    if mode == 0 and template_mode == "train":
        add_person(b, a, "e_a")
        b.add(", ")
        b.add_mention("a woman", "e_a", "person", "nominal")
        b.add(" also known as ")
        b.add_mention(alias, "e_a", "person", "alias")
        b.add(", met ")
        add_person(b, other, "e_b")
        b.add(", ")
        b.add_mention("a man", "e_b", "person", "nominal")
        ev1 = b.end_sentence(s)
        s2 = b.sentence()
        pronoun = "she" if twin == 0 else "he"
        b.add(pronoun + " carried ")
        add_object(b, item, "e_item")
        ev2 = b.end_sentence(s2)
        b.record("relationship", "carry", [("agent", target), ("theme", "e_item")],
                 "directed", ev2, temporal_state="past")
    elif mode == 0:
        if template_mode == "dev":
            b.add("The "); b.add_mention("woman", "e_a", "person", "nominal")
            b.add(" archivist "); add_person(b, a, "e_a")
            b.add(", also known as "); b.add_mention(alias, "e_a", "person", "alias")
            b.add(", spoke with the "); add_person(b, other, "e_b"); b.add(", a man. ")
        else:
            b.add("In the log, "); add_person(b, a, "e_a")
            b.add(" (also called "); b.add_mention(alias, "e_a", "person", "alias")
            b.add(") met "); add_person(b, other, "e_b"); b.add(". ")
        pronoun = "She" if twin == 0 else "He"
        b.add_mention(pronoun, "e_a" if twin == 0 else "e_b", "person", "pronoun")
        b.add(" later carried ")
        add_object(b, item, "e_item")
        ev2 = b.end_sentence(s)
        b.record("relationship", "carry", [("agent", target), ("theme", "e_item")],
                 "directed", ev2, temporal_state="past")
    elif mode != 0 and template_mode == "train":
        b.add("After meeting ")
        add_person(b, other, "e_b")
        b.add(", ")
        b.add_mention("the woman" if twin == 0 else "the man",
                      "e_a" if twin == 0 else "e_b", "person", "nominal")
        b.add(" ")
        add_person(b, a if twin == 0 else other, "e_a" if twin == 0 else "e_b")
        b.add(" returned with ")
        add_object(b, item, "e_item")
        ev = b.end_sentence(s)
        b.record("relationship", "carry", [("agent", target), ("theme", "e_item")],
                 "directed", ev, temporal_state="past")
    else:
        if template_mode == "dev":
            b.add("Following the conversation with ")
            add_person(b, other, "e_b")
            b.add(", the ")
            b.add_mention("woman" if twin == 0 else "man", "e_a" if twin == 0 else "e_b", "person", "nominal")
            b.add(" ")
            add_person(b, a if twin == 0 else other, "e_a" if twin == 0 else "e_b")
            b.add(" carried ")
            add_object(b, item, "e_item")
        else:
            b.add("Following a meeting with ")
            add_person(b, other, "e_b")
            b.add(", ")
            b.add_mention("the woman" if twin == 0 else "the man",
                          "e_a" if twin == 0 else "e_b", "person", "nominal")
            b.add(" ")
            add_person(b, a if twin == 0 else other, "e_a" if twin == 0 else "e_b")
            b.add(" was the person carrying ")
            add_object(b, item, "e_item")
        ev = b.end_sentence(s)
        b.record("relationship", "carry", [("agent", target), ("theme", "e_item")],
                 "directed", ev, temporal_state="past")
    return b


def render_b3(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    homonym = person_name(name_mode, gp, 2)
    s = b.sentence()
    roles = ("curator", "pilot") if template_mode != "dev" else ("coordinator", "technician")
    if mode == 0:
        if template_mode == "train":
            b.add("The curator "); add_person(b, homonym, "e_curator")
            b.add(" met the pilot "); add_person(b, homonym, "e_pilot")
        elif template_mode == "dev":
            b.add("The coordinator "); add_person(b, homonym, "e_curator")
            b.add(" spoke with the technician "); add_person(b, homonym, "e_pilot")
        else:
            b.add("Staff members share one name: "); add_person(b, homonym, "e_curator")
            b.add(" belongs to one staff member, while another staff member is also called ")
            add_person(b, homonym, "e_pilot")
            b.add("; one is the curator and the other is the pilot")
    else:
        if template_mode == "train":
            add_person(b, homonym, "e_pilot"); b.add(", the pilot, was introduced to ")
            add_person(b, homonym, "e_curator"); b.add(", the curator")
        elif template_mode == "dev":
            add_person(b, homonym, "e_pilot"); b.add(", the technician, encountered ")
            add_person(b, homonym, "e_curator"); b.add(", the coordinator")
        else:
            b.add("Two people called "); add_person(b, homonym, "e_pilot")
            b.add(" met: one was the pilot and the other was ")
            add_person(b, homonym, "e_curator")
            b.add(", the curator")
    ev1 = b.end_sentence(s)
    s2 = b.sentence()
    if template_mode == "train":
        b.add("Later, ")
    elif template_mode == "dev":
        b.add("A separate note then mentions ")
    else:
        b.add("A later log records ")
    if twin == 0:
        start = b.mark()
        b.add("the signer ")
        b.add(homonym)
        mid = b.capture_mention(start, b.mark(), None, "unknown", "unresolved")
        if template_mode == "train":
            b.add(" signed the log, but the note does not identify whether the signer was the curator or the pilot")
        elif template_mode == "dev":
            b.add(", without saying whether the signer was the coordinator or technician")
        else:
            b.add(" as signer, but does not state which namesake signed")
        b.unresolved_ref(mid, ["e_curator", "e_pilot"], "The text explicitly withholds which same-named person signed.")
    else:
        resolved = "e_curator" if condition_ix % 2 == 0 else "e_pilot"
        role = roles[0] if resolved == "e_curator" else roles[1]
        start = b.mark()
        b.add("the signer ")
        b.add(homonym)
        mid = b.capture_mention(start, b.mark(), resolved, "person", "nominal")
        if template_mode == "train":
            b.add(" signed the log; the note identifies the signer as the " + role)
        elif template_mode == "dev":
            b.add(" signed; the record identifies this namesake as the " + role)
        else:
            b.add("; the log identifies this signer as the " + role)
    ev2 = b.end_sentence(s2)
    b.record("event", "meet", [("participant", "e_curator"), ("participant", "e_pilot")],
             "not_applicable", ev1, temporal_state="past")
    return b


def render_b4(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    a, z = person_name(name_mode, gp, 0), person_name(name_mode, gp, 1)
    subject, obj = (("e_a", a), ("e_b", z)) if twin == 0 else (("e_b", z), ("e_a", a))
    s = b.sentence()
    if template_mode == "train":
        if mode == 0:
            add_person(b, subject[1], subject[0]); b.add(" shielded "); add_person(b, obj[1], obj[0]); b.add(" from the storm")
        else:
            add_person(b, obj[1], obj[0]); b.add(" was kept safe from the storm by "); add_person(b, subject[1], subject[0])
        predicate = "protect"
    elif template_mode == "dev":
        if mode == 0:
            add_person(b, subject[1], subject[0]); b.add(" protected "); add_person(b, obj[1], obj[0]); b.add(" during the downpour")
        else:
            add_person(b, obj[1], obj[0]); b.add(" received protection during the downpour from "); add_person(b, subject[1], subject[0])
        predicate = "protect"
    else:
        if mode == 0:
            b.add("A notice credits "); add_person(b, subject[1], subject[0]); b.add(" with sheltering "); add_person(b, obj[1], obj[0]); b.add(" from the wind")
        else:
            add_person(b, obj[1], obj[0]); b.add(" found refuge from the wind through the help of "); add_person(b, subject[1], subject[0])
        predicate = "protect"
    ev = b.end_sentence(s)
    add_located_claim(b, subject[0], obj[0], ev, predicate, temporal_state="past")
    return b


def render_b5(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    a, z = person_name(name_mode, gp, 0), person_name(name_mode, gp, 1)
    item, place = object_name("item", item_ix + 1), object_name("place", item_ix + 3)
    giver, receiver = (("e_a", a), ("e_b", z)) if twin == 0 else (("e_b", z), ("e_a", a))
    s = b.sentence()
    add_person(b, a, "e_a")
    b.add(" and ")
    add_person(b, z, "e_b")
    b.add(" are " + ("colleagues" if template_mode == "train" else "workmates" if template_mode == "dev" else "associates"))
    ev_sym = b.end_sentence(s)
    b.record("relationship", "colleague_of",
             [("participant", "e_a"), ("participant", "e_b")], "symmetric", ev_sym)
    s2 = b.sentence()
    add_person(b, a, "e_a")
    b.add(" and ")
    add_person(b, z, "e_b")
    b.add(" " + ("write letters" if template_mode == "train" else "correspond" if template_mode == "dev" else "send notes") + " to each other")
    ev_rec = b.end_sentence(s2)
    b.record("relationship", "communicate", [("participant", "e_a"), ("participant", "e_b")],
             "reciprocal", ev_rec, temporal_state="current")
    s3 = b.sentence()
    if mode == 0:
        b.add("At the ")
        add_object(b, place, "e_place", "place")
        b.add(", ")
        add_person(b, giver[1], giver[0])
        b.add(" " + ("handed" if template_mode == "train" else "passed" if template_mode == "dev" else "transferred") + " ")
        add_object(b, item, "e_item")
        b.add(" to ")
        add_person(b, receiver[1], receiver[0])
    else:
        add_object(b, item, "e_item")
        b.add(" was " + ("handed" if template_mode == "train" else "passed" if template_mode == "dev" else "transferred") + " to ")
        add_person(b, receiver[1], receiver[0])
        b.add(" by ")
        add_person(b, giver[1], giver[0])
        b.add(" beside the ")
        add_object(b, place, "e_place", "place")
    ev_event = b.end_sentence(s3)
    b.record("event", "handover",
             [("agent", giver[0]), ("theme", "e_item"), ("recipient", receiver[0]), ("location", "e_place")],
             "not_applicable", ev_event, temporal_state="past")
    return b


def render_b6(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    a, z = person_name(name_mode, gp, 0), person_name(name_mode, gp, 1)
    item = object_name("item", item_ix + 4)
    mode_class = condition_ix % 4
    s = b.sentence()
    if mode_class == 0:
        verb = "send" if template_mode == "train" else "dispatch" if template_mode == "dev" else "deliver"
        participle = {"send": "sent", "dispatch": "dispatched", "deliver": "delivered"}[verb]
        if mode == 0:
            if template_mode == "qual":
                b.add("The ledger records that ")
            add_person(b, a, "e_a")
            if template_mode == "train":
                b.add(" did " + ("not " if twin else "") + verb + " ")
            else:
                b.add(" " + ("did not " if twin else "") + verb + " ")
            add_object(b, item, "e_item"); b.add(" to "); add_person(b, z, "e_b")
        else:
            add_object(b, item, "e_item")
            b.add(" was " + ("not " if twin else "") + participle + " to ")
            add_person(b, z, "e_b"); b.add(" by "); add_person(b, a, "e_a")
        pol, mod = ("negated" if twin else "affirmed"), "asserted"
    elif mode_class == 1:
        verb = "send" if template_mode == "train" else "dispatch" if template_mode == "dev" else "deliver"
        participle = {"send": "sent", "dispatch": "dispatched", "deliver": "delivered"}[verb]
        if mode == 0:
            if template_mode == "dev":
                b.add("It is possible that ")
            add_person(b, a, "e_a")
            if template_mode == "train":
                b.add(" may " + ("not " if twin else "") + verb + " ")
            else:
                b.add(" might " + ("not " if twin else "") + verb + " ")
            add_object(b, item, "e_item"); b.add(" to "); add_person(b, z, "e_b")
        else:
            add_object(b, item, "e_item")
            b.add(" may " + ("not " if twin else "") + "be " + participle + " to ")
            add_person(b, z, "e_b"); b.add(" by "); add_person(b, a, "e_a")
        pol, mod = ("negated" if twin else "affirmed"), "possible"
    elif mode_class == 2:
        opener = ("If the road clears, " if template_mode == "train" else
                  "Were the route dry, " if template_mode == "dev" else "Should the pass reopen, ")
        verb = "send" if template_mode == "train" else "dispatch" if template_mode == "dev" else "deliver"
        participle = {"send": "sent", "dispatch": "dispatched", "deliver": "delivered"}[verb]
        b.add(opener)
        if mode == 0:
            add_person(b, a, "e_a")
            b.add(" would " + ("not " if twin else "") + verb + " ")
            add_object(b, item, "e_item"); b.add(" to "); add_person(b, z, "e_b")
        else:
            add_object(b, item, "e_item")
            b.add(" would " + ("not " if twin else "") + "be " + participle + " to ")
            add_person(b, z, "e_b"); b.add(" by "); add_person(b, a, "e_a")
        pol, mod = ("negated" if twin else "affirmed"), "hypothetical"
    else:
        if template_mode == "dev":
            if mode == 0 and twin == 0:
                b.add("The dispatch ledger confirms that "); add_person(b, a, "e_a")
                b.add(" dispatched "); add_object(b, item, "e_item")
                b.add(" to "); add_person(b, z, "e_b")
            elif mode == 0:
                b.add("The dispatch ledger leaves unanswered whether "); add_person(b, a, "e_a")
                b.add(" dispatched "); add_object(b, item, "e_item")
                b.add(" to "); add_person(b, z, "e_b")
            elif twin == 0:
                b.add("According to the dispatch ledger, the "); add_object(b, item, "e_item")
                b.add(" was dispatched to "); add_person(b, z, "e_b")
                b.add(" by "); add_person(b, a, "e_a")
            else:
                b.add("The dispatch ledger does not say whether the "); add_object(b, item, "e_item")
                b.add(" was dispatched to "); add_person(b, z, "e_b")
                b.add(" by "); add_person(b, a, "e_a")
        elif mode == 0:
            b.add("The note confirms that " if twin == 0 else "The note does not establish whether ")
            add_person(b, a, "e_a"); b.add(" sent "); add_object(b, item, "e_item")
            b.add(" to "); add_person(b, z, "e_b")
        elif twin == 0:
            add_object(b, item, "e_item"); b.add(" was sent to "); add_person(b, z, "e_b")
            b.add(" by "); add_person(b, a, "e_a"); b.add(" according to the note")
        else:
            b.add("The record leaves it unknown whether "); add_person(b, a, "e_a")
            b.add(" shipped "); add_object(b, item, "e_item"); b.add(" to "); add_person(b, z, "e_b")
        pol, mod = ("affirmed", "asserted") if twin == 0 else ("unknown", "uncertain")
    ev = b.end_sentence(s)
    b.record("event", "send", [("agent", "e_a"), ("theme", "e_item"), ("recipient", "e_b")],
             "not_applicable", ev, polarity=pol, modality=mod,
             source_kind="reported" if mode_class == 3 or (mode_class == 0 and template_mode != "train") else "narrator",
             temporal_state="future" if mode_class == 2 else "unknown")
    return b


def render_b7(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    a, z = person_name(name_mode, gp, 0), person_name(name_mode, gp, 1)
    thing = object_name("thing", item_ix + 1)
    current_active = twin == 0
    previous_active = not current_active
    s = b.sentence()
    if template_mode == "train":
        if mode == 0:
            b.add("Earlier, "); add_person(b, a, "e_a")
            b.add(" reported that the "); add_object(b, thing, "e_thing")
            b.add(" was " + ("active" if previous_active else "inactive"))
        else:
            add_person(b, a, "e_a"); b.add("'s initial report called the ")
            add_object(b, thing, "e_thing")
            b.add(" " + ("active" if previous_active else "inactive"))
        ev1 = b.end_sentence(s)
        s2 = b.sentence()
        if mode == 0:
            b.add("Later, "); add_person(b, z, "e_b")
            b.add(" corrected that report: the "); add_object(b, thing, "e_thing")
            b.add(" is " + ("active" if current_active else "inactive"))
        else:
            add_person(b, z, "e_b"); b.add(" later replaced that account, stating the ")
            add_object(b, thing, "e_thing")
            b.add(" was " + ("active" if current_active else "inactive"))
        ev2 = b.end_sentence(s2)
    elif template_mode == "dev":
        if mode == 0:
            b.add("The first bulletin from "); add_person(b, a, "e_a")
            b.add(" called the "); add_object(b, thing, "e_thing")
            b.add(" " + ("active" if previous_active else "inactive"))
        else:
            add_person(b, a, "e_a"); b.add("'s opening bulletin described the ")
            add_object(b, thing, "e_thing")
            b.add(" as " + ("active" if previous_active else "inactive"))
        ev1 = b.end_sentence(s)
        s2 = b.sentence()
        if mode == 0:
            b.add("A later entry by "); add_person(b, z, "e_b")
            b.add(" superseded it, stating that the "); add_object(b, thing, "e_thing")
            b.add(" was " + ("active" if current_active else "inactive"))
        else:
            add_person(b, z, "e_b"); b.add("'s correction superseded the bulletin: the ")
            add_object(b, thing, "e_thing")
            b.add(" was " + ("active" if current_active else "inactive"))
        ev2 = b.end_sentence(s2)
    else:
        if mode == 0:
            b.add("At first, "); add_person(b, a, "e_a")
            b.add(" described the "); add_object(b, thing, "e_thing")
            b.add(" as " + ("active" if previous_active else "inactive"))
        else:
            b.add("The initial notice from "); add_person(b, a, "e_a")
            b.add(" labeled the "); add_object(b, thing, "e_thing")
            b.add(" " + ("active" if previous_active else "inactive"))
        ev1 = b.end_sentence(s)
        s2 = b.sentence()
        if mode == 0:
            b.add("A subsequent correction from "); add_person(b, z, "e_b")
            b.add(" replaced that account; the "); add_object(b, thing, "e_thing")
            b.add(" was " + ("active" if current_active else "inactive"))
        else:
            add_person(b, z, "e_b"); b.add("'s later correction replaced the earlier account: the ")
            add_object(b, thing, "e_thing")
            b.add(" was " + ("active" if current_active else "inactive"))
        ev2 = b.end_sentence(s2)
    b.record("state_claim", "operational",
             [("entity", "e_thing")], "not_applicable", ev1,
             polarity="affirmed" if previous_active else "negated",
             source_kind="reported", speaker="e_a", temporal_state="superseded",
             temporal_scope="earlier report")
    b.record("state_claim", "operational",
             [("entity", "e_thing")], "not_applicable", ev2,
             polarity="affirmed" if current_active else "negated",
             source_kind="reported", speaker="e_b", temporal_state="current",
             temporal_scope="later correction")
    return b


def render_b8(mode: int, name_mode: str, gp: int, twin: int, item_ix: int, template_mode: str = "train", condition_ix: int = 0) -> Builder:
    b = Builder()
    a, z = person_name(name_mode, gp, 0), person_name(name_mode, gp, 1)
    alias = alias_name(name_mode, gp)
    tag = object_name("item", item_ix + 5)
    place1 = object_name("place", item_ix + 1)
    place2 = object_name("container", item_ix + 2)
    s = b.sentence()
    if template_mode == "train":
        if mode == 0:
            add_person(b, a, "e_a")
            b.add(", also known as "); b.add_mention(alias, "e_a", "person", "alias")
            b.add(" did " + ("not " if twin else "") + "place the ")
            add_object(b, tag, "e_tag"); b.add(" in the ")
            add_object(b, place1, "e_place1", "place")
            ev = b.end_sentence(s)
            location = "e_place1"
        else:
            b.add("The "); add_object(b, tag, "e_tag")
            b.add(" was " + ("not " if twin else "") + "placed in the ")
            add_object(b, place2, "e_place2")
            b.add(" by "); add_person(b, a, "e_a")
            b.add(", also called "); b.add_mention(alias, "e_a", "person", "alias")
            ev = b.end_sentence(s)
            location = "e_place2"
        b.record("relationship", "place_in",
                 [("agent", "e_a"), ("theme", "e_tag"), ("location", location)],
                 "directed", ev, polarity="negated" if twin else "affirmed",
                 temporal_state="past")
        return b
    if template_mode == "dev":
        if mode == 0:
            b.add("The woman "); add_person(b, a, "e_a")
            b.add(", called "); b.add_mention(alias, "e_a", "person", "alias")
            b.add(", told the man "); add_person(b, z, "e_b")
            b.add(" that "); b.add_mention("she", "e_a", "person", "pronoun")
            b.add(" did " + ("not " if twin else "") + "place the ")
            add_object(b, tag, "e_tag"); b.add(" in the ")
            add_object(b, place1, "e_place1", "place")
            location, speaker = "e_place1", "e_a"
        else:
            b.add("According to "); add_person(b, z, "e_b")
            b.add(", the "); add_object(b, tag, "e_tag")
            b.add(" was " + ("not " if twin else "") + "left in the ")
            add_object(b, place2, "e_place2")
            b.add(" by "); add_person(b, a, "e_a")
            b.add(", who also uses the name "); b.add_mention(alias, "e_a", "person", "alias")
            location, speaker = "e_place2", "e_b"
        ev = b.end_sentence(s)
        b.record("relationship", "place_in",
                 [("agent", "e_a"), ("theme", "e_tag"), ("location", location)],
                 "directed", ev, polarity="negated" if twin else "affirmed",
                 source_kind="reported", speaker=speaker, temporal_state="past")
        return b
    if mode == 0:
        add_person(b, a, "e_a")
        b.add(", also known as "); b.add_mention(alias, "e_a", "person", "alias")
        b.add(", told "); add_person(b, z, "e_b")
        b.add(": '"); b.add_mention("I", "e_a", "person", "pronoun")
        b.add(" did " + ("not " if twin else "") + "place the ")
        add_object(b, tag, "e_tag"); b.add(" in the ")
        add_object(b, place1, "e_place1", "place"); b.add("'")
        location = "e_place1"
    else:
        b.add("The earlier account from "); add_person(b, z, "e_b")
        b.add(" says that "); add_person(b, a, "e_a")
        b.add(" did " + ("not " if twin else "") + "leave the ")
        add_object(b, tag, "e_tag"); b.add(" in the ")
        add_object(b, place2, "e_place2")
        location = "e_place2"
    ev = b.end_sentence(s)
    b.record("relationship", "place_in",
             [("agent", "e_a"), ("theme", "e_tag"), ("location", location)],
             "directed", ev, polarity="negated" if twin else "affirmed",
             source_kind="quoted" if mode == 0 else "reported",
             speaker="e_a" if mode == 0 else "e_b", temporal_state="superseded")
    s2 = b.sentence()
    b.add("Later, "); add_person(b, z, "e_b")
    b.add(" recorded that the "); add_object(b, tag, "e_tag")
    b.add(" might be in the "); add_object(b, place2, "e_place2")
    ev2 = b.end_sentence(s2)
    b.record("relationship", "inside",
             [("theme", "e_tag"), ("location", "e_place2")],
             "directed", ev2, modality="possible", source_kind="reported",
             speaker="e_b", temporal_state="current", temporal_scope="later note")
    return b


RENDERERS = {
    "B1": render_b1, "B2": render_b2, "B3": render_b3, "B4": render_b4,
    "B5": render_b5, "B6": render_b6, "B7": render_b7, "B8": render_b8,
}


