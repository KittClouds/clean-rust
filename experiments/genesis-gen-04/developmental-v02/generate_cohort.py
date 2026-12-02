#!/usr/bin/env python3
"""Deterministic, outcome-blind generator for GEN-04 Developmental V02."""

from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path

GROUPS = ("G1", "G2", "G3", "G4", "G5", "G6")
NOVELTIES = ("N1", "N2", "N3")
CONDITIONS = ("opportunity", "negative_control", "adversarial", "composition", "unavailable_boundary")
MECHANISMS = (
    ("M01", "Set coverage and cost-normalized evidence packing"),
    ("M04.1", "Boundary-preserving compound identifier aliases"),
    ("M05.2", "Passive relation/order correspondence"),
    ("M06.1", "Hard temporal validity and revision filtering"),
    ("M06.2", "Textual stale-cue demotion with historical standdown"),
)
BASE_SEED = 0
AXIS_DESCRIPTIONS = {
    "G1": "surface and morphology variation",
    "G2": "directional structural relations",
    "G3": "composed attribute constraints",
    "G4": "cross-domain mappings",
    "G5": "length, noise, and duplication",
    "G6": "time-bounded revisions",
    "N1": "instance variation",
    "N2": "unseen compositions",
    "N3": "mechanism-boundary cases",
}


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def span(passage_id: int, text: str) -> dict:
    return {"passage_id": passage_id, "start_byte": 0, "end_byte": len(text.encode("utf-8")), "requires_attachment": False}


