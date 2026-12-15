import hashlib
import json
import pathlib
import re
from collections import Counter


BASE = pathlib.Path(r"experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01")
POLICY = BASE / "ANNOTATION_POLICY_v06.md"
SCHEMA = BASE / "SEMANTIC_OUTPUT_SCHEMA_v04.json"
INPUT = BASE / "validation/blind-key-local/R2_FRESH_BLIND_INPUT_ONLY_R6.jsonl"
OUTPUT = BASE / "validation/blind-key-local/R2_FRESH_BLIND_ANNOTATIONS_R6.jsonl"
RECEIPT = BASE / "validation/blind-key-local/R6_ANNOTATION_COMMIT_RECEIPT.json"
POLICY_BYTES = POLICY.read_bytes()
SCHEMA_BYTES = SCHEMA.read_bytes()
SCHEMA_OBJ = json.loads(SCHEMA_BYTES.decode("utf-8"))
INPUT_BYTES = INPUT.read_bytes()
ROWS = [json.loads(line) for line in INPUT_BYTES.decode("utf-8").splitlines() if line]
assert len(ROWS) == 256 and len({row["document_id"] for row in ROWS}) == 256

PERSON = re.compile(r"\b[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+\b")
ALIAS = re.compile(r"\b[A-Z]\. [A-Z][a-z]+\b")
OBJECT_WORDS = (
    "silver compass|velvet chart|green ledger|iron seal|wool packet|ceramic badge|"
    "clay jar|canvas trunk|oak cupboard|map chest|metal drawer|reed basket|square|"
    "boathouse|depot|orchard|footbridge|reading room|marker pole|warning bell|"
    "signal mast|wind gauge"
)
OBJECT_NP = re.compile(r"\b(?:the|The) (?:" + OBJECT_WORDS + r")\b")
PLACES = {"square", "boathouse", "depot", "orchard", "footbridge", "reading room"}


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def category(text):
    if text.startswith(("The current bulletin", "In the earlier bulletin")):
        return "correction"
    if "work as colleagues." in text:
        return "pack"
    if " defended " in text:
        return "protect"
    if "dispatch" in text or "dispatched" in text:
        return "send"
    if "place " in text and ("According to " in text or " said that " in text):
        return "place"
    if "signed the " in text:
        return "sign"
    if "met " in text and ("known as " in text or "known by the name" in text):
        return "dawes"
    if any(marker in text for marker in ("contained the ", ", inside the ", ", beside the ", " was beside ")):
        return "spatial"
    return "OTHER"


EXPECTED = {
    "correction": 32, "pack": 32, "protect": 32, "send": 32,
    "place": 32, "sign": 32, "dawes": 32, "spatial": 32,
}
assert Counter(category(row["text"]) for row in ROWS) == Counter(EXPECTED)


class Annotation:
    def __init__(self, row):
        self.doc_id = row["document_id"]
        self.text = row["text"]
        self.utf8 = self.text.encode("utf-8")
        self.mentions, self.clusters, self.cluster_keys = [], [], {}
        self.records, self.unresolved = [], []

    def span(self, start, end):
        assert 0 <= start < end <= len(self.text), (self.doc_id, start, end)
        return {"start_byte": len(self.text[:start].encode("utf-8")),
                "end_byte": len(self.text[:end].encode("utf-8")), "text": self.text[start:end]}

    def cluster(self, key, entity_type):
        if key in self.cluster_keys:
            cid, old_type = self.cluster_keys[key]
            assert old_type == entity_type, (self.doc_id, key, old_type, entity_type)
            return cid
        cid = f"{self.doc_id}.c{len(self.clusters):03d}"
        self.cluster_keys[key] = (cid, entity_type)
        self.clusters.append({"entity_cluster_id": cid, "entity_type": entity_type, "mention_ids": []})
        return cid

    def mention(self, start, end, key, entity_type, kind="proper_name", resolved=True, candidates=None):
        mid = f"{self.doc_id}.m{len(self.mentions):03d}"
        cid = self.cluster(key, entity_type) if resolved else None
        self.mentions.append({"mention_id": mid, "span": self.span(start, end), "mention_kind": kind,
            "entity_type": entity_type, "identity_status": "resolved" if resolved else "unresolved",
            "entity_cluster_id": cid})
        if resolved:
            next(cluster for cluster in self.clusters if cluster["entity_cluster_id"] == cid)["mention_ids"].append(mid)
        else:
            self.unresolved.append({"mention_id": mid, "candidate_cluster_ids": list(candidates or []),
                "reason": "Text explicitly leaves this referent unresolved among the listed candidates.", "abstain": True})
        return cid, mid

    def mention_group(self, match, group, key, entity_type, kind="proper_name"):
        start, end = match.span(group)
        return self.mention(start, end, key, entity_type, kind)[0]

    def attribution(self, cluster_id=None, source_kind="narrator"):
        return {"source_kind": source_kind, "attribution_entity_cluster_id": cluster_id,
            "attribution_entity_resolution": "resolved" if cluster_id else "not_applicable",
            "candidate_attribution_entity_cluster_ids": []}

    def participant(self, role, cluster_id, candidates=None):
        return {"role": role, "entity_cluster_id": cluster_id,
            "resolution_status": "resolved" if cluster_id else "unresolved",
            "candidate_cluster_ids": [] if cluster_id else list(candidates or [])}

    def record(self, kind, predicate, participants, direction, polarity, modality, attribution,
               time, scope, evidence, event=False):
        i = len(self.records)
        self.records.append({"record_id": f"{self.doc_id}.r{i:03d}",
            "event_id": f"{self.doc_id}.e{i:03d}" if event else None, "record_kind": kind,
            "predicate": predicate, "participants": participants, "directionality": direction,
            "polarity": polarity, "modality": modality, "attribution": attribution,
            "temporal_state": time, "temporal_scope": scope,
            "evidence_alternatives": [[self.span(x, y) for x, y in evidence]]})

    def output(self):
        for cluster in self.clusters:
            cluster["mention_ids"].sort(key=lambda mid: next(
                mention["span"]["start_byte"] for mention in self.mentions if mention["mention_id"] == mid))
        self.mentions.sort(key=lambda mention: mention["span"]["start_byte"])
        return {"schema_version": "ff-kestrel-00n.semantic-output.v4", "document_id": self.doc_id,
            "document_utf8_bytes": len(self.utf8), "annotation_completeness": "complete_within_ontology",
            "coverage_notes": [], "mentions": self.mentions, "entity_clusters": self.clusters,
            "unresolved_references": self.unresolved, "semantic_records": self.records}


