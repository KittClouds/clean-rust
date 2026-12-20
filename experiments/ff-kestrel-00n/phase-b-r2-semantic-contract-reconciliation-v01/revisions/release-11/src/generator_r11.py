"""Deterministic, text-grounded FF-KESTREL Phase B-R2 generator."""

from __future__ import annotations

import hashlib
import json
from dataclasses import dataclass, field
from typing import Any

SCHEMA_VERSION = "ff-kestrel-00n.semantic-output.v5"
FAMILIES = tuple(f"B{i}" for i in range(1, 9))
SEEDS = {"train": 2026112961, "dev": 2026112967}
ROOTS = {"train": 800, "dev": 160}
RELEASE_ID = "FF-KESTREL-00N-PB-R2-TEACHING-20261129-11"
DEV_NAME_ROOT_OFFSET = 1300  # R11 uses a disjoint DEV name vocabulary and deterministic root window.

NAME_POOLS = {
    "train": {
        "female": "Ari Mara Tessa Lena Nia Rhea Mira Tala Anika Esme Juno Petra Faye Hana Livia Noa Romy Veda Suri Elara".split(),
        "male": "Ivo Omar Kellan Soren Ren Bram Oren Silas Evren Galen Ilan Kiran Merek Tovin Cato Gideon Idris Pax Dorian Amias".split(),
        "middle": "Alden Beatrix Corin Delia Evren Fia Galen Hestia Ilan Jessa Kiran Luma Merek Nola Oriel Pella Quen Riven Sella Tovin".split(),
        "last": "Lorne Vale Mercer Rowan Bell Arden Frost Hale Keene Marlow Voss Rook Sable Wren Calder Finch Ellery Hart Lowell Morrow".split(),
    },
    "dev": {
        "female": "Anwen Brielle Cassiopeia Damaris Eulalia Faustina Georgina Hannelore Iliana Jessamy Katriana Leonora Morwenna Nimue Ondine Portia Quinta Rosamund Sidonie Tamsin".split(),
        "male": "Aurelian Benedict Caspian Demetrius Emilian Florian Godric Hadriel Ignatius Jareth Kieran Lysander Maximilian Nikolai Oberon Quillian Roland Sebastian Thaddeus Ulysses".split(),
        "middle": "Alistair Bascombe Celandine Devereux Eilonwy Faulkner Garrison Huxley Isambard Jericho Kester Lazuli Merton Novalis Oxbow Percival Quasar Riordan Sorrell Teague".split(),
        "last": "Anstruther Bellingham Carroway Dunsany Enfield Frobisher Glassford Harrow Ingram Jarrow Kirkland Levesque Moorcroft Norwood Oakes Penrose Quince Radnor Sutherland Tindall".split(),
    },
}

OBJECTS = {
    "train": {
        "item": ["brass key", "paper parcel", "blue folder", "glass token", "linen map", "copper tag"],
        "container": ["cedar case", "woven pouch", "stone cabinet", "canvas box", "tin drawer", "leather satchel"],
        "place": ["archive", "workshop", "courtyard", "station", "pier", "garden"],
        "device": ["signal tower", "beacon", "weather mast", "lamp", "relay", "marker"],
    },
    "dev": {
        "item": ["silver compass", "wool packet", "green ledger", "ceramic badge", "velvet chart", "iron seal"],
        "container": ["map chest", "reed basket", "oak cupboard", "canvas trunk", "clay jar", "metal drawer"],
        "place": ["reading room", "boathouse", "square", "depot", "footbridge", "orchard"],
        "device": ["signal mast", "warning bell", "wind gauge", "beacon light", "relay post", "marker pole"],
    },
}

# R1-R8 exhausted prior B1 DEV wording combinations. R11 uses a fresh object
# vocabulary band while preserving the same three-role containment structure.
DEV_B1_OBJECTS = {
    "item": ["velvet token", "marble folio", "cobalt whistle", "paperweight tile", "silk scroll", "onyx seal"],
    "container": ["ashwood coffer", "bamboo hamper", "nickel cabinet", "willow crate", "porcelain drawer", "maple trunk"],
    "place": ["harbor reading room", "hilltop boathouse", "market arcade", "tram depot", "granite footbridge", "birch orchard"],
}

TEMPLATES = {
    "B1": {"train": ["relative-inside-active", "relative-inside-passive"], "dev": ["appositive-inside", "active-containment-and-result"]},
    "B2": {"train": ["explicit-gender-alias-pronoun", "role-nominal-alias-pronoun"], "dev": ["parenthetical-alias-anaphor", "cleft-alias-pronoun"]},
    "B3": {"train": ["homonym-unresolved-signer", "homonym-resolved-signer"], "dev": ["different-person-namesake", "role-appositive-namesake"]},
    "B4": {"train": ["active-shield", "passive-shield"], "dev": ["active-defend", "passive-defend"]},
    "B5": {"train": ["colleagues-each-other-handover", "passive-handover"], "dev": ["work-colleagues-exchange-letters-pass", "recipient-active-receive"]},
    "B6": {"train": ["send-modal-conditional-report-active", "send-modal-conditional-report-passive"], "dev": ["dispatch-modal-counterfactual-uncertainty-active", "dispatch-modal-counterfactual-uncertainty-passive"]},
    "B7": {"train": ["earlier-report-later-correction", "initial-bulletin-replacement"], "dev": ["later-replacement-first", "current-status-prior-claim"]},
    "B8": {"train": ["alias-quote-negation-later-modal", "attributed-quote-modal-composition"], "dev": ["attributed-denial-and-possible-location", "source-fronted-denial-composition"]},
}


