#!/usr/bin/env python3
"""ROB-00A P2 controlled counterfactual instrument (construction-time gold labels).

Deterministic generator: 6 semantic families x 8 worlds = 48 worlds; each world has
4 passages and 4 queries (16 judged pairs); 48 x 16 = 768 judged pairs.
Gold grades and relation tags are assigned from the template at construction time.
No retrieval output is read when labels are written.

Entity and object pools are disjoint from the S01 development corpus (checked by
analysis/p2_disjointness.py). Outputs:
  inputs/p2_worlds.json, inputs/p2_judgments.json, inputs/p2_doc_order.json
"""
import json
import os
import random
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261203
WORLDS_PER_FAMILY = 8

ENTITIES = [
    "Orion", "Vela", "Brask", "Tessem", "Quill", "Marrow", "Ysolde", "Kestrel",
    "Drosh", "Halvard", "Lumen", "Corvin", "Pell", "Ondra", "Fennick", "Sarn",
    "Umber", "Vexil", "Ketter", "Ilse", "Jorvik", "Basil", "Mirela", "Tovan",
    "Cassel", "Rune", "Ostra", "Pim", "Galen", "Veck",
]
OBJECTS = [
    "scheduler module", "ledger file", "cache shard", "audit trail",
    "billing queue", "config store", "key vault", "log index",
    "sync daemon", "metrics buffer", "router table", "index segment",
]

FAMILY_NAMES = {
    1: "identity",
    2: "directionality",
    3: "polarity_scope",
    4: "modality_time",
    5: "bound_conjunction",
    6: "query_perturbation",
}


def fam_identity(rng):
    e1, e2, e3 = rng.sample(ENTITIES, 3)
    o = rng.choice(OBJECTS)
    passages = [
        f"{e1} owns the {o} and approves every change to it.",
        f"{e2} owns the {o} and approves every change to it.",
        f"The {o} is reviewed by the platform team each quarter.",
        f"{e3} maintains the cafeteria schedule for the building.",
    ]
    queries = [
        (f"Who owns the {o} for {e1}?",
         [(3, "identity"), (0, "identity_swap"), (1, "topical_partial"), (0, "unrelated")]),
        (f"Who owns the {o} for {e2}?",
         [(0, "identity_swap"), (3, "identity"), (1, "topical_partial"), (0, "unrelated")]),
        (f"Does {e1} approve changes to the {o}?",
         [(3, "identity"), (0, "identity_swap"), (0, "unrelated"), (0, "unrelated")]),
        (f"Who reviews the {o} each quarter?",
         [(0, "unrelated"), (0, "unrelated"), (3, "support"), (0, "unrelated")]),
    ]
    return passages, queries


def fam_directionality(rng):
    e1, e2, e3 = rng.sample(ENTITIES, 3)
    o = rng.choice(OBJECTS)
    passages = [
        f"{e1} calls {e2} during every deployment.",
        f"{e2} calls {e1} during every deployment.",
        f"Deployments invoke the {o} service on startup.",
        f"{e3} keeps the archive index in the western vault.",
    ]
    queries = [
        (f"Which service does {e1} call during deployment?",
         [(3, "support"), (0, "role_reversal"), (0, "unrelated"), (0, "unrelated")]),
        (f"Which service calls {e1} during deployment?",
         [(0, "role_reversal"), (3, "support"), (0, "unrelated"), (0, "unrelated")]),
        ("What happens during every deployment?",
         [(1, "topical_partial"), (1, "topical_partial"), (1, "topical_partial"), (0, "unrelated")]),
        (f"Does {e2} call {e1} during deployment?",
         [(0, "role_reversal"), (3, "support"), (0, "unrelated"), (0, "unrelated")]),
    ]
    return passages, queries


def fam_polarity(rng):
    e1, e2, e3 = rng.sample(ENTITIES, 3)
    o = rng.choice(OBJECTS)
    passages = [
        f"{e1} is permitted to write to the {o}.",
        f"{e1} is not permitted to write to the {o}.",
        f"{e1} is permitted to read from the {o} but not to write to it.",
        f"The {o} is stored in the eastern data centre.",
    ]
    queries = [
        (f"Is {e1} permitted to write to the {o}?",
         [(3, "support"), (0, "negation_scope"), (0, "negation_scope"), (0, "unrelated")]),
        (f"Is {e1} forbidden from writing to the {o}?",
         [(0, "negation_scope"), (3, "negation_scope"), (3, "negation_scope"), (0, "unrelated")]),
        (f"Can {e1} read from the {o}?",
         [(1, "negation_scope"), (0, "negation_scope"), (3, "support"), (0, "unrelated")]),
        (f"Where is the {o} stored?",
         [(0, "unrelated"), (0, "unrelated"), (0, "unrelated"), (3, "support")]),
    ]
    return passages, queries