def annotate_correction(a):
    text = a.text
    if text.startswith("The current bulletin"):
        pattern = (r"^(?P<doc>The current bulletin) from (?P<ns>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) replaces the earlier status; "
            r"(?P<no>the [a-z ]+?) is (?P<nv>active|inactive)\. In (?P<od>the prior bulletin), "
            r"(?P<os>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) had described (?P<oo>the [a-z ]+?) as (?P<ov>active|inactive)\.$")
        match = re.match(pattern, text); assert match, (a.doc_id, "current correction parse")
        new_doc = a.mention_group(match, "doc", "doc_new", "object", "nominal")
        a.mention_group(match, "ns", "source_new", "person")
        new_ent = a.mention_group(match, "no", "state", "object", "nominal")
        a.mention_group(match, "od", "doc_old", "object", "nominal")
        old_src = a.mention_group(match, "os", "source_old", "person")
        old_ent = a.mention_group(match, "oo", "state", "object", "nominal")
        first_end = text.index(". "); second_start = first_end + 2
        a.record("state_claim", "operational", [a.participant("entity", new_ent)], "not_applicable",
            "affirmed" if match["nv"] == "active" else "negated", "asserted", a.attribution(new_doc, "reported"),
            "current", "later", [(0, first_end)])
        a.record("state_claim", "operational", [a.participant("entity", old_ent)], "not_applicable",
            "affirmed" if match["ov"] == "active" else "negated", "asserted", a.attribution(old_src, "reported"),
            "superseded", "earlier", [(0, text.index(";")), (second_start, len(text)-1)])
    else:
        pattern = (r"^In (?P<od>the earlier bulletin), (?P<os>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) described "
            r"(?P<oo>the [a-z ]+?) as (?P<ov>active|inactive)\. (?P<nd>A later bulletin) from "
            r"(?P<ns>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) explicitly replaces that status: "
            r"(?P<no>the [a-z ]+?) is (?P<nv>active|inactive)\.$")
        match = re.match(pattern, text); assert match, (a.doc_id, "later correction parse")
        a.mention_group(match, "od", "doc_old", "object", "nominal")
        old_src = a.mention_group(match, "os", "source_old", "person")
        old_ent = a.mention_group(match, "oo", "state", "object", "nominal")
        new_doc = a.mention_group(match, "nd", "doc_new", "object", "nominal")
        a.mention_group(match, "ns", "source_new", "person")
        new_ent = a.mention_group(match, "no", "state", "object", "nominal")
        first_end = text.index(". "); second_start = first_end + 2
        a.record("state_claim", "operational", [a.participant("entity", old_ent)], "not_applicable",
            "affirmed" if match["ov"] == "active" else "negated", "asserted", a.attribution(old_src, "reported"),
            "superseded", "earlier", [(0, first_end), (second_start, len(text)-1)])
        a.record("state_claim", "operational", [a.participant("entity", new_ent)], "not_applicable",
            "affirmed" if match["nv"] == "active" else "negated", "asserted", a.attribution(new_doc, "reported"),
            "current", "later", [(second_start, len(text)-1)])