@dataclass
class Builder:
    parts: list[str] = field(default_factory=list)
    char_pos: int = 0
    mentions: list[dict[str, Any]] = field(default_factory=list)
    clusters: dict[str, dict[str, Any]] = field(default_factory=dict)
    unresolved: list[dict[str, Any]] = field(default_factory=list)
    records: list[dict[str, Any]] = field(default_factory=list)
    event_ix: int = 0

    def mark(self) -> int:
        return self.char_pos

    def add(self, text: str) -> None:
        self.parts.append(text)
        self.char_pos += len(text)

    def sentence_start(self) -> int:
        if self.parts:
            self.add(" ")
        return self.mark()

    def sentence_end(self, start: int) -> tuple[int, int]:
        if self.parts and self.parts[-1].endswith('"'):
            self.parts[-1] = self.parts[-1][:-1] + '."'
            self.char_pos += 1
        else:
            self.add(".")
        return start, self.mark()

    def _mention(self, start: int, end: int, cluster: str | None, entity_type: str,
                 kind: str, candidates: tuple[str, ...] = (), reason: str | None = None) -> str:
        mid = f"m{len(self.mentions):04d}"
        resolved = cluster is not None
        self.mentions.append({
            "mention_id": mid, "_start": start, "_end": end, "mention_kind": kind,
            "entity_type": entity_type,
            "identity_status": "resolved" if resolved else "unresolved",
            "entity_cluster_id": cluster,
        })
        if resolved:
            row = self.clusters.setdefault(cluster, {"entity_cluster_id": cluster, "entity_type": entity_type, "mention_ids": []})
            if row["entity_type"] != entity_type:
                raise ValueError(f"entity type conflict for {cluster}")
            row["mention_ids"].append(mid)
        else:
            self.unresolved.append({
                "mention_id": mid, "candidate_cluster_ids": sorted(candidates),
                "reason": reason or "The text does not identify one referent.", "abstain": True,
            })
        return mid

    def mention(self, text: str, cluster: str | None, entity_type: str, kind: str,
                candidates: tuple[str, ...] = (), reason: str | None = None) -> str:
        start = self.mark()
        self.add(text)
        return self._mention(start, self.mark(), cluster, entity_type, kind, candidates, reason)

    def mention_span(self, start: int, end: int, cluster: str, entity_type: str, kind: str) -> str:
        return self._mention(start, end, cluster, entity_type, kind)

    @staticmethod
    def _participant(role: str, cluster: str | None, candidates: tuple[str, ...] = ()) -> dict[str, Any]:
        return {
            "role": role, "entity_cluster_id": cluster,
            "resolution_status": "resolved" if cluster is not None else "unresolved",
            "candidate_cluster_ids": sorted(candidates),
        }

    def record(self, kind: str, predicate: str, participants: list[tuple[str, str | None]],
               directionality: str, evidence_sets: list[list[tuple[int, int]]],
               polarity: str = "affirmed", modality: str = "asserted",
               source_kind: str = "narrator", speaker: str | None = None,
               speaker_status: str = "not_applicable", speaker_candidates: tuple[str, ...] = (),
               temporal_state: str = "unknown", temporal_scope: str | None = None,
               unresolved_participant_candidates: dict[str, tuple[str, ...]] | None = None) -> None:
        unresolved_participant_candidates = unresolved_participant_candidates or {}
        record_id = f"r{len(self.records):04d}"
        event_id = None
        if kind == "event":
            event_id = f"ev{self.event_ix:04d}"
            self.event_ix += 1
        self.records.append({
            "record_id": record_id, "event_id": event_id, "record_kind": kind,
            "predicate": predicate,
            "participants": [self._participant(role, entity, unresolved_participant_candidates.get(role, ()))
                             for role, entity in participants],
            "directionality": directionality, "polarity": polarity, "modality": modality,
            "attribution": {
                "source_kind": source_kind, "attribution_entity_cluster_id": speaker,
                "attribution_entity_resolution": speaker_status,
                "candidate_attribution_entity_cluster_ids": sorted(speaker_candidates),
            },
            "temporal_state": temporal_state, "temporal_scope": temporal_scope,
            "_evidence_sets": evidence_sets,
        })

    def finish(self, document_id: str) -> tuple[str, dict[str, Any]]:
        text = "".join(self.parts)
        raw = text.encode("utf-8")

        def span(char_start: int, char_end: int) -> dict[str, Any]:
            start = len(text[:char_start].encode("utf-8"))
            end = len(text[:char_end].encode("utf-8"))
            return {"start_byte": start, "end_byte": end, "text": raw[start:end].decode("utf-8")}

        mentions = []
        for item in sorted(self.mentions, key=lambda x: (x["_start"], -x["_end"], x["mention_id"])):
            mentions.append({k: v for k, v in item.items() if not k.startswith("_")} | {"span": span(item["_start"], item["_end"])})
        records = []
        for item in self.records:
            row = {k: v for k, v in item.items() if not k.startswith("_")}
            row["evidence_alternatives"] = [[span(a, b) for a, b in group] for group in item["_evidence_sets"]]
            records.append(row)
        annotation = {
            "schema_version": SCHEMA_VERSION, "document_id": document_id,
            "document_utf8_bytes": len(raw),
            "annotation_completeness": "complete_within_ontology", "coverage_notes": [],
            "mentions": mentions,
            "entity_clusters": sorted(self.clusters.values(), key=lambda x: x["entity_cluster_id"]),
            "unresolved_references": self.unresolved, "semantic_records": records,
        }
        return text, annotation