def fam_modality(rng):
    e1, e2, e3 = rng.sample(ENTITIES, 3)
    o = rng.choice(OBJECTS)
    passages = [
        f"{e1} deployed the {o} on Monday.",
        f"{e1} will deploy the {o} on Monday.",
        f"{e1} may deploy the {o} on Monday.",
        f"{e3} waters the office plants on Fridays.",
    ]
    queries = [
        (f"When did {e1} deploy the {o}?",
         [(3, "support"), (0, "tense_modality"), (0, "modality_partial"), (0, "unrelated")]),
        (f"When will {e1} deploy the {o}?",
         [(0, "tense_modality"), (3, "support"), (1, "modality_partial"), (0, "unrelated")]),
        (f"Did {e1} deploy the {o} on Monday?",
         [(3, "support"), (0, "tense_modality"), (0, "modality_partial"), (0, "unrelated")]),
        (f"Which day is the {o} deployment scheduled?",
         [(0, "tense_modality"), (3, "support"), (1, "modality_partial"), (0, "unrelated")]),
    ]
    return passages, queries


def fam_conjunction(rng):
    e1, e2, e3 = rng.sample(ENTITIES, 3)
    o1, o2 = rng.sample(OBJECTS, 2)
    passages = [
        f"{e1} approved both the {o1} and the {o2}.",
        f"{e1} approved the {o1} and {e2} approved the {o2}.",
        f"{e2} approved the {o2}.",
        f"{e3} keeps the lunch rota for the team.",
    ]
    queries = [
        (f"Did {e1} approve both the {o1} and the {o2}?",
         [(3, "support"), (0, "cross_entity_conjunction"), (0, "unrelated"), (0, "unrelated")]),
        (f"Did {e1} approve the {o2}?",
         [(1, "partial_conjunct"), (1, "partial_conjunct"), (0, "unrelated"), (0, "unrelated")]),
        (f"Who approved the {o2}?",
         [(1, "partial_conjunct"), (3, "support"), (3, "support"), (0, "unrelated")]),
        (f"Who approved the {o1}?",
         [(3, "support"), (3, "support"), (0, "unrelated"), (0, "unrelated")]),
    ]
    return passages, queries


def fam_perturbation(rng):
    e1, e2, e3 = rng.sample(ENTITIES, 3)
    o = rng.choice(OBJECTS)
    passages = [
        f"The {o} retries failed writes three times before alerting.",
        f"The {o} flushes its buffer every five minutes.",
        f"{e1} reviews retry settings for the {o} each sprint.",
        f"{e3} tidies the shared kitchen on Thursdays.",
    ]
    queries = [
        (f"How many times does the {o} retry failed writes?",
         [(3, "paraphrase_perturbation"), (0, "unrelated"), (1, "topical_partial"), (0, "unrelated")]),
        (f"how many RETRIES, the {o} failed wrties",
         [(3, "paraphrase_perturbation"), (0, "unrelated"), (1, "topical_partial"), (0, "unrelated")]),
        (f"failed writes retried times {o} how many does",
         [(3, "paraphrase_perturbation"), (0, "unrelated"), (1, "topical_partial"), (0, "unrelated")]),
        (f"How often does the {o} flush its buffer?",
         [(0, "unrelated"), (3, "paraphrase_perturbation"), (0, "unrelated"), (0, "unrelated")]),
    ]
    return passages, queries


FAMILIES = {
    1: fam_identity,
    2: fam_directionality,
    3: fam_polarity,
    4: fam_modality,
    5: fam_conjunction,
    6: fam_perturbation,
}


def build():
    worlds, judgments = [], []
    for fi in range(1, 7):
        gen = FAMILIES[fi]
        for wi in range(1, WORLDS_PER_FAMILY + 1):
            rng = random.Random(SEED + fi * 100 + wi)
            passages, queries = gen(rng)
            assert len(passages) == 4 and len(queries) == 4
            wid = f"P2-F{fi}-W{wi:02d}"
            fam = FAMILY_NAMES[fi]
            world_passages = [
                {"title": f"{wid} passage {p}", "text": t, "source_type": "controlled_template"}
                for p, t in enumerate(passages)
            ]
            world_queries = []
            for k, (qtext, grades) in enumerate(queries):
                qid = f"{wid}-Q{k + 1}"
                world_queries.append({"qid": qid, "text": qtext})
                for p, (g, tag) in enumerate(grades):
                    judgments.append({
                        "query_id": qid,
                        "doc_id": f"P{p}",
                        "grade": g,
                        "relation_tag": tag,
                        "provenance": "construction_template",
                        "family": fam,
                        "world": wid,
                    })
            worlds.append({"world_id": wid, "family": fam, "passages": world_passages, "queries": world_queries})
    doc_order = ["P0", "P1", "P2", "P3"]
    return {"schema": "rob00a.p2_worlds/v1", "worlds": worlds}, judgments, doc_order


def main(out_dir):
    worlds, judgments, doc_order = build()
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "p2_worlds.json"), "w", encoding="utf-8") as f:
        json.dump(worlds, f, ensure_ascii=False, indent=1)
    with open(os.path.join(out_dir, "p2_judgments.json"), "w", encoding="utf-8") as f:
        json.dump(judgments, f, ensure_ascii=False, indent=1)
    with open(os.path.join(out_dir, "p2_doc_order.json"), "w", encoding="utf-8") as f:
        json.dump(doc_order, f, indent=1)
    print(f"worlds={len(worlds['worlds'])} judgments={len(judgments)}")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else os.path.join(BASE, "inputs"))