def annotate_pack(a):
    text = a.text
    pattern = (r"^(?P<a1>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) and (?P<b1>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) work as colleagues\. "
        r"(?P<a2>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) and (?P<b2>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) exchange letters in both directions\. (?P<c>.+)\.$")
    match = re.match(pattern, text); assert match, (a.doc_id, "colleague pack parse")
    p1 = a.mention_group(match, "a1", "p1", "person"); p2 = a.mention_group(match, "b1", "p2", "person")
    p1b = a.mention_group(match, "a2", "p1", "person"); p2b = a.mention_group(match, "b2", "p2", "person")
    first_end = text.index(". "); second_start = first_end+2; second_end = text.index(". ", second_start); third_start = second_end+2
    a.record("relationship", "colleague_of", [a.participant("participant_a", p1), a.participant("participant_b", p2)],
        "symmetric", "affirmed", "asserted", a.attribution(), "current", None, [(0, first_end)])
    a.record("relationship", "communicate", [a.participant("participant_a", p1b), a.participant("participant_b", p2b)],
        "reciprocal", "affirmed", "asserted", a.attribution(), "current", None, [(second_start, second_end)])
    clause = match["c"]; offset = match.start("c")
    handover = re.match(r"(?P<ag>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) passed (?P<th>the [a-z ]+?) to (?P<re>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) at (?P<lo>the [a-z ]+)", clause)
    if handover:
        agent_key = "p1" if handover["ag"] == match["a1"] else "p2"; recipient_key = "p1" if handover["re"] == match["a1"] else "p2"
    else:
        handover = re.match(r"(?P<re>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) received (?P<th>the [a-z ]+?) from (?P<ag>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) at (?P<lo>the [a-z ]+)", clause)
        assert handover, (a.doc_id, "handover parse")
        agent_key = "p1" if handover["ag"] == match["a1"] else "p2"; recipient_key = "p1" if handover["re"] == match["a1"] else "p2"
    agent = a.mention(offset+handover.start("ag"), offset+handover.end("ag"), agent_key, "person")[0]
    recipient = a.mention(offset+handover.start("re"), offset+handover.end("re"), recipient_key, "person")[0]
    theme = a.mention(offset+handover.start("th"), offset+handover.end("th"), "entity:"+handover["th"][4:], "object", "nominal")[0]
    location = a.mention(offset+handover.start("lo"), offset+handover.end("lo"), "entity:"+handover["lo"][4:], "place", "nominal")[0]
    a.record("event", "handover", [a.participant("agent", agent), a.participant("theme", theme),
        a.participant("recipient", recipient), a.participant("location", location)], "not_applicable", "affirmed", "asserted",
        a.attribution(), "past", None, [(third_start, len(text)-1)], True)


def annotate_protect(a):
    text = a.text
    pattern = r"^(?:(?P<pa>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) was defended by (?P<ag>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+)|(?P<ag2>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) defended (?P<pa2>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+))\.$"
    match = re.match(pattern, text); assert match, (a.doc_id, "protect parse")
    agent_text = match["ag"] or match["ag2"]; patient_text = match["pa"] or match["pa2"]
    agent = a.mention(text.index(agent_text), text.index(agent_text)+len(agent_text), "agent", "person")[0]
    patient = a.mention(text.index(patient_text), text.index(patient_text)+len(patient_text), "patient", "person")[0]
    a.record("relationship", "protect", [a.participant("agent", agent), a.participant("patient", patient)],
        "directed", "affirmed", "asserted", a.attribution(), "past", None, [(0, len(text)-1)])


