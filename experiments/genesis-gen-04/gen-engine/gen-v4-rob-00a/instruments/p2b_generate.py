#!/usr/bin/env python3
"""ROB-00A completion P2b: hardened controlled semantic contrasts (construction-time gold and oracle labels).

Six families x 8 worlds = 48 worlds, 4 passages and 4 queries per world (768 pairs), as in P2.
Each judged pair carries:
  grade            construction-time gold (0-3), not read from any retrieval output
  relation_tag     construction label
  oracle           evaluator-only sufficiency label: 'determined' or 'underdetermined' (H4 instrument).
                   Written to inputs/p2b_oracle.json, never read by the census or any key.

Hardening relative to P2 (see D8 section 4):
  paraphrase positives with no lexical overlap, negations and scope changes that keep most tokens,
  bag-identical order contrasts, near-duplicate probes (same meaning, reordered), and withheld-premise
  passages for the sufficiency instrument.
Entities and objects come from p2_generate.py pools (checked disjoint from S01 by analysis/d_outputs.py).
"""
import json
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import p2_generate as p2  # noqa: E402

BASE = os.path.dirname(HERE)
SEED = 20261206
WORLDS_PER_FAMILY = 8


def pick3(rng):
    return rng.sample(p2.ENTITIES, 3)


def f_paraphrase(rng):
    e1, e2, e3 = pick3(rng)
    o = rng.choice(p2.OBJECTS)
    P = [f"{e1} is in charge of the {o}.",
         f"{e2} is in charge of the {o}.",
         f"The {o} is reviewed by the platform team each quarter.",
         f"{e3} keeps the lunch rota for the team."]
    Q = [(f"Who owns the {o} for {e1}?", [(3, "paraphrase_support"), (0, "identity_swap"), (1, "topical_partial"), (0, "unrelated")]),
         (f"Who owns the {o} for {e2}?", [(0, "identity_swap"), (3, "paraphrase_support"), (1, "topical_partial"), (0, "unrelated")]),
         (f"Does {e1} approve changes to the {o}?", [(1, "paraphrase_partial"), (0, "identity_swap"), (0, "unrelated"), (0, "unrelated")]),
         (f"Who reviews the {o} each quarter?", [(0, "unrelated"), (0, "unrelated"), (3, "support"), (0, "unrelated")])]
    return P, Q, None


def f_negation(rng):
    e1, e2, e3 = pick3(rng)
    o = rng.choice(p2.OBJECTS)
    P = [f"{e1} owns the {o}.", f"{e1} does not own the {o}.", f"{e2} owns the {o}.",
         f"{e3} keeps the lunch rota for the team."]
    Q = [(f"Does {e1} own the {o}?", [(3, "support"), (0, "negation_scope"), (0, "identity_swap"), (0, "unrelated")]),
         (f"Is {e1} not the owner of the {o}?", [(0, "negation_scope"), (3, "negation_scope"), (0, "identity_swap"), (0, "unrelated")]),
         (f"Who owns the {o}?", [(3, "support"), (0, "negation_scope"), (3, "support"), (0, "unrelated")]),
         ("Who keeps the lunch rota?", [(0, "unrelated"), (0, "unrelated"), (0, "unrelated"), (3, "support")])]
    return P, Q, None


def f_order(rng):
    e1, e2, e3 = pick3(rng)
    o1, o2 = rng.sample(p2.OBJECTS, 2)
    P = [f"{e1} approved the {o1} before {e2} approved the {o2}.",
         f"{e2} approved the {o2} before {e1} approved the {o1}.",
         f"{e1} approved the {o2} before {e2} approved the {o1}.",
         f"{e3} keeps the lunch rota for the team."]
    Q = [(f"Which approval came first, {e1} approving the {o1} or {e2} approving the {o2}?",
          [(3, "order_support"), (0, "order_reversal"), (0, "order_mismatch"), (0, "unrelated")]),
         (f"Did {e2} approve the {o2} before {e1} approved the {o1}?",
          [(0, "order_reversal"), (3, "order_support"), (0, "order_mismatch"), (0, "unrelated")]),
         (f"Did {e1} approve the {o2} before {e2} approved the {o1}?",
          [(0, "order_mismatch"), (0, "order_reversal"), (3, "order_support"), (0, "unrelated")]),
         ("Who keeps the lunch rota?", [(0, "unrelated"), (0, "unrelated"), (0, "unrelated"), (3, "support")])]
    return P, Q, None


def f_scope(rng):
    e1, e2, e3 = pick3(rng)
    o = rng.choice(p2.OBJECTS)
    P = [f"Every {o} change must be approved by {e1}.",
         f"Some {o} change must be approved by {e1}.",
         f"No {o} change must be approved by {e1}.",
         f"{e3} keeps the lunch rota for the team."]
    Q = [(f"Must every {o} change be approved by {e1}?", [(3, "quantifier_support"), (0, "quantifier_scope"), (0, "quantifier_scope"), (0, "unrelated")]),
         (f"Must some {o} change be approved by {e1}?", [(1, "entailed_partial"), (3, "quantifier_support"), (0, "quantifier_scope"), (0, "unrelated")]),
         (f"Which {o} changes does {e1} approve?", [(1, "scope_partial"), (1, "scope_partial"), (0, "quantifier_scope"), (0, "unrelated")]),
         ("Who keeps the lunch rota?", [(0, "unrelated"), (0, "unrelated"), (0, "unrelated"), (3, "support")])]
    return P, Q, None