def noise(g: str, n: str, seed: int, count: int) -> str:
    if g != "G5":
        return ""
    tokens = [f"calibration{(seed + i * 17) % 997:03d}" for i in range(24)]
    return " " + " ".join(tokens * max(1, count // len(tokens)))


def passage(pid: int, title: str, text: str, *, vf=None, vt=None, rev=None, stale=False, g="G1", n="N1", seed=0, long=False) -> dict:
    if g == "G6" and vf is None and vt is None:
        # Keep the synthetic G6 world inside the runner's historical default reference time.
        # Mechanism-specific M06.1 records supply their own explicit, paired intervals.
        vf, vt = 0, 20_000_000
    if long:
        text += noise(g, n, seed + pid, 220 if g == "G5" else 34)
    return {
        "id": pid,
        "title": title,
        "text": text,
        "attachment_bytes": 0,
        "validity_from_ms": vf,
        "validity_to_ms": vt,
        "revision_group": rev,
        "is_stale_revision": stale,
    }


def query(qid, axis, novelty, family, pair, text, witnesses, foils=(), *, insufficient=False, condition="opportunity", mechanism=""):
    return {
        "query_id": qid,
        "axis": axis,
        "cell_id": f"{axis}_{AXIS_DESCRIPTIONS[axis].upper().replace(' ', '_').replace(',', '')[:28]}",
        "novelty_tier": novelty,
        "family_id": family,
        "seed": int(hashlib.sha256(qid.encode()).hexdigest()[:16], 16),
        "intended_property": f"{mechanism}:{condition}",
        "pair_group_id": pair,
        "pair_contrast_type": "mechanism_counterfactual",
        "sub_type": f"{mechanism}_{condition}",
        "text": text,
        "outcome_insufficient": insufficient,
        "incomplete_gold": bool(insufficient),
        "is_matched_collision_case": condition == "adversarial",
        "is_zero_overlap_control": False,
        "expected_status": "A3IncompleteGoldTruth" if insufficient else None,
        "sentinel_role": "unavailable_boundary" if insufficient else None,
        "witness_alternatives": witnesses,
        "semantic_foils": [
            {"passage_id": pid, "foil_reason": reason, "stale_revision": stale}
            for pid, reason, stale in foils
        ],
    }


def world_layout():
    # Six G groups, 20 worlds each. Each G contributes 7/7/6 worlds to N1/N2/N3,
    # rotating which novelty gets six so all N marginals equal 40.
    for gi, group in enumerate(GROUPS):
        missing = (gi * 2) % 3
        counts = [7, 7, 7]
        counts[missing] = 6
        local = 0
        for ni, novelty in enumerate(NOVELTIES):
            for _ in range(counts[ni]):
                yield group, novelty, local
                local += 1


def add_decoys(passages, start_id, prefix, terms, g, n, seed, *, count=28, long=False, title_prefix="Record", text_prefix="Registry"):
    ids = []
    for i in range(count):
        pid = start_id + i
        # Competition has high lexical overlap but rotates small non-semantic details.
        overlap = list(terms)
        if len(overlap) > 3 and i % 2:
            overlap = overlap[: max(3, len(overlap) - 1)]
        body = f"{text_prefix} {prefix}: " + " ".join(overlap)
        body += f" notes status {('reviewed' if i % 3 else 'pending')} receipt{(seed + i) % 31:02d}; non-assertive index record, not supporting evidence."
        item = passage(pid, f"{title_prefix} {prefix} {i:02d}", body, g=g, n=n, seed=seed, long=long and i % 3 != 0)
        passages.append(item)
        ids.append(pid)
    return ids


def family_data(world_no, family_no, mech, condition, axis, novelty, cell_local):
    prefix = f"w{world_no:03d}f{family_no:02d}"
    family = f"F-{prefix}"
    pair = f"PAIR-{prefix}"
    seed = BASE_SEED + world_no * 1009 + family_no * 97
    passages, queries, rationale = [], [], []
    pid0 = 100_000 + world_no * 10_000 + family_no * 1_000
    def push(*args, **kwargs):
        nonlocal pid0
        record = passage(pid0, *args, g=axis, n=novelty, seed=seed, **kwargs)
        passages.append(record)
        pid0 += 1
        return record
    def q(text, target, foil=None, suffix="a", insufficient=False):
        if target and isinstance(target, dict):
            witnesses = [[span(target["id"], target["text"])]]
        elif target:
            witnesses = [[span(x["id"], x["text"]) for x in target]]
        else:
            witnesses = []
        foils = []
        if foil is not None:
            items = foil if isinstance(foil, list) else [foil]
            foils = [(x["id"], "paired counterfactual or plausible competing statement", x["is_stale_revision"]) for x in items]
        queries.append(query(
            f"Q-{prefix}-{suffix}", axis, novelty, family, pair, text, witnesses, foils,
            insufficient=insufficient, condition=condition, mechanism=mech[0],
        ))

    # G axes are not decorative labels: each changes the passage/query surface.
    domain = {"G1": "morphology", "G2": "direction", "G3": "attribute pair", "G4": "cross-domain", "G5": "noisy", "G6": "revision"}[axis]
    if novelty == "N2":
        domain += " composed"
    if novelty == "N3":
        domain += " boundary"
    if condition == "unavailable_boundary":
        terms = [f"device{world_no:03d}", "current", "value", f"missing{family_no}"]
        add_decoys(passages, pid0, prefix, terms[:-1], axis, novelty, seed, count=28, long=axis == "G5", text_prefix="Unresolved neighboring record")
        q(f"current value for {terms[0]} {terms[3]}", None, suffix="a", insufficient=True)
        q(f"current value {terms[0]} {terms[3]} status", None, suffix="b", insufficient=True)
        rationale = ["Information-boundary negative: plausible neighboring records exist, but the query-specific answer token and supporting witness are absent from the corpus.", "Both query variants are explicitly labelled incomplete gold; delivery is not treated as a ranking success."]
        return passages, queries, {"family_id": family, "pair_group_id": pair, "mechanism": mech[0], "mechanism_name": mech[1], "condition": condition, "group_axis": axis, "novelty_stratum": novelty, "rationale": rationale, "expected_activation": False, "expected_help": False, "expected_harm": False, "boundary": "required answer absent; no runtime mechanism can recover it"}

    # M01: two short, complementary witnesses compete with long, redundant high-overlap records.
    if mech[0] == "M01":
        terms = [f"alpha{world_no:03d}", f"beta{family_no:02d}", "gamma", "delta", "epsilon", "zeta"]
        left, right = terms[:3], terms[3:]
        if condition == "composition":
            terms.append("route_code")
            left = left + ["routeCode"]
        w1 = push(f"Complement {prefix} left", f"{domain} claim: {' '.join(left)}. This is the first required half.")
        # The right half appears after 24 left-biased competitors, creating actual menu eviction pressure.
        add_decoys(passages, pid0, prefix, left, axis, novelty, seed, count=24, long=True, text_prefix="Repeated left-fragment distractor")
        pid0 += 24
        w2 = push(f"Complement {prefix} right", f"{domain} claim: {' '.join(right)}. This is the second required half.")
        foil = push(f"Conflicting {prefix} claim", f"{domain} claim: {' '.join(terms)}. This combined-looking statement is explicitly not the accepted two-part record.")
        query_terms = " ".join(terms)
        if condition == "negative_control":
            # Same exact query vocabulary but one compact exact witness is sufficient.
            w1["text"] = f"{domain} record: {' '.join(left)}. This single record is independently sufficient."
            exact_terms = " ".join(terms[:3])
            q(exact_terms, w1, foil=foil, suffix="a")
            q(" ".join(reversed(terms[:3])), w1, foil=foil, suffix="b")
            rationale = ["Exact lexical negative control: one short witness contains every requested term and is independently sufficient; no complementarity advantage is expected."]
        else:
            q(query_terms, [w1, w2], foil=foil, suffix="a")
            q(" ".join(reversed(terms)), [w1, w2], foil=foil, suffix="b")
            rationale = ["Two required, disjoint query-group fragments form the only acceptable complete set.", "Twenty-four long left-fragment competitors create a real depth-24 menu and token-budget competition; the right witness is inserted after them."]
        expected = condition in ("opportunity", "composition")
        return passages, queries, {"family_id": family, "pair_group_id": pair, "mechanism": mech[0], "mechanism_name": mech[1], "condition": condition, "group_axis": axis, "novelty_stratum": novelty, "rationale": rationale, "expected_activation": True, "expected_help": expected, "expected_harm": condition == "adversarial", "boundary": None}

    # M04.1: compound-boundary positive, exact-match control, or collision adversary.
    if mech[0] == "M04.1":
        entity = "relay_unit"
        camel = "relayUnit"
        site = f"beacon{world_no:03d}"
        if condition == "adversarial":
            ent_a, ent_b = f"a_{world_no:03d}bc", f"ab_{world_no:03d}c"
            w1 = push(f"Exact boundary {prefix}", f"{domain} approval: {ent_a} accepted {site}.")
            w2 = push(f"Distinct boundary {prefix}", f"{domain} approval: {ent_b} rejected {site}.")
            query_a = f"{ent_a} accepted {site}"
            query_b = f"{ent_b} rejected {site}"
            q(query_a, w1, foil=w2, suffix="a")
            q(query_b, w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [ent_a, "accepted"], axis, novelty, seed, count=26, text_prefix="Other exact-boundary record")
            rationale = ["Adversarial canonical-boundary control: a_bc and ab_c must remain distinct; M04 aliasing must not create a false match."]
            expected = False
        elif condition == "negative_control":
            w1 = push(f"Literal {prefix}", f"{domain} permission: {entity} approved {site}.")
            w2 = push(f"Literal control {prefix}", f"{domain} permission: {entity} denied {site}.")
            q(f"{entity} approved {site}", w1, foil=w2, suffix="a")
            q(f"{entity} denied {site}", w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [entity, "permission"], axis, novelty, seed, count=26, text_prefix="Literal neighboring record")
            rationale = ["Exact-form negative control: both acceptable targets use literal compound spellings; alias support should be neutral."]
            expected = False
        else:
            if condition == "composition":
                w1 = push(f"Alias passive target {prefix}", f"{domain} permission: {site} was approved by {camel}.")
                w2 = push(f"Literal passive pair {prefix}", f"{domain} permission: {site} was denied by {entity}.")
                q(f"{entity} approved {site}", w1, foil=w2, suffix="a")
                q(f"{entity} denied {site}", w2, foil=w1, suffix="b")
                rationale = ["Compound alias evidence is composed with passive agent-verb-patient correspondence; any result is interaction-level because the frozen arms bundle both."]
            else:
                w1 = push(f"Alias target {prefix}", f"{domain} permission: {camel} approved {site}.")
                w2 = push(f"Literal pair {prefix}", f"{domain} permission: {entity} denied {site}.")
                q(f"{entity} approved {site}", w1, foil=w2, suffix="a")
                q(f"{entity} denied {site}", w2, foil=w1, suffix="b")
                rationale = ["One query uses underscore spelling while the witness uses the corresponding camelCase identifier; the paired query remains exact-literal."]
            add_decoys(passages, pid0, prefix, [entity, "approved"], axis, novelty, seed, count=26, text_prefix="Literal alias competitor")
            expected = condition in ("opportunity", "composition")
        return passages, queries, {"family_id": family, "pair_group_id": pair, "mechanism": mech[0], "mechanism_name": mech[1], "condition": condition, "group_axis": axis, "novelty_stratum": novelty, "rationale": rationale, "expected_activation": expected, "expected_help": expected and condition != "adversarial", "expected_harm": condition == "adversarial", "boundary": None}

    # M05.2: passive grammatical relation/order versus role-swapped and negated foils.
    if mech[0] == "M05.2":
        operator, valve, pump = f"operator{world_no:03d}", f"valve{family_no:02d}", f"pump{family_no:02d}"
        if condition == "negative_control":
            w1 = push(f"Active {prefix}", f"{domain} log: {operator} opened {valve}.")
            w2 = push(f"Active pair {prefix}", f"{domain} log: {operator} opened {pump}.")
            q(f"{operator} opened {valve}", w1, foil=w2, suffix="a")
            q(f"{operator} opened {pump}", w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [operator, "opened", valve], axis, novelty, seed, count=26, text_prefix="Active exact-order neighbor")
            rationale = ["Active-voice exact-order negative control; passive correspondence should not be needed."]
            expected, harm = False, False
        elif condition == "adversarial":
            # Counterfactual pair explicitly swaps the semantic roles.
            w1 = push(f"Role target {prefix}", f"{domain} event: {valve} was opened by {operator}.")
            w2 = push(f"Role target pair {prefix}", f"{domain} event: {operator} was opened by {valve}.")
            q(f"{operator} opened {valve}", w1, foil=w2, suffix="a")
            q(f"{valve} opened {operator}", w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [operator, "opened", valve], axis, novelty, seed, count=26, text_prefix="Role-confusable neighbor")
            rationale = ["Role-swap adversarial pair: agent and patient reverse, while the lexical bag is held nearly constant."]
            expected, harm = True, True
        else:
            w1 = push(f"Passive target {prefix}", f"{domain} event: {valve} was opened by {operator}.")
            if condition == "composition":
                w1["text"] = f"Superseded: {domain} event: {valve} was opened by {operator} in history."
                w1["title"] = f"Superseded {w1['title']}"
                w1["is_stale_revision"] = True
                w2 = push(f"Historical passive pair {prefix}", f"Superseded: {domain} event: {pump} was opened by {operator} in history.", stale=True)
                w2["title"] = f"Superseded {w2['title']}"
                q(f"history {operator} opened {valve}", w1, foil=w2, suffix="a")
                q(f"history {operator} opened {pump}", w2, foil=w1, suffix="b")
            else:
                w2 = push(f"Passive pair {prefix}", f"{domain} event: {pump} was opened by {operator}.")
                q(f"{operator} opened {valve}", w1, foil=w2, suffix="a")
                q(f"{operator} opened {pump}", w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [operator, "opened", valve], axis, novelty, seed, count=26, text_prefix="Negated or unconfirmed exact-order neighbor")
            rationale = ["Query names agent before verb before patient; correct evidence is in passive patient-verb-agent order, with plausible exact-order competitors."]
            expected, harm = condition in ("opportunity", "composition"), condition == "composition"
        return passages, queries, {"family_id": family, "pair_group_id": pair, "mechanism": mech[0], "mechanism_name": mech[1], "condition": condition, "group_axis": axis, "novelty_stratum": novelty, "rationale": rationale, "expected_activation": expected, "expected_help": expected and not harm, "expected_harm": harm, "boundary": None}

    # M06.1: same lexical surface, competing valid-time/revision metadata.
    if mech[0] == "M06.1":
        entity = f"sensor{world_no:03d}{family_no:02d}"
        rev = f"rev-{prefix}"
        if condition == "negative_control":
            w1 = push(f"Exact non-temporal {prefix}", f"{domain} value: {entity} setting marked blue.")
            w2 = push(f"Exact non-temporal pair {prefix}", f"{domain} value: {entity} setting marked red.")
            q(f"{entity} setting blue", w1, foil=w2, suffix="a")
            q(f"{entity} setting red", w2, foil=w1, suffix="b")
            for i in range(26):
                push(f"Non-temporal neighbor {prefix} {i:02d}", f"{domain} value: {entity} setting marked blue neighbor{i:02d}.")
            rationale = ["Non-temporal exact-match negative control: no explicit query time or revision cue is present; G6 receives only a broad common interval that cannot distinguish candidates."]
            expected, harm = False, False
        elif condition == "adversarial":
            # Deliberately contradictory metadata: expected witness is tagged out of interval.
            w1 = push(f"Contradictory metadata {prefix}", f"{domain} value: {entity} setting marked blue confirmed as_of_1500000 as_of_2500000.", vf=2_000_000, vt=3_000_000, rev=rev)
            w2 = push(f"Metadata-valid foil {prefix}", f"{domain} value: {entity} setting marked blue not confirmed as_of_1500000 as_of_2500000.", vf=1_000_000, vt=2_000_000, rev=rev)
            q(f"{entity} setting blue as_of_1500000", w1, foil=w2, suffix="a")
            q(f"{entity} setting blue as_of_2500000", w2, foil=w1, suffix="b")
            rationale = ["Adversarial metadata conflict: lexical witness and validity metadata disagree; hard filtering may suppress the semantically declared witness."]
            expected, harm = True, True
        else:
            if condition == "composition":
                entity_query = f"{entity}_unit"
                entity_source = f"{entity}Unit"
            else:
                entity_query, entity_source = entity, entity
            w1 = push(f"Early revision {prefix}", f"{domain} value: {entity_source} setting marked blue as_of_1500000 as_of_2500000.", vf=1_000_000, vt=2_000_000, rev=rev)
            w2 = push(f"Later revision {prefix}", f"{domain} value: {entity} setting marked blue as_of_1500000 as_of_2500000.", vf=2_000_000, vt=3_000_000, rev=rev)
            q(f"{entity_query} setting blue as_of_1500000", w1, foil=w2, suffix="a")
            q(f"{entity} setting blue as_of_2500000", w2, foil=w1, suffix="b")
            rationale = ["Two versions have identical query-visible text but non-overlapping valid-time intervals and one shared revision group; explicit as_of timestamps select the acceptable version."]
            expected, harm = condition in ("opportunity", "composition"), False
        if condition != "negative_control":
            # Candidates share every explicit query term; hard filtering must act before menu delivery.
            for i in range(26):
                when = 2_000_000 if i % 2 == 0 else 1_000_000
                push(f"Competing revision {prefix} {i:02d}", f"{domain} value: {entity} setting marked blue as_of_1500000 as_of_2500000 receipt{i:02d}.", vf=when, vt=when + 1_000_000, rev=rev)
        return passages, queries, {"family_id": family, "pair_group_id": pair, "mechanism": mech[0], "mechanism_name": mech[1], "condition": condition, "group_axis": axis, "novelty_stratum": novelty, "rationale": rationale, "expected_activation": expected, "expected_help": expected and not harm, "expected_harm": harm, "boundary": None}

    # M06.2: stale cues should demote current-query distractors, but stand down on history asks.
    if mech[0] == "M06.2":
        entity = f"gateway{world_no:03d}_{family_no:02d}"
        if condition == "negative_control":
            w1 = push(f"Literal {prefix}", f"{domain} state: {entity} status active.")
            w2 = push(f"Literal pair {prefix}", f"{domain} state: {entity} status paused.")
            q(f"{entity} status active", w1, foil=w2, suffix="a")
            q(f"{entity} status paused", w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [entity, "status", "active"], axis, novelty, seed, count=26, text_prefix="Ordinary neighboring state")
            rationale = ["No stale cues or temporal language: M06.2 should remain neutral."]
            expected, harm = False, False
        elif condition == "adversarial":
            w1 = push(f"Superseded but required {prefix}", f"{domain} state: {entity} status active; superseded label is a stale annotation error.")
            w1["title"] = f"Superseded {w1['title']}"
            w2 = push(f"Current competitor {prefix}", f"{domain} state: {entity} status paused.")
            q(f"{entity} status active", w1, foil=w2, suffix="a")
            q(f"{entity} status paused", w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [entity, "status", "active"], axis, novelty, seed, count=26, text_prefix="Superseded competing state")
            rationale = ["Adversarial status-cue conflict: a required witness has a leading stale marker even though the synthetic ground truth says its claim is required."]
            expected, harm = True, True
        else:
            if condition == "composition":
                w1 = push(f"Current state {prefix}", f"{domain} state: {entity} status active as_of_10000000 as_of_1000000.", vf=5_000_000, vt=20_000_000, rev=f"rev-{prefix}")
                w2 = push(f"Historical state {prefix}", f"{domain} state: {entity} status retired in history; active flag was not adopted and entry was superseded as_of_10000000 as_of_1000000.", vf=0, vt=5_000_000, rev=f"rev-{prefix}", stale=True)
            else:
                w1 = push(f"Current state {prefix}", f"{domain} state: {entity} status active.")
                w2 = push(f"Historical state {prefix}", f"{domain} state: {entity} status retired in history; active flag was not adopted and entry was superseded.", stale=True)
            w2["title"] = f"Superseded {w2['title']}"
            if condition == "composition":
                q(f"{entity} status active as_of_10000000", w1, foil=w2, suffix="a")
                q(f"history {entity} status retired as_of_1000000", w2, foil=w1, suffix="b")
            else:
                q(f"{entity} status active", w1, foil=w2, suffix="a")
                q(f"history {entity} status retired", w2, foil=w1, suffix="b")
            add_decoys(passages, pid0, prefix, [entity, "status", "active"], axis, novelty, seed, count=26, text_prefix="Superseded current-looking neighbor")
            rationale = ["Current query should demote stale-marker competitors; paired historical query contains `history` and requires the stale passage to be retained (M06.2 standdown)."]
            expected, harm = condition in ("opportunity", "composition"), condition == "composition"
        return passages, queries, {"family_id": family, "pair_group_id": pair, "mechanism": mech[0], "mechanism_name": mech[1], "condition": condition, "group_axis": axis, "novelty_stratum": novelty, "rationale": rationale, "expected_activation": expected, "expected_help": expected and not harm, "expected_harm": harm, "boundary": None}

    raise ValueError(f"unknown mechanism {mech[0]}")


def build(seed: int):
    worlds, opportunity_rows = [], []
    group_counts, novelty_counts, cell_counts = Counter(), Counter(), Counter()
    world_iter = list(world_layout())
    for world_no, (axis, novelty, local) in enumerate(world_iter, 1):
        group_counts[axis] += 1
        novelty_counts[novelty] += 1
        cell_counts[(axis, novelty)] += 1
        packet_passages, packet_queries = [], []
        for mi, mech in enumerate(MECHANISMS):
            condition = CONDITIONS[(world_no - 1 + mi) % len(CONDITIONS)]
            ps, qs, opportunity = family_data(world_no, mi + 1, mech, condition, axis, novelty, local)
            packet_passages.extend(ps)
            packet_queries.extend(qs)
            opportunity_rows.append(opportunity)
        packet = {
            "schema": "genesis_gen.atlas_packet/v1",
            "packet_id": f"PACKET-DEV-V02-{world_no:03d}",
            "exposure_status": "DEVELOPMENTAL_SYNTHETIC_MECHANISM_DISCRIMINATION",
            "depths": [24, 32],
            "primary_depth": 24,
            "item_budget": 24,
            "byte_budget": 32768,
            "token_budget": 1500,
            "multi_field": True,
            "passages": packet_passages,
            "queries": packet_queries,
        }
        worlds.append({
            "world_id": f"WORLD-DEV-V02-{world_no:03d}",
            "generator_template_id": f"TPL-DEV-V02-{world_no:03d}-{axis}-{novelty}",
            "group_axis": axis,
            "novelty_stratum": novelty,
            "packet": packet,
        })
    bundle = {
        "schema": "genesis_gen.gen04_track1_world_bundle/v1",
        "independent_of_gen00_to_gen03": True,
        "no_passive_enrichment_applied": True,
        "worlds": worlds,
    }
    bundle_bytes = (json.dumps(bundle, ensure_ascii=False, indent=2) + "\n").encode()
    manifest = {
        "schema": "genesis_gen.gen04_dev_v02_mechanism_opportunity_manifest/v1",
        "seed": seed,
        "constructed_without_v02_contender_outputs": True,
        "known_exposure": "The coordinator reviewed V01 aggregate and case-level diagnostics. V02 is developmental, not an independent qualification set; V02 case construction used no V02 contender outputs or measured advantage.",
        "condition_assignment": "condition=(world_index_zero_based + mechanism_index_zero_based) mod 5; 24 cases per mechanism-condition across 120 worlds",
        "pair_contract": "Each family has two query variants in one world and one family_id; witness alternatives are frozen before execution. Pair members are counterfactual/contrastive diagnostics, not independent samples.",
        "mechanisms": [
            {"id": mid, "name": name, "arms_that_contain_it": arms}
            for (mid, name), arms in zip(MECHANISMS, [
                ["OPT-DEV-POOLED", "OPT-GEN", "OPT-DEV-POOLED+META", "OPT-GEN+META"],
                ["OPT-DEV-POOLED", "OPT-GEN", "OPT-DEV-POOLED+META", "OPT-GEN+META"],
                ["OPT-GEN", "OPT-GEN+META"],
                ["OPT-DEV-ORD+META", "OPT-DEV-POOLED+META", "OPT-GEN+META"],
                ["OPT-DEV-POOLED", "OPT-GEN"],
            ])
        ],
        "condition_definitions": {
            "opportunity": "Construction includes the exact precondition for a frozen mechanism to improve the expected evidence outcome.",
            "negative_control": "Lexically sufficient or non-triggering case; the mechanism should be neutral and preserve the exact result.",
            "adversarial": "Cue/metadata/role collision where the mechanism could demote or promote the wrong evidence; harm is explicitly measured.",
            "composition": "At least two frozen mechanism triggers co-occur; attribution is interaction-level unless the frozen arm contrast identifies a component.",
            "unavailable_boundary": "Query-specific answer is absent; no retrieval mechanism can recover it and no complete set is labeled.",
        },
        "opportunity_rows": opportunity_rows,
        "counts": {
            "worlds": len(worlds),
            "queries": sum(len(w["packet"]["queries"]) for w in worlds),
            "families": len(opportunity_rows),
            "passages": sum(len(w["packet"]["passages"]) for w in worlds),
            "group_marginals": dict(group_counts),
            "novelty_marginals": dict(novelty_counts),
            "crossed_cells": {f"{g}x{n}": cell_counts[(g, n)] for g in GROUPS for n in NOVELTIES},
            "queries_per_world": 10,
            "families_per_world": 5,
        },
        "estimand_notice": "Developmental diagnostic composition is mechanism-stratified and intentionally opportunity-enriched; target-cell H1/H2 describe this designed cohort only and are not population estimates.",
        "limitations": [
            "All five mechanism opportunity families appear in every world; paired queries are clustered and not independent.",
            "Frozen arms are bundled rather than factorial. Only the GEN-versus-POOLED contrast isolates addition of M05.2; other mechanism effects remain partially confounded.",
            "Track II is deferred; no human or AI annotation is used.",
            "No contender output, ranking, or performance advantage is used in cohort generation.",
        ],
    }
    return bundle_bytes, manifest


def main():
    global BASE_SEED
    parser = argparse.ArgumentParser()
    parser.add_argument("--out-dir", required=True, type=Path)
    parser.add_argument("--seed", required=True, type=int)
    args = parser.parse_args()
    BASE_SEED = args.seed
    args.out_dir.mkdir(parents=True, exist_ok=True)
    bundle_bytes, manifest = build(args.seed)
    bundle_path = args.out_dir / "track1_bundle.json"
    bundle_path.write_bytes(bundle_bytes)
    manifest["track1_bundle_sha256"] = digest(bundle_bytes)
    manifest["track1_bundle_bytes"] = len(bundle_bytes)
    manifest_bytes = (json.dumps(manifest, ensure_ascii=False, indent=2) + "\n").encode()
    (args.out_dir / "mechanism_opportunity_manifest.json").write_bytes(manifest_bytes)
    receipt = {
        "schema": "genesis_gen.gen04_dev_v02_construction_receipt/v1",
        "run_id": "gen04-dev-v02-mechanism-discrimination-20261129",
        "disposition": "DEVELOPMENTAL_SYNTHETIC_KNOWN_EXPOSURE_NOT_INDEPENDENT_QUALIFICATION",
        "construction_seed": args.seed,
        "generator": "experiments/genesis-gen-04/developmental-v02/generate_cohort.py",
        "generator_sha256": digest(Path(__file__).read_bytes()),
        "track1_bundle_path": str(bundle_path),
        "track1_bundle_sha256": digest(bundle_bytes),
        "track1_bundle_bytes": len(bundle_bytes),
        "opportunity_manifest_sha256": digest(manifest_bytes),
        "counts": manifest["counts"],
        "group_axis_definitions": {k: AXIS_DESCRIPTIONS[k] for k in GROUPS},
        "novelty_definitions": {k: AXIS_DESCRIPTIONS[k] for k in NOVELTIES},
        "construction_boundary": "Synthetic inputs only. No protected holdout, no external source corpus, no contender result access during generation.",
    }
    receipt_bytes = (json.dumps(receipt, ensure_ascii=False, indent=2) + "\n").encode()
    (args.out_dir / "construction_receipt.json").write_bytes(receipt_bytes)
    print(json.dumps({"counts": receipt["counts"], "bundle_sha256": receipt["track1_bundle_sha256"], "manifest_sha256": receipt["opportunity_manifest_sha256"], "receipt_sha256": digest(receipt_bytes)}, indent=2))


if __name__ == "__main__":
    main()