def annotate_spatial(a):
    text = a.text
    match = re.match(r"^(?P<th>[Tt]he [a-z ]+?), (?P<rel>beside|inside) (?P<co>the [a-z ]+?), was itself inside (?P<pl>the [a-z ]+)\.$", text)
    if match:
        theme_key = "entity:"+match["th"].lower().replace("the ", "")
        theme = a.mention_group(match, "th", theme_key, "object", "nominal")
        container_type = "place" if match["co"][4:] in PLACES else "object"
        container = a.mention_group(match, "co", "entity:"+match["co"][4:], container_type, "nominal")
        i = text.index("itself"); a.mention(i, i+6, theme_key, "object", "pronoun")
        place = a.mention_group(match, "pl", "entity:"+match["pl"][4:], "place", "nominal")
        evidence = [match.span("th"), (match.start("rel"), match.end("co"))]
        if match["rel"] == "beside":
            a.record("relationship", "beside", [a.participant("participant_a", theme), a.participant("participant_b", container)],
                "symmetric", "affirmed", "asserted", a.attribution(), "past", None, evidence)
        else:
            a.record("relationship", "inside", [a.participant("theme", theme), a.participant("location", container)],
                "directed", "affirmed", "asserted", a.attribution(), "past", None, evidence)
        i = text.index("itself inside")
        a.record("relationship", "inside", [a.participant("theme", theme), a.participant("location", place)],
            "directed", "affirmed", "asserted", a.attribution(), "past", None, [match.span("th"), (i, len(text)-1)])
        return
    match = re.match(r"^(?P<co>[Tt]he [a-z ]+?) contained (?P<th>the [a-z ]+?), and (?P<th2>the [a-z ]+?) was inside (?P<pl>the [a-z ]+)\.$", text)
    if match:
        container = a.mention_group(match, "co", "entity:"+match["co"][4:], "object", "nominal")
        theme = a.mention_group(match, "th", "entity:"+match["th"][4:], "object", "nominal")
        theme2 = a.mention_group(match, "th2", "entity:"+match["th"][4:], "object", "nominal")
        place = a.mention_group(match, "pl", "entity:"+match["pl"][4:], "place", "nominal"); i = text.index(", and ")
        a.record("relationship", "inside", [a.participant("theme", theme), a.participant("location", container)],
            "directed", "affirmed", "asserted", a.attribution(), "past", None, [(0, i)])
        a.record("relationship", "inside", [a.participant("theme", theme2), a.participant("location", place)],
            "directed", "affirmed", "asserted", a.attribution(), "past", None, [(i+6, len(text)-1)]); return
    match = re.match(r"^(?P<x>[Tt]he [a-z ]+?) was beside (?P<y>the [a-z ]+?), and (?P<y2>the [a-z ]+?) was inside (?P<z>the [a-z ]+)\.$", text)
    assert match, (a.doc_id, "spatial parse")
    left = a.mention_group(match, "x", "entity:"+match["x"][4:], "object", "nominal")
    right = a.mention_group(match, "y", "entity:"+match["y"][4:], "object", "nominal")
    right2 = a.mention_group(match, "y2", "entity:"+match["y"][4:], "object", "nominal")
    place_type = "place" if match["z"][4:] in PLACES else "object"
    place = a.mention_group(match, "z", "entity:"+match["z"][4:], place_type, "nominal"); i = text.index(", and ")
    a.record("relationship", "beside", [a.participant("participant_a", left), a.participant("participant_b", right)],
        "symmetric", "affirmed", "asserted", a.attribution(), "past", None, [(0, i)])
    a.record("relationship", "inside", [a.participant("theme", right2), a.participant("location", place)],
        "directed", "affirmed", "asserted", a.attribution(), "past", None, [(i+6, len(text)-1)])


def annotate_place(a):
    text = a.text
    boundary = re.search(r"\. (?=(?:According to |[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+ reported))", text)
    assert boundary, (a.doc_id, "place sentence boundary")
    first = (0, boundary.start())
    # The boundary consumes both the period and one separator space; end() is the next sentence start.
    second = (boundary.end(), len(text)-1)
    first_people = list(PERSON.finditer(text[first[0]:first[1]]))
    assert len(first_people) >= 2, (a.doc_id, "first placement mentions", len(first_people))
    source = a.mention(first_people[0].start(), first_people[0].end(), "speaker1", "person")[0]
    alias = ALIAS.search(text[:first[1]]); assert alias, (a.doc_id, "placement alias")
    a.mention(alias.start(), alias.end(), "speaker1", "person", "alias")
    agent = a.mention(first_people[1].start(), first_people[1].end(), "speaker1", "person")[0]
    second_people = list(PERSON.finditer(text[second[0]:second[1]]))
    assert second_people, (a.doc_id, "second placement source", text[second[0]:second[1]])
    source2 = a.mention(second[0]+second_people[0].start(), second[0]+second_people[0].end(), "speaker2", "person")[0]
    objects = list(OBJECT_NP.finditer(text))
    assert len(objects) == 4, (a.doc_id, "placement spans", [obj.group() for obj in objects])
    ids = []
    for obj in objects:
        value = obj.group().lower().replace("the ", "")
        ids.append(a.mention(obj.start(), obj.end(), "entity:"+value, "place" if value in PLACES else "object", "nominal")[0])
    negative = "did not place" in text[first[0]:first[1]]
    a.record("relationship", "place_in", [a.participant("agent", agent), a.participant("theme", ids[0]), a.participant("location", ids[1])],
        "directed", "negated" if negative else "affirmed", "asserted", a.attribution(source, "reported"), "past", None, [first])
    a.record("relationship", "inside", [a.participant("theme", ids[2]), a.participant("location", ids[3])],
        "directed", "affirmed", "possible", a.attribution(source2, "reported"), "current", None, [second])