def f_near_duplicate(rng):
    e1, e2, e3 = pick3(rng)
    P = [f"{e1} calls {e2} during every deployment.",
         f"During every deployment {e1} calls {e2}.",
         f"In each deployment, {e1} makes a call to {e2}.",
         f"{e3} keeps the lunch rota for the team."]
    Q = [(f"Which service does {e1} call during deployment?", [(3, "support"), (3, "support"), (3, "paraphrase_support"), (0, "unrelated")]),
         (f"What does {e1} call every deployment?", [(3, "support"), (3, "support"), (3, "paraphrase_support"), (0, "unrelated")]),
         (f"Does {e2} call {e1} during deployment?", [(0, "role_reversal"), (0, "role_reversal"), (0, "role_reversal"), (0, "unrelated")]),
         ("Who keeps the lunch rota?", [(0, "unrelated"), (0, "unrelated"), (0, "unrelated"), (3, "support")])]
    return P, Q, None


def f_premise(rng):
    e1, e2, e3 = pick3(rng)
    P = [f"{e1} calls {e2} during every deployment.",
         f"{e2} is called during every deployment.",
         f"{e2} calls {e1} during every deployment.",
         f"{e3} keeps the lunch rota for the team."]
    Q = [(f"Which service does {e1} call during deployment?",
          [(3, "premise_sufficient"), (1, "premise_withheld"), (0, "role_reversal"), (0, "unrelated")],
          ["determined", "underdetermined", "determined", "determined"]),
         (f"Which service calls {e1} during deployment?",
          [(0, "premise_sufficient"), (1, "premise_withheld"), (3, "role_reversal"), (0, "unrelated")],
          ["determined", "underdetermined", "determined", "determined"]),
         (f"Is {e2} called during deployment?",
          [(1, "premise_sufficient"), (3, "premise_withheld"), (0, "role_reversal"), (0, "unrelated")],
          ["determined", "determined", "determined", "determined"]),
         ("Who keeps the lunch rota?", [(0, "unrelated"), (0, "unrelated"), (0, "unrelated"), (3, "support")], None)]
    return P, Q, None


FAMILIES = {
    "paraphrase": f_paraphrase,
    "negation_overlap": f_negation,
    "order_contrast": f_order,
    "scope_quantifier": f_scope,
    "near_duplicate": f_near_duplicate,
    "premise_withheld": f_premise,
}


def build():
    worlds, judgments, oracle = [], [], {}
    for fi, (fam, gen) in enumerate(FAMILIES.items(), start=1):
        for wi in range(1, WORLDS_PER_FAMILY + 1):
            rng = random.Random(SEED + fi * 100 + wi)
            P, Q, _ = gen(rng)
            assert len(P) == 4 and len(Q) == 4
            wid = f"P2B-F{fi}-W{wi:02d}"
            worlds.append({
                "world_id": wid, "family": fam,
                "passages": [{"title": f"{wid} passage {p}", "text": t, "source_type": "controlled_template"} for p, t in enumerate(P)],
                "queries": [{"qid": f"{wid}-Q{k + 1}", "text": qt} for k, (qt, _g, *_r) in enumerate(Q)],
            })
            for k, item in enumerate(Q):
                qid = f"{wid}-Q{k + 1}"
                grades = item[1]
                orc = item[2] if len(item) > 2 and item[2] else ["determined"] * 4
                for p, (g, tag) in enumerate(grades):
                    judgments.append({"query_id": qid, "doc_id": f"P{p}", "grade": g, "relation_tag": tag,
                                      "provenance": "construction_template", "family": fam, "world": wid})
                    oracle[f"{qid}|P{p}"] = orc[p]
    return {"schema": "rob00a.p2b_worlds/v1", "worlds": worlds}, judgments, oracle


if __name__ == "__main__":
    out = os.path.join(BASE, "inputs")
    worlds, judg, oracle = build()
    json.dump(worlds, open(os.path.join(out, "p2b_worlds.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    json.dump(judg, open(os.path.join(out, "p2b_judgments.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    json.dump(["P0", "P1", "P2", "P3"], open(os.path.join(out, "p2b_doc_order.json"), "w"), indent=1)
    # Evaluator-only: kept apart from the census inputs; read only by the H4 analysis.
    json.dump(oracle, open(os.path.join(out, "p2b_oracle_evaluator_only.json"), "w"), indent=1)
    print(f"worlds={len(worlds['worlds'])} judgments={len(judg)} oracle={len(oracle)}")