def person_name(split: str, global_root: int, slot: int) -> str:
    pool = NAME_POOLS[split]
    firsts = pool["female"] if slot == 0 else pool["male"]
    ix = global_root * 2 + slot
    first = firsts[ix % 20]
    middle = pool["middle"][(ix // 20) % 20]
    last = pool["last"][(ix // 400) % 20]
    return f"{first} {middle} {last}"


def alias_for(name: str) -> str:
    first, _middle, last = name.split(" ")
    return f"{first[0]}. {last}"


def object_for(split: str, kind: str, salt: int) -> str:
    pool = OBJECTS[split][kind]
    return pool[salt % len(pool)]


def render_b1(b: Builder, split: str, a: str, twin: int, variant: int, salt: int) -> None:
    if split == "dev":
        def role_index(role: str, size: int) -> int:
            digest = hashlib.sha256(f"FF-KESTREL-B1-R11|{salt}|{role}".encode("utf-8")).digest()
            return int.from_bytes(digest[:8], "big") % size

        item_pool = DEV_B1_OBJECTS["item"]
        box_pool = DEV_B1_OBJECTS["container"]
        place_pool = DEV_B1_OBJECTS["place"]
        item = item_pool[role_index("item", len(item_pool))]
        box = box_pool[role_index("container", len(box_pool))]
        place = place_pool[role_index("place", len(place_pool))]
    else:
        item = object_for(split, "item", salt)
        box = object_for(split, "container", salt + 2)
        place = object_for(split, "place", salt + 3)
    relation = "inside" if twin == 0 else "beside"
    start = b.sentence_start()
    relation_one_evidence: list[list[tuple[int, int]]]
    relation_two_evidence: list[list[tuple[int, int]]]
    if split == "train":
        outer_start = b.mark()
        passive = "contained by" if relation == "inside" and variant == 1 else relation
        b.add(f"The {item} that was {passive} ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
        outer_end = b.mark()
        b.mention_span(outer_start, outer_end, "e_item", "object", "nominal")
        main_predicate_start = b.mark()
        b.add(" was inside ")
        b.mention(f"the {place}", "e_place", "place", "nominal")
        ev = b.sentence_end(start)
        relation_one_evidence = [[(outer_start, outer_end)]]
        relation_two_evidence = [[(outer_start, outer_end), (main_predicate_start, ev[1])]]
    elif variant == 0:
        outer_start = b.mark()
        b.add(f"The {item}, {relation} ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
        outer_end = b.mark()
        b.mention_span(outer_start, outer_end, "e_item", "object", "nominal")
        b.add(", was ")
        second_predicate_start = b.mark()
        b.mention("itself", "e_item", "object", "pronoun")
        b.add(" inside ")
        b.mention(f"the {place}", "e_place", "place", "nominal")
        ev = b.sentence_end(start)
        relation_one_evidence = [[(outer_start, outer_end)]]
        relation_two_evidence = [[(outer_start, outer_end), (second_predicate_start, ev[1])]]
    else:
        b.mention(f"The {box}", "e_box", "object", "nominal")
        b.add(" contained " if relation == "inside" else " was beside ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        first_clause_end = b.mark()
        b.add(", and ")
        second_clause_start = b.mark()
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" was inside ")
        b.mention(f"the {place}", "e_place", "place", "nominal")
        ev = b.sentence_end(start)
        relation_one_evidence = [[(start, first_clause_end)]]
        relation_two_evidence = [[(second_clause_start, ev[1])]]
    if relation == "inside":
        b.record("relationship", "inside", [("theme", "e_item"), ("location", "e_box")], "directed", relation_one_evidence, temporal_state="past")
    else:
        b.record("relationship", "beside", [("participant_a", "e_item"), ("participant_b", "e_box")], "symmetric", relation_one_evidence, temporal_state="past")
    b.record("relationship", "inside", [("theme", "e_item"), ("location", "e_place")], "directed", relation_two_evidence, temporal_state="past")


def render_b2(b: Builder, split: str, a: str, z: str, twin: int, variant: int, salt: int) -> None:
    alias = alias_for(a)
    item = object_for(split, "item", salt + 1)
    s1 = b.sentence_start()
    antecedent_spans: dict[str, tuple[int, int]] = {}
    if split == "train" and variant == 0:
        a_start = b.mark()
        b.mention(a, "e_a", "person", "proper_name")
        b.add(", ")
        appositive_start = b.mark()
        b.add("a woman also known as ")
        b.mention(alias, "e_a", "person", "alias")
        b.mention_span(appositive_start, b.mark(), "e_a", "person", "nominal")
        antecedent_spans["e_a"] = (a_start, b.mark())
        b.add(", met ")
        z_start = b.mark()
        b.mention(z, "e_b", "person", "proper_name")
        b.add(", ")
        b.mention("a man", "e_b", "person", "nominal")
        antecedent_spans["e_b"] = (z_start, b.mark())
    elif split == "train":
        start = b.mark()
        b.add("The woman " + a)
        b.mention_span(start, b.mark(), "e_a", "person", "proper_name")
        antecedent_spans["e_a"] = (start, b.mark())
        b.add(", also called ")
        b.mention(alias, "e_a", "person", "alias")
        b.add(", met ")
        z_start = b.mark()
        b.add("the man " + z)
        b.mention_span(z_start, b.mark(), "e_b", "person", "proper_name")
        antecedent_spans["e_b"] = (z_start, b.mark())
    elif variant == 0:
        a_start = b.mark()
        b.mention(a, "e_a", "person", "proper_name")
        b.add(", ")
        appositive_start = b.mark()
        b.add("a woman known by the name ")
        b.mention(alias, "e_a", "person", "alias")
        b.mention_span(appositive_start, b.mark(), "e_a", "person", "nominal")
        antecedent_spans["e_a"] = (a_start, b.mark())
        b.add(", met ")
        z_start = b.mark()
        b.mention(z, "e_b", "person", "proper_name")
        b.add(", ")
        b.mention("a man", "e_b", "person", "nominal")
        antecedent_spans["e_b"] = (z_start, b.mark())
    else:
        b.add("It was ")
        a_start = b.mark()
        b.add("the woman ")
        b.add(a)
        b._mention(a_start, b.mark(), "e_a", "person", "proper_name")
        antecedent_spans["e_a"] = (a_start, b.mark())
        b.add(", known as ")
        b.mention(alias, "e_a", "person", "alias")
        b.add(", ")
        b.mention("who", "e_a", "person", "pronoun")
        b.add(" met ")
        z_start = b.mark()
        b.add("the man ")
        b.add(z)
        b._mention(z_start, b.mark(), "e_b", "person", "proper_name")
        antecedent_spans["e_b"] = (z_start, b.mark())
    ev1 = b.sentence_end(s1)
    s2 = b.sentence_start()
    pronoun = ("She" if twin == 0 else "He") if split == "train" else ("she" if twin == 0 else "he")
    target = "e_a" if twin == 0 else "e_b"
    if split == "dev":
        b.add("Later, ")
    b.mention(pronoun, target, "person", "pronoun")
    b.add(" carried ")
    b.mention(f"the {item}", "e_item", "object", "nominal")
    ev2 = b.sentence_end(s2)
    b.record("event", "meet", [("participant", "e_a"), ("participant", "e_b")], "not_applicable", [[ev1]], temporal_state="past")
    b.record("relationship", "carry", [("agent", target), ("theme", "e_item")], "directed", [[antecedent_spans[target], ev2]],
             temporal_state="past", temporal_scope="later" if split == "dev" else None)


def render_b3(b: Builder, split: str, global_root: int, twin: int, variant: int, salt: int) -> None:
    shared = person_name(split, global_root, 0)
    log = object_for(split, "item", salt + 3)
    s1 = b.sentence_start()
    if split == "dev" and variant == 0:
        start = b.mark()
        b.add("The pilot " + shared)
        b.mention_span(start, b.mark(), "e_pilot", "person", "proper_name")
        b.add(" met ")
        start = b.mark()
        b.add("a different person")
        b.mention_span(start, b.mark(), "e_curator", "person", "nominal")
        b.add(", ")
        start = b.mark()
        b.add("a curator " + shared)
        b.mention_span(start, b.mark(), "e_curator", "person", "proper_name")
    elif split == "dev":
        start = b.mark()
        b.add("The curator " + shared)
        b.mention_span(start, b.mark(), "e_curator", "person", "proper_name")
        b.add(" and ")
        start = b.mark()
        b.add("the pilot " + shared + ", a different person")
        split_at = b.mark() - len(", a different person")
        b._mention(start, split_at, "e_pilot", "person", "proper_name")
        b._mention(split_at + len(", "), b.mark(), "e_pilot", "person", "nominal")
        b.add(", met")
    elif variant == 0:
        start = b.mark()
        b.add("The pilot " + shared)
        pilot = b.mention_span(start, b.mark(), "e_pilot", "person", "proper_name")
        b.add(" met ")
        start = b.mark()
        b.add("the curator " + shared)
        curator = b.mention_span(start, b.mark(), "e_curator", "person", "proper_name")
    else:
        start = b.mark()
        b.add("The curator " + shared)
        curator = b.mention_span(start, b.mark(), "e_curator", "person", "proper_name")
        b.add(" spoke with ")
        start = b.mark()
        b.add("the pilot " + shared)
        pilot_end = b.mark()
        pilot = b.mention_span(start, pilot_end, "e_pilot", "person", "proper_name")
        b.add(", a different person")
        b._mention(pilot_end + 2, b.mark(), "e_pilot", "person", "nominal")
    if split == "train":
        b.add("; ")
        b.mention("the record", "e_record", "object", "nominal")
        b.add(" says the two roles belong to different people with the same name")
    ev1 = b.sentence_end(s1)
    s2 = b.sentence_start()
    b.add("Later, ")
    b.mention("the note", "e_note", "object", "nominal")
    b.add(" says ")
    if twin == 0:
        unresolved_start = b.mark()
        b.add(f"the namesake {shared}")
        unresolved_end = b.mark()
        b._mention(unresolved_start, unresolved_end, None, "person", "unresolved",
                   ("e_curator", "e_pilot"),
                   "The text explicitly leaves which same-named person signed unresolved.")
        b.add(" signed ")
        b.mention(f"the {log}", "e_log", "object", "nominal")
        b.add(", but does not identify whether ")
        b.mention("this", None, "person", "pronoun", ("e_curator", "e_pilot"),
                  "The text explicitly leaves this signer unresolved between the pilot and curator.")
        b.add(" was ")
        b.mention("the pilot", "e_pilot", "person", "nominal")
        b.add(" or ")
        b.mention("curator", "e_curator", "person", "nominal")
        ev2 = b.sentence_end(s2)
        b.record("event", "sign", [("agent", None), ("theme", "e_log")], "not_applicable", [[ev1, ev2]],
                 source_kind="reported", speaker="e_note", speaker_status="resolved",
                 temporal_state="past", temporal_scope="later",
                 unresolved_participant_candidates={"agent": ("e_curator", "e_pilot")})
    else:
        start = b.mark()
        b.add("the pilot " + shared)
        signer = b.mention_span(start, b.mark(), "e_pilot", "person", "proper_name")
        b.add(" signed ")
        b.mention(f"the {log}", "e_log", "object", "nominal")
        ev2 = b.sentence_end(s2)
        b.record("event", "sign", [("agent", "e_pilot"), ("theme", "e_log")], "not_applicable", [[ev2]],
                 source_kind="reported", speaker="e_note", speaker_status="resolved", temporal_state="past", temporal_scope="later")
    b.record("event", "meet", [("participant", "e_pilot"), ("participant", "e_curator")], "not_applicable", [[ev1]], temporal_state="past")


def render_b4(b: Builder, split: str, a: str, z: str, twin: int, variant: int) -> None:
    agent, patient = ("e_a", "e_b") if twin == 0 else ("e_b", "e_a")
    names = {"e_a": a, "e_b": z}
    verb = "shielded" if split == "train" else "defended"
    passive_verb = "shielded" if split == "train" else "defended"
    start = b.sentence_start()
    if variant == 0:
        b.mention(names[agent], agent, "person", "proper_name")
        b.add(f" {verb} ")
        b.mention(names[patient], patient, "person", "proper_name")
    else:
        b.mention(names[patient], patient, "person", "proper_name")
        b.add(f" was {passive_verb} by ")
        b.mention(names[agent], agent, "person", "proper_name")
    ev = b.sentence_end(start)
    b.record("relationship", "protect", [("agent", agent), ("patient", patient)], "directed", [[ev]], temporal_state="past")


def render_b5(b: Builder, split: str, a: str, z: str, twin: int, variant: int, salt: int) -> None:
    item = object_for(split, "item", salt + 2)
    place = object_for(split, "place", salt + 4)
    s1 = b.sentence_start()
    b.mention(a, "e_a", "person", "proper_name")
    b.add(" and ")
    b.mention(z, "e_b", "person", "proper_name")
    b.add(" are colleagues" if split == "train" else " work as colleagues")
    ev1 = b.sentence_end(s1)
    s2 = b.sentence_start()
    b.mention(a, "e_a", "person", "proper_name")
    b.add(" and ")
    b.mention(z, "e_b", "person", "proper_name")
    b.add(" write to each other" if split == "train" else " exchange letters in both directions")
    ev2 = b.sentence_end(s2)
    giver, receiver = ("e_a", "e_b") if twin == 0 else ("e_b", "e_a")
    s3 = b.sentence_start()
    if split == "train" and variant == 0:
        b.mention(a if giver == "e_a" else z, giver, "person", "proper_name")
        b.add(" handed ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" to ")
        b.mention(z if receiver == "e_b" else a, receiver, "person", "proper_name")
        b.add(" at ")
        b.mention(f"the {place}", "e_place", "place", "nominal")
    elif split == "train":
        b.mention(f"The {item}", "e_item", "object", "nominal")
        b.add(" was handed to ")
        b.mention(z if receiver == "e_b" else a, receiver, "person", "proper_name")
        b.add(" by ")
        b.mention(a if giver == "e_a" else z, giver, "person", "proper_name")
        b.add(" at ")
        b.mention(f"the {place}", "e_place", "place", "nominal")
    elif variant == 0:
        b.mention(a if giver == "e_a" else z, giver, "person", "proper_name")
        b.add(" passed ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" to ")
        b.mention(z if receiver == "e_b" else a, receiver, "person", "proper_name")
        b.add(" at ")
        b.mention(f"the {place}", "e_place", "place", "nominal")
    else:
        b.mention(z if receiver == "e_b" else a, receiver, "person", "proper_name")
        b.add(" received ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" from ")
        b.mention(a if giver == "e_a" else z, giver, "person", "proper_name")
        b.add(" at ")
        b.mention(f"the {place}", "e_place", "place", "nominal")
    ev3 = b.sentence_end(s3)
    b.record("relationship", "colleague_of", [("participant", "e_a"), ("participant", "e_b")], "symmetric", [[ev1]], temporal_state="current")
    b.record("relationship", "communicate", [("participant_a", "e_a"), ("participant_b", "e_b")], "reciprocal", [[ev2]], temporal_state="current")
    b.record("event", "handover", [("agent", giver), ("theme", "e_item"), ("recipient", receiver), ("location", "e_place")], "not_applicable", [[ev3]], temporal_state="past")


def render_b6(b: Builder, split: str, a: str, z: str, twin: int, variant: int, root_index: int, salt: int) -> None:
    mode = root_index % 4
    item = object_for(split, "item", salt + 5)
    verb = "send" if split == "train" else "dispatch"
    past = "sent" if split == "train" else "dispatched"
    report = "dispatch report" if split == "train" else "delivery report"
    start = b.sentence_start()
    if mode == 0:
        if variant == 0:
            b.mention(a, "e_a", "person", "proper_name")
            b.add(" did " + ("not " if twin else "") + verb + " ")
            b.mention(f"the {item}", "e_item", "object", "nominal")
            b.add(" to ")
            b.mention(z, "e_b", "person", "proper_name")
        else:
            b.mention(f"The {item}", "e_item", "object", "nominal")
            b.add(" was " + ("not " if twin else "") + past + " to ")
            b.mention(z, "e_b", "person", "proper_name")
            b.add(" by ")
            b.mention(a, "e_a", "person", "proper_name")
        polarity, modality = ("negated" if twin else "affirmed"), "asserted"
        ev = b.sentence_end(start)
        b.record("event", "send", [("agent", "e_a"), ("theme", "e_item"), ("recipient", "e_b")], "not_applicable", [[ev]],
                 polarity=polarity, modality=modality, temporal_state="past")
        return
    if mode == 1:
        if twin:
            b.add("It is possible that ")
        if variant == 0:
            b.mention(a, "e_a", "person", "proper_name")
            b.add((" will not " + verb + " ") if twin else (" may " + verb + " "))
            b.mention(f"the {item}", "e_item", "object", "nominal")
            b.add(" to ")
            b.mention(z, "e_b", "person", "proper_name")
            b.add(" later")
        else:
            b.mention(f"the {item}" if twin else f"The {item}", "e_item", "object", "nominal")
            b.add((" will not be " + past + " to ") if twin else (" may be " + past + " to "))
            b.mention(z, "e_b", "person", "proper_name")
            b.add(" by ")
            b.mention(a, "e_a", "person", "proper_name")
            b.add(" later")
        polarity, modality = ("negated" if twin else "affirmed"), "possible"
        ev = b.sentence_end(start)
        b.record("event", "send", [("agent", "e_a"), ("theme", "e_item"), ("recipient", "e_b")], "not_applicable", [[ev]],
                 polarity=polarity, modality=modality, temporal_state="future", temporal_scope="later")
        return
    if mode == 2:
        b.add("If conditions permit, ")
        if variant == 0:
            b.mention(a, "e_a", "person", "proper_name")
            b.add(" would " + ("not " if twin else "") + verb + " ")
            b.mention(f"the {item}", "e_item", "object", "nominal")
            b.add(" to ")
            b.mention(z, "e_b", "person", "proper_name")
        else:
            b.mention(f"The {item}", "e_item", "object", "nominal")
            b.add(" would " + ("not " if twin else "") + "be " + past + " to ")
            b.mention(z, "e_b", "person", "proper_name")
            b.add(" by ")
            b.mention(a, "e_a", "person", "proper_name")
        polarity, modality = ("negated" if twin else "affirmed"), "hypothetical"
        ev = b.sentence_end(start)
        b.record("event", "send", [("agent", "e_a"), ("theme", "e_item"), ("recipient", "e_b")], "not_applicable", [[ev]],
                 polarity=polarity, modality=modality, temporal_state="future")
        return
    b.mention(f"The {report}", "e_report", "object", "nominal")
    b.add(" ")
    if twin == 0:
        b.add("confirms that ")
        if variant == 0:
            b.mention(a, "e_a", "person", "proper_name")
            b.add(" " + past + " ")
            b.mention(f"the {item}", "e_item", "object", "nominal")
            b.add(" to ")
            b.mention(z, "e_b", "person", "proper_name")
        else:
            b.mention(f"The {item}", "e_item", "object", "nominal")
            b.add(" was " + past + " to ")
            b.mention(z, "e_b", "person", "proper_name")
            b.add(" by ")
            b.mention(a, "e_a", "person", "proper_name")
        polarity, modality = "affirmed", "asserted"
    else:
        b.add("does not establish whether ")
        b.mention(a, "e_a", "person", "proper_name")
        b.add(" " + past + " ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" to ")
        b.mention(z, "e_b", "person", "proper_name")
        polarity, modality = "unknown", "uncertain"
    ev = b.sentence_end(start)
    b.record("event", "send", [("agent", "e_a"), ("theme", "e_item"), ("recipient", "e_b")], "not_applicable", [[ev]],
             polarity=polarity, modality=modality, source_kind="reported", speaker="e_report",
             speaker_status="resolved", temporal_state="past")


def render_b7(b: Builder, split: str, a: str, z: str, twin: int, variant: int, salt: int) -> None:
    device = object_for(split, "device", salt + 1)
    old_active = twin == 1
    new_active = twin == 0
    old_source = "e_reporter_a" if split == "dev" else "e_bulletin_a"
    new_source = "e_bulletin_b" if split == "dev" else "e_reporter_b"
    supersession_cue: tuple[int, int] | None = None
    if split == "dev" and variant == 0:
        s1 = b.sentence_start()
        b.add("In ")
        b.mention("the earlier bulletin", "e_bulletin_a", "object", "nominal")
        b.add(", ")
        b.mention(a, "e_reporter_a", "person", "proper_name")
        b.add(" described ")
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" as " + ("active" if old_active else "inactive"))
        ev1 = b.sentence_end(s1)
        s2 = b.sentence_start()
        bulletin_start = b.mark()
        b.add("A later bulletin from ")
        b.mention(z, "e_reporter_b", "person", "proper_name")
        b.mention_span(bulletin_start, b.mark(), "e_bulletin_b", "object", "nominal")
        b.add(" explicitly replaces that status: ")
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" is " + ("active" if new_active else "inactive"))
        ev2 = b.sentence_end(s2)
    elif split == "dev":
        s1 = b.sentence_start()
        bulletin_start = b.mark()
        b.add("The current bulletin from ")
        b.mention(z, "e_reporter_b", "person", "proper_name")
        b.mention_span(bulletin_start, b.mark(), "e_bulletin_b", "object", "nominal")
        b.add(" replaces the earlier status; ")
        supersession_cue = (s1, b.char_pos - len("; "))
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" is " + ("active" if new_active else "inactive"))
        ev2 = b.sentence_end(s1)
        s2 = b.sentence_start()
        b.add("In ")
        b.mention("the prior bulletin", "e_bulletin_a", "object", "nominal")
        b.add(", ")
        b.mention(a, "e_reporter_a", "person", "proper_name")
        b.add(" had described ")
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" as " + ("active" if old_active else "inactive"))
        ev1 = b.sentence_end(s2)
    elif variant == 0:
        s1 = b.sentence_start()
        b.add("Earlier, ")
        bulletin_start = b.mark()
        b.mention(a, "e_reporter_a", "person", "proper_name")
        b.add("'s ")
        b.mention("bulletin", "e_bulletin_a", "object", "nominal")
        b.mention_span(bulletin_start, b.mark(), "e_bulletin_a", "object", "nominal")
        b.add(" said ")
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" was " + ("active" if old_active else "inactive"))
        ev1 = b.sentence_end(s1)
        s2 = b.sentence_start()
        b.add("Later, ")
        b.mention(z, "e_reporter_b", "person", "proper_name")
        b.add(" corrected it: ")
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" is " + ("active" if new_active else "inactive"))
        ev2 = b.sentence_end(s2)
    else:
        s1 = b.sentence_start()
        b.mention(z, "e_reporter_b", "person", "proper_name")
        b.add(" issued ")
        b.mention("a correction", "e_correction", "event", "nominal")
        b.add(" to ")
        bulletin_start = b.mark()
        b.mention(a, "e_reporter_a", "person", "proper_name")
        b.add("'s earlier bulletin")
        b.mention_span(bulletin_start, b.mark(), "e_bulletin_a", "object", "nominal")
        b.add("; ")
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" is " + ("active" if new_active else "inactive"))
        ev2 = b.sentence_end(s1)
        s2 = b.sentence_start()
        b.mention("The earlier bulletin", "e_bulletin_a", "object", "nominal")
        b.add(" had called ")
        b.mention(f"the {device}", "e_device", "object", "nominal")
        b.add(" " + ("active" if old_active else "inactive"))
        ev1 = b.sentence_end(s2)
    old_claim_evidence = [[ev1, supersession_cue]] if supersession_cue is not None else [[ev1, ev2]]
    b.record("state_claim", "operational", [("entity", "e_device")], "not_applicable", old_claim_evidence,
             polarity="affirmed" if old_active else "negated", source_kind="reported", speaker=old_source,
             speaker_status="resolved", temporal_state="superseded", temporal_scope="earlier")
    b.record("state_claim", "operational", [("entity", "e_device")], "not_applicable", [[ev2]],
             polarity="affirmed" if new_active else "negated", source_kind="reported", speaker=new_source,
             speaker_status="resolved", temporal_state="current", temporal_scope="later")


def render_b8(b: Builder, split: str, a: str, z: str, twin: int, variant: int, salt: int) -> None:
    alias = alias_for(a)
    item = object_for(split, "item", salt + 4)
    box = object_for(split, "container", salt + 1)
    s1 = b.sentence_start()
    if split == "train":
        b.mention(a, "e_a", "person", "proper_name")
        b.add(", also known as ")
        b.mention(alias, "e_a", "person", "alias")
        b.add(', said, "')
        b.mention("I", "e_a", "person", "pronoun")
        b.add(" did " + ("not " if twin else "") + "place ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" in ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
        b.add('"')
        first_source = "quoted"
    elif variant == 0:
        b.mention(a, "e_a", "person", "proper_name")
        b.add(", also known as ")
        b.mention(alias, "e_a", "person", "alias")
        b.add(", said that ")
        b.mention(a, "e_a", "person", "proper_name")
        b.add(" did " + ("not " if twin else "") + "place ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" in ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
        first_source = "reported"
    else:
        b.add("According to ")
        b.mention(a, "e_a", "person", "proper_name")
        b.add(" (also known as ")
        b.mention(alias, "e_a", "person", "alias")
        b.add("), ")
        b.mention(a, "e_a", "person", "proper_name")
        b.add(" did " + ("not " if twin else "") + "place ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" in ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
        first_source = "reported"
    ev1 = b.sentence_end(s1)
    s2 = b.sentence_start()
    if split == "train" and variant == 0:
        b.mention(z, "e_b", "person", "proper_name")
        b.add(" reported that ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" might be inside ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
    elif split == "train":
        b.add("According to ")
        b.mention(z, "e_b", "person", "proper_name")
        b.add(", it is possible that ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" is in ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
    elif variant == 0:
        b.mention(z, "e_b", "person", "proper_name")
        b.add(" reported that ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" may be inside ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
    else:
        b.add("According to ")
        b.mention(z, "e_b", "person", "proper_name")
        b.add(", the possible location of ")
        b.mention(f"the {item}", "e_item", "object", "nominal")
        b.add(" is inside ")
        b.mention(f"the {box}", "e_box", "object", "nominal")
    ev2 = b.sentence_end(s2)
    b.record("relationship", "place_in", [("agent", "e_a"), ("theme", "e_item"), ("location", "e_box")],
             "directed", [[ev1]], polarity="negated" if twin else "affirmed", source_kind=first_source,
             speaker="e_a", speaker_status="resolved", temporal_state="past")
    b.record("relationship", "inside", [("theme", "e_item"), ("location", "e_box")],
             "directed", [[ev2]], modality="possible", source_kind="reported",
             speaker="e_b", speaker_status="resolved", temporal_state="current")


RENDERERS = {"B1": render_b1, "B2": render_b2, "B3": render_b3, "B4": render_b4,
             "B5": render_b5, "B6": render_b6, "B7": render_b7, "B8": render_b8}


def render_document(split: str, family: str, family_index: int, root_index: int,
                    sibling: int, variant: int) -> tuple[str, dict[str, Any], str]:
    roots_per_family = ROOTS[split]
    global_root = family_index * roots_per_family + root_index
    name_root = global_root + (DEV_NAME_ROOT_OFFSET if split == "dev" else 0)
    seed = SEEDS[split] + family_index * 1_000_003 + root_index * 97
    salt = int(hashlib.sha256(str(seed).encode()).hexdigest()[:8], 16)
    a, z = person_name(split, name_root, 0), person_name(split, name_root, 1)
    builder = Builder()
    renderer = RENDERERS[family]
    if family == "B1":
        renderer(builder, split, a, sibling, variant, salt)
    elif family == "B2":
        renderer(builder, split, a, z, sibling, variant, salt)
    elif family == "B3":
        renderer(builder, split, name_root, sibling, variant, salt)
    elif family == "B4":
        renderer(builder, split, a, z, sibling, variant)
    elif family == "B5":
        renderer(builder, split, a, z, sibling, variant, salt)
    elif family == "B6":
        renderer(builder, split, a, z, sibling, variant, root_index, salt)
    elif family == "B7":
        renderer(builder, split, a, z, sibling, variant, salt)
    else:
        renderer(builder, split, a, z, sibling, variant, salt)
    opaque = f"{RELEASE_ID}|{split}|{family}|{root_index}|{sibling}|{variant}|{SEEDS[split]}"
    document_id = hashlib.sha256(opaque.encode()).hexdigest()[:20]
    text, annotation = builder.finish(document_id)
    return text, annotation, TEMPLATES[family][split][variant]


def canonical_json_line(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