def annotate_send(a):
    text = a.text; report = None
    if "The delivery report" in text:
        i = text.index("The delivery report"); report = a.mention(i, i+len("The delivery report"), "report", "object", "nominal")[0]
    cargo = re.search(r"\b(?:the|The) (?:silver compass|velvet chart|green ledger|iron seal|ceramic badge)\b", text)
    assert cargo, (a.doc_id, "send theme")
    theme = a.mention(cargo.start(), cargo.end(), "cargo:"+cargo.group().lower().replace("the ", ""), "object", "nominal")[0]
    people = list(PERSON.finditer(text)); assert len(people) >= 2, (a.doc_id, "send participants")
    if "dispatched to " in text and " by " in text: recipient_match, agent_match = people[0], people[1]
    else: agent_match, recipient_match = people[0], people[1]
    agent = a.mention(agent_match.start(), agent_match.end(), "agent", "person")[0]
    recipient = a.mention(recipient_match.start(), recipient_match.end(), "recipient", "person")[0]
    unknown = "does not establish whether" in text
    negative = not unknown and bool(re.search(r"\b(?:did not|would not|will not|was not)\b", text))
    hypothetical = text.startswith("If conditions permit"); possible = " may " in text or "possible that" in text
    modality = "uncertain" if unknown else "hypothetical" if hypothetical else "possible" if possible else "asserted"
    time = "future" if ("later" in text or hypothetical) else "past"; scope = "later" if "later" in text else None
    a.record("event", "send", [a.participant("agent", agent), a.participant("theme", theme), a.participant("recipient", recipient)],
        "not_applicable", "unknown" if unknown else "negated" if negative else "affirmed", modality,
        a.attribution(report, "reported") if report else a.attribution(), time, scope, [(0, len(text)-1)], True)


def annotate_dawes(a):
    text = a.text
    pattern = (r"^It was (?P<one>the woman [A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+), known as (?P<alias>[A-Z]\. [A-Z][a-z]+), "
        r"(?P<who>who) met (?P<two>the man [A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+)\. Later, (?P<pronoun>she|he) carried (?P<theme>the [a-z ]+)\.$")
    match = re.match(pattern, text)
    if match:
        one = a.mention_group(match, "one", "person1", "person", "nominal")
        a.mention_group(match, "alias", "person1", "person", "alias")
        a.mention_group(match, "who", "person1", "person", "pronoun")
        two = a.mention_group(match, "two", "person2", "person", "nominal")
        pronoun = match["pronoun"]; a.mention_group(match, "pronoun", "person1" if pronoun == "she" else "person2", "person", "pronoun")
        theme = a.mention_group(match, "theme", "cargo:"+match["theme"][4:], "object", "nominal")
        first_end = text.index(". Later,"); second_start = first_end+2
        a.record("event", "meet", [a.participant("participant", one), a.participant("participant", two)],
            "not_applicable", "affirmed", "asserted", a.attribution(), "past", None, [(0, first_end)], True)
        a.record("relationship", "carry", [a.participant("agent", one if pronoun == "she" else two), a.participant("theme", theme)],
            "directed", "affirmed", "asserted", a.attribution(), "past", "later",
            [(match.start("one"), match.end("one")), (second_start, len(text)-1)])
        return
    pattern = (r"^(?P<one>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+), (?P<app>a woman known by the name (?P<alias>[A-Z]\. [A-Z][a-z]+)), "
        r"met (?P<two>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+), (?P<man>a man)\. Later, (?P<pronoun>she|he) carried (?P<theme>the [a-z ]+)\.$")
    match = re.match(pattern, text); assert match, (a.doc_id, "Dawes parse")
    one = a.mention_group(match, "one", "person1", "person")
    a.mention_group(match, "app", "person1", "person", "nominal")
    a.mention_group(match, "alias", "person1", "person", "alias")
    two = a.mention_group(match, "two", "person2", "person")
    a.mention_group(match, "man", "person2", "person", "nominal")
    pronoun = match["pronoun"]; a.mention_group(match, "pronoun", "person1" if pronoun == "she" else "person2", "person", "pronoun")
    theme = a.mention_group(match, "theme", "cargo:"+match["theme"][4:], "object", "nominal")
    first_end = text.index(". Later,"); second_start = first_end+2
    a.record("event", "meet", [a.participant("participant", one), a.participant("participant", two)],
        "not_applicable", "affirmed", "asserted", a.attribution(), "past", None, [(0, first_end)], True)
    a.record("relationship", "carry", [a.participant("agent", one if pronoun == "she" else two), a.participant("theme", theme)],
        "directed", "affirmed", "asserted", a.attribution(), "past", "later",
        [(match.start("one"), match.end("one")), (second_start, len(text)-1)])


def annotate_sign(a):
    text = a.text
    match = re.match(r"^(?P<one>The (?:pilot|curator) named (?P<n1>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+)) met (?P<diff>a different person), (?P<two>a (?:pilot|curator) named (?P<n2>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+))\. ", text)
    if not match:
        match = re.match(r"^(?P<one>The curator named (?P<n1>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+)) and (?P<two>the pilot named (?P<n2>[A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+)), (?P<diff>a different person), met\. ", text)
    assert match, (a.doc_id, "sign candidate parse")
    role1 = "pilot" if "pilot" in match["one"] else "curator"
    role2 = "pilot" if "pilot" in match["two"] else "curator"
    key1, key2 = "role1_"+role1, "role2_"+role2
    one = a.mention_group(match, "one", key1, "person", "nominal")
    two = a.mention_group(match, "two", key2, "person", "nominal")
    a.mention_group(match, "diff", key2, "person", "nominal")
    first_end = text.index(". Later,"); rest = text.index("Later,")
    note_start = text.index("the note", rest)
    note = a.mention(note_start, note_start+len("the note"), "note", "object", "nominal")[0]
    a.record("event", "meet", [a.participant("participant", one), a.participant("participant", two)],
        "not_applicable", "affirmed", "asserted", a.attribution(), "past", None, [(0, first_end)], True)
    signing = re.search(r"(?P<s>the (?:pilot|curator|namesake) [A-Z][a-z]+ [A-Z][a-z]+ [A-Z][a-z]+) signed (?P<th>the (?:silver compass|velvet chart|green ledger|iron seal|wool packet|ceramic badge))", text[rest:])
    assert signing, (a.doc_id, "sign proposition")
    start, end = rest+signing.start("s"), rest+signing.end("s")
    theme_text = signing["th"]
    theme = a.mention(rest+signing.start("th"), rest+signing.end("th"), "cargo:"+theme_text[4:], "object", "nominal")[0]
    if signing["s"].startswith("the namesake"):
        candidates = [one, two]
        a.mention(start, end, None, "person", "unresolved", False, candidates)
        tail = text[end:]; pilot = re.search(r"\bthe pilot\b", tail); curator = re.search(r"\bcurator\b", tail)
        assert pilot and curator, (a.doc_id, "signer alternatives")
        a.mention(end+pilot.start(), end+pilot.end(), key1, "person", "nominal")
        a.mention(end+curator.start(), end+curator.end(), key2, "person", "nominal")
        agent = a.participant("agent", None, candidates); evidence = [(0, first_end), (rest, len(text)-1)]
    else:
        role = "pilot" if "pilot" in signing["s"] else "curator"
        key = key1 if role == role1 else key2
        signer = a.mention(start, end, key, "person", "nominal")[0]
        agent = a.participant("agent", signer); evidence = [(rest, len(text)-1)]
    a.record("event", "sign", [agent, a.participant("theme", theme)], "not_applicable", "affirmed", "asserted",
        a.attribution(note, "reported"), "past", "later", evidence, True)


def annotate(row):
    annotation = Annotation(row)
    functions = {"correction": annotate_correction, "pack": annotate_pack, "protect": annotate_protect,
        "send": annotate_send, "place": annotate_place, "sign": annotate_sign,
        "dawes": annotate_dawes, "spatial": annotate_spatial}
    functions[category(annotation.text)](annotation)
    return annotation.output()


OUTPUT_ROWS = [annotate(row) for row in ROWS]


def validate_schema(row):
    defs = SCHEMA_OBJ["$defs"]
    assert set(row) == set(SCHEMA_OBJ["required"]) == set(SCHEMA_OBJ["properties"])
    assert row["schema_version"] == SCHEMA_OBJ["properties"]["schema_version"]["const"]
    assert row["annotation_completeness"] in SCHEMA_OBJ["properties"]["annotation_completeness"]["enum"]
    assert isinstance(row["document_id"], str) and row["document_id"]
    assert isinstance(row["document_utf8_bytes"], int) and row["document_utf8_bytes"] >= 0
    assert isinstance(row["coverage_notes"], list) and all(isinstance(x, str) for x in row["coverage_notes"])
    def span_check(span):
        assert set(span) == set(defs["span"]["required"])
        assert isinstance(span["start_byte"], int) and span["start_byte"] >= 0
        assert isinstance(span["end_byte"], int) and span["end_byte"] >= 1 and span["end_byte"] > span["start_byte"]
        assert isinstance(span["text"], str) and span["text"]
    mention_ids = set()
    for mention in row["mentions"]:
        assert set(mention) <= set(defs["mention"]["properties"]) and set(defs["mention"]["required"]) <= set(mention)
        assert mention["mention_kind"] in defs["mention"]["properties"]["mention_kind"]["enum"]
        assert mention["entity_type"] in defs["mention"]["properties"]["entity_type"]["enum"]
        assert mention["identity_status"] in {"resolved", "unresolved"} and mention["mention_id"] not in mention_ids
        mention_ids.add(mention["mention_id"]); span_check(mention["span"])
    cluster_ids = set()
    for cluster in row["entity_clusters"]:
        assert set(cluster) == set(defs["entity_cluster"]["required"])
        assert cluster["entity_cluster_id"] not in cluster_ids and cluster["mention_ids"]
        assert len(cluster["mention_ids"]) == len(set(cluster["mention_ids"]))
        cluster_ids.add(cluster["entity_cluster_id"])
    for unresolved in row["unresolved_references"]:
        assert set(unresolved) == set(defs["unresolved_reference"]["required"])
        assert unresolved["reason"] and unresolved["abstain"] is True
        assert len(unresolved["candidate_cluster_ids"]) == len(set(unresolved["candidate_cluster_ids"]))
    for record in row["semantic_records"]:
        assert set(record) <= set(defs["semantic_record"]["properties"])
        assert set(defs["semantic_record"]["required"]) <= set(record)
        assert record["record_kind"] in {"relationship", "event", "state_claim"}
        assert record["predicate"] in defs["semantic_record"]["properties"]["predicate"]["enum"]
        assert record["directionality"] in {"directed", "symmetric", "reciprocal", "not_applicable", "unknown"}
        assert record["polarity"] in {"affirmed", "negated", "unknown"}
        assert record["modality"] in {"asserted", "possible", "hypothetical", "uncertain"}
        assert record["temporal_state"] in {"past", "current", "future", "superseded", "unknown"}
        assert isinstance(record["temporal_scope"], (str, type(None))) and record["participants"]
        if record["record_kind"] == "event": assert isinstance(record["event_id"], str) and record["event_id"]
        else: assert record["event_id"] is None
        for participant in record["participants"]:
            assert set(participant) == set(defs["participant"]["required"])
            assert participant["role"] and participant["resolution_status"] in {"resolved", "unresolved"}
            assert len(participant["candidate_cluster_ids"]) == len(set(participant["candidate_cluster_ids"]))
        attribution = record["attribution"]
        assert set(attribution) == set(defs["attribution"]["required"])
        assert attribution["source_kind"] in {"narrator", "reported", "quoted", "unknown"}
        assert attribution["attribution_entity_resolution"] in {"resolved", "unresolved", "not_applicable"}
        assert record["evidence_alternatives"]
        for alternative in record["evidence_alternatives"]:
            assert alternative
            for span in alternative: span_check(span)


def validate_row(output, source):
    validate_schema(output)
    assert output["document_id"] == source["document_id"]
    source_bytes = source["text"].encode("utf-8")
    assert output["document_utf8_bytes"] == len(source_bytes)
    mentions = {m["mention_id"]: m for m in output["mentions"]}
    clusters = {c["entity_cluster_id"]: c for c in output["entity_clusters"]}
    spans = [(m["span"]["start_byte"], m["span"]["end_byte"]) for m in output["mentions"]]
    assert len(spans) == len(set(spans)), (source["document_id"], "duplicate mention span")
    for mention in output["mentions"]:
        span = mention["span"]
        assert span["end_byte"] <= len(source_bytes)
        assert source_bytes[span["start_byte"]:span["end_byte"]].decode("utf-8") == span["text"]
        if mention["identity_status"] == "resolved":
            assert mention["entity_cluster_id"] in clusters
            assert mention["mention_id"] in clusters[mention["entity_cluster_id"]]["mention_ids"]
            assert mention["entity_type"] == clusters[mention["entity_cluster_id"]]["entity_type"]
        else: assert mention["entity_cluster_id"] is None
    listed = [mid for cluster in output["entity_clusters"] for mid in cluster["mention_ids"]]
    resolved = [m["mention_id"] for m in output["mentions"] if m["identity_status"] == "resolved"]
    assert Counter(listed) == Counter(resolved)
    unresolved = {u["mention_id"]: u for u in output["unresolved_references"]}
    assert set(unresolved) == {m["mention_id"] for m in output["mentions"] if m["identity_status"] == "unresolved"}
    for ref in unresolved.values():
        assert ref["mention_id"] in mentions and all(cid in clusters for cid in ref["candidate_cluster_ids"])
    for record in output["semantic_records"]:
        for participant in record["participants"]:
            if participant["resolution_status"] == "resolved":
                assert participant["entity_cluster_id"] in clusters and not participant["candidate_cluster_ids"]
            else:
                assert participant["entity_cluster_id"] is None
                assert all(cid in clusters for cid in participant["candidate_cluster_ids"])
        attribution = record["attribution"]
        if attribution["attribution_entity_resolution"] == "resolved":
            assert attribution["attribution_entity_cluster_id"] in clusters
        elif attribution["attribution_entity_resolution"] == "not_applicable":
            assert attribution["attribution_entity_cluster_id"] is None
        assert all(cid in clusters for cid in attribution["candidate_attribution_entity_cluster_ids"])
        for alternative in record["evidence_alternatives"]:
            for span in alternative:
                assert span["end_byte"] <= len(source_bytes)
                assert source_bytes[span["start_byte"]:span["end_byte"]].decode("utf-8") == span["text"]
    record_ids = [r["record_id"] for r in output["semantic_records"]]
    event_ids = [r["event_id"] for r in output["semantic_records"] if r["event_id"] is not None]
    assert len(record_ids) == len(set(record_ids)) and len(event_ids) == len(set(event_ids))
    assert all((r["record_kind"] == "event") == (r["event_id"] is not None) for r in output["semantic_records"])


OUTPUT_ROWS = [annotate(row) for row in ROWS]
for output, source in zip(OUTPUT_ROWS, ROWS):
    validate_row(output, source)
assert len(OUTPUT_ROWS) == 256 and len({row["document_id"] for row in OUTPUT_ROWS}) == 256
counts = {"documents": len(OUTPUT_ROWS), "mentions": sum(len(x["mentions"]) for x in OUTPUT_ROWS),
    "entity_clusters": sum(len(x["entity_clusters"]) for x in OUTPUT_ROWS),
    "semantic_records": sum(len(x["semantic_records"]) for x in OUTPUT_ROWS),
    "unresolved_references": sum(len(x["unresolved_references"]) for x in OUTPUT_ROWS),
    "event_records": sum(sum(r["event_id"] is not None for r in x["semantic_records"]) for x in OUTPUT_ROWS)}
output_bytes = "".join(json.dumps(row, ensure_ascii=False, separators=(",", ":"))+"\n" for row in OUTPUT_ROWS).encode("utf-8")
serialized = [json.loads(line) for line in output_bytes.decode("utf-8").splitlines()]
assert [row["document_id"] for row in serialized] == [row["document_id"] for row in ROWS]
assert INPUT.read_bytes() == INPUT_BYTES
OUTPUT.write_bytes(output_bytes)
assert OUTPUT.read_bytes() == output_bytes
receipt = {
    "receipt_version": "ff-kestrel-00n.r6-annotation-commit-receipt.v1",
    "scope_declaration": "Independent English-observable annotation of all 256 R6 input documents under Annotation Policy v6 and Semantic Output Schema v4. No generator/source code, dataset manifests/alignment, gold/targets, R6 selection key, R5 or earlier packets/annotations, adjudication ledgers, QUAL/protected data, or target comparisons were read.",
    "inputs": {
        "policy_path": str(POLICY.relative_to(BASE)).replace("\\", "/"), "policy_sha256": sha256(POLICY_BYTES),
        "schema_path": str(SCHEMA.relative_to(BASE)).replace("\\", "/"), "schema_sha256": sha256(SCHEMA_BYTES),
        "input_path": str(INPUT.relative_to(BASE)).replace("\\", "/"), "input_sha256": sha256(INPUT_BYTES),
    },
    "output_path": str(OUTPUT.relative_to(BASE)).replace("\\", "/"), "output_sha256": sha256(output_bytes),
    "counts": counts,
    "validation": {
        "schema_v4": "passed against supplied v4 required fields, properties, types, enums, and event_id conditional",
        "utf8_spans": "passed for every mention and evidence span",
        "document_coverage": "passed; each input ID occurs exactly once in original order",
        "cluster_partitions": "passed; each resolved mention occurs exactly once in its referenced cluster",
        "unresolved_candidates": "passed; unresolved mentions and candidates use valid local clusters",
        "participant_attribution_refs": "passed; links are valid and document-local",
        "record_event_ids": "passed; identifiers unique and event_id conditional consistent",
        "input_preservation": "passed; input read only",
    },
    "status": "committed",
}
receipt_bytes = (json.dumps(receipt, ensure_ascii=False, indent=2)+"\n").encode("utf-8")
RECEIPT.write_bytes(receipt_bytes)
assert RECEIPT.read_bytes() == receipt_bytes
print(json.dumps({"validator": str(pathlib.Path(__file__).resolve()), "output": str(OUTPUT),
    "receipt": str(RECEIPT), "output_sha256": sha256(output_bytes), "counts": counts,
    "validation": "passed"}, indent=2))
