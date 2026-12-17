"""Conservative public-evidence identity fusion for Chimera First Light.

The resolver keeps every candidate. It selects only when an exact public
text pattern, an admitted direction/type-compatible graph relation, and the
candidate-conditioned G-reasoner ranking agree on one candidate-target pair.
G-reasoner values are treated as raw ranking evidence, never probabilities.
"""

from __future__ import annotations

import re
from collections import defaultdict
from typing import Any, Iterable


PREDICATE_QUERY_CUES: dict[str, set[str]] = {
    "located_in": {"located", "location", "city", "where", "situated", "in"},
    "works_for": {"work", "works", "working", "employ", "employs", "employed", "employee"},
    "lives_in": {"live", "lives", "living", "resides", "home", "where", "city"},
    "born_in": {"born", "birth", "where", "city", "country"},
    "headquartered_in": {"headquartered", "headquarters", "based", "city", "where"},
}

PREDICATE_TEXT_CUES: dict[str, tuple[str, ...]] = {
    # Do not treat a bare preposition as entity-to-location binding. For example,
    # "Alice works for Acme in Paris" does not uniquely state that Acme is in Paris.
    "located_in": ("located in", "situated in", "based in"),
    "works_for": ("works for", "work for", "employs", "employed by"),
    "lives_in": ("lives in", "resides in", "living in"),
    "born_in": ("born in",),
    "headquartered_in": ("headquartered in", "headquarters in", "based in"),
}


def _tokens(value: str) -> set[str]:
    return set(re.findall(r"[a-z0-9]+", value.casefold()))


def _spec_name(spec: dict[str, Any]) -> str:
    return str(spec.get("name", spec.get("predicate", ""))).strip().casefold().replace(" ", "_")


def _type_values(spec: dict[str, Any], key: str) -> set[str]:
    values = spec.get(key, [])
    return {str(value).casefold() for value in (values if isinstance(values, list) else [values])}


def _relation_intents(
    query: str,
    candidate_type: str,
    answer_types: Iterable[str],
    relation_specs: list[dict[str, Any]],
) -> list[tuple[str, str, str]]:
    query_tokens = _tokens(query)
    intents: list[tuple[str, str, str]] = []
    for spec in relation_specs:
        predicate = _spec_name(spec)
        predicate_tokens = set(predicate.split("_"))
        cues = PREDICATE_QUERY_CUES.get(predicate, predicate_tokens)
        if not (query_tokens & cues):
            continue
        heads = _type_values(spec, "head")
        tails = _type_values(spec, "tail")
        for answer_type in {str(value).casefold() for value in answer_types}:
            if candidate_type.casefold() in heads and answer_type in tails:
                intents.append((predicate, "forward", answer_type))
            elif candidate_type.casefold() in tails and answer_type in heads:
                intents.append((predicate, "reverse", answer_type))
    return sorted(set(intents))


def _document_index(documents: list[dict[str, Any]]) -> dict[tuple[str, str], bytes]:
    return {
        (str(row["source_id"]), str(row.get("revision", ""))): str(row["text"]).encode("utf-8")
        for row in documents
    }


def _sentence_bounds(text: bytes, start: int, end: int) -> tuple[int, int]:
    left = 0
    for marker in (b".", b"?", b"!", b"\n"):
        left = max(left, text.rfind(marker, 0, start) + 1)
    rights = [position for marker in (b".", b"?", b"!", b"\n")
              if (position := text.find(marker, end)) >= 0]
    right = min(rights) if rights else len(text)
    return left, right


def _span(node: dict[str, Any]) -> tuple[int, int]:
    value = node.get("span_bytes", {})
    return int(value.get("start", -1)), int(value.get("end", -1))


def _source_key(node: dict[str, Any]) -> tuple[str, str]:
    source = node.get("source", {})
    return str(source.get("source_id", "")), str(source.get("revision", ""))


def _node_span_is_exact(node: dict[str, Any], doc_bytes: dict[tuple[str, str], bytes]) -> bool:
    source_key = _source_key(node)
    text = doc_bytes.get(source_key)
    start, end = _span(node)
    name = str(node.get("name", "")).encode("utf-8")
    return bool(
        text is not None
        and start >= 0
        and end > start
        and end <= len(text)
        and text[start:end] == name
    )


def _claim_binds_exact_endpoints(
    claim: dict[str, Any],
    subject_node: dict[str, Any],
    object_node: dict[str, Any],
    doc_bytes: dict[tuple[str, str], bytes],
) -> bool:
    """Require claim evidence to bind both exact endpoint occurrences.

    Matching source IDs alone is insufficient: a claim about two other mentions
    in the same document must not be borrowed for the current candidate pair.
    """
    if not _node_span_is_exact(subject_node, doc_bytes) or not _node_span_is_exact(object_node, doc_bytes):
        return False
    expected = {
        (_source_key(subject_node), _span(subject_node)),
        (_source_key(object_node), _span(object_node)),
    }
    if len(expected) != 2:
        return False
    actual: set[tuple[tuple[str, str], tuple[int, int]]] = set()
    evidence = claim.get("evidence", [])
    if not isinstance(evidence, list):
        return False
    for row in evidence:
        if not isinstance(row, dict):
            continue
        source = row.get("source", {})
        span = row.get("span", {})
        if not isinstance(source, dict) or not isinstance(span, dict):
            continue
        try:
            key = (str(source.get("source_id", "")), str(source.get("revision", "")))
            bounds = (int(span.get("start", -1)), int(span.get("end", -1)))
        except (TypeError, ValueError):
            continue
        actual.add((key, bounds))
    return expected.issubset(actual)


def _ordered_relation_text(
    text: bytes,
    candidate: dict[str, Any],
    target: dict[str, Any],
    orientation: str,
) -> tuple[bool, str]:
    cand_start, cand_end = _span(candidate)
    target_start, target_end = _span(target)
    if min(cand_start, cand_end, target_start, target_end) < 0:
        return False, ""
    cand_sentence = _sentence_bounds(text, cand_start, cand_end)
    target_sentence = _sentence_bounds(text, target_start, target_end)
    if cand_sentence != target_sentence:
        return False, ""
    if orientation == "forward":
        if cand_start >= target_start:
            return False, ""
        between = text[cand_end:target_start]
    else:
        if target_start >= cand_start:
            return False, ""
        between = text[target_end:cand_start]
    return True, between.decode("utf-8", errors="replace").casefold()


def _relation_cue_match(predicate: str, between: str) -> str | None:
    cues = PREDICATE_TEXT_CUES.get(predicate, (predicate.replace("_", " "),))
    padded = f" {between.strip()} "
    for cue in cues:
        if f" {cue} " in padded:
            return cue
    return None


def public_text_matcher(
    *,
    query: str,
    candidates: list[dict[str, Any]],
    nodes: list[dict[str, Any]],
    documents: list[dict[str, Any]],
    answer_types: list[str],
    relation_specs: list[dict[str, Any]],
) -> dict[str, Any]:
    """Deterministic sentence-local relation-pattern baseline from public text."""

    doc_bytes = _document_index(documents)
    candidate_rows: list[dict[str, Any]] = []
    selected_pairs: list[tuple[int, str, str]] = []
    for candidate in candidates:
        candidate_index = int(candidate["node_index"])
        node = nodes[candidate_index]
        intents = _relation_intents(query, str(node.get("entity_type", "")), answer_types, relation_specs)
        matched: set[tuple[str, str]] = set()
        evidence: list[dict[str, str]] = []
        source_key = _source_key(node)
        source_text = doc_bytes.get(source_key)
        if source_text is not None:
            for target in nodes:
                if str(target.get("entity_type", "")).casefold() not in {x.casefold() for x in answer_types}:
                    continue
                if _source_key(target) != source_key or target["canonical_id"] == node["canonical_id"]:
                    continue
                for predicate, orientation, _answer_type in intents:
                    same_sentence, between = _ordered_relation_text(source_text, node, target, orientation)
                    cue = _relation_cue_match(predicate, between) if same_sentence else None
                    if cue is not None:
                        pair = (predicate, str(target["canonical_id"]))
                        matched.add(pair)
                        evidence.append({"predicate": predicate, "target_id": pair[1], "matched_cue": cue})
        ids = sorted({target_id for _predicate, target_id in matched})
        candidate_rows.append({
            "node_index": candidate_index,
            "canonical_id": str(node["canonical_id"]),
            "matched_target_ids": ids,
            "evidence": evidence,
        })
        selected_pairs.extend((candidate_index, predicate, target_id) for predicate, target_id in matched)

    candidate_ids = sorted({candidate for candidate, _predicate, _target in selected_pairs})
    unique_targets = {(candidate, target) for candidate, _predicate, target in selected_pairs}
    if len(candidate_ids) == 1 and len(unique_targets) == 1:
        selected_index = candidate_ids[0]
        status, reason = "SELECTED", "UNIQUE_LOCAL_TEXT_RELATION_PATTERN"
        selected_id = str(next(c["canonical_id"] for c in candidates if int(c["node_index"]) == selected_index))
    else:
        selected_id = None
        if len(candidate_ids) > 1 or len(unique_targets) > 1:
            status, reason = "DEFERRED", "MULTIPLE_OR_CONTRADICTORY_TEXT_MATCHES"
        else:
            status, reason = "DEFERRED", "NO_UNIQUE_LOCAL_TEXT_RELATION_PATTERN"
    return {
        "format": "CHIMERA_PUBLIC_TEXT_MATCH_V03",
        "status": status,
        "reason": reason,
        "selected_entity": selected_id,
        "candidates": candidate_rows,
        "score_semantics": "deterministic sentence-local pattern match; no hidden labels or model scores",
    }


def _gfm_features(
    candidate_index: int,
    supported_target_ids: set[str],
    nodes: list[dict[str, Any]],
    score_by_candidate: dict[int, list[float]],
    answer_types: list[str],
) -> dict[str, Any]:
    scores = score_by_candidate.get(candidate_index)
    node_index = {str(node["canonical_id"]): index for index, node in enumerate(nodes)}
    answer_indices = [index for index, node in enumerate(nodes)
                      if str(node.get("entity_type", "")).casefold() in {x.casefold() for x in answer_types}]
    if scores is None or len(scores) != len(nodes) or not answer_indices:
        return {
            "available": False,
            "supported_target_rank": None,
            "supported_target_margin_raw": None,
            "best_answer_target_id": None,
            "agrees_with_supported_target": False,
        }
    ranked = sorted(answer_indices, key=lambda index: (-float(scores[index]), str(nodes[index]["canonical_id"])))
    best_index = ranked[0]
    supported_indices = [node_index[target_id] for target_id in supported_target_ids if target_id in node_index]
    best_supported = max(supported_indices, key=lambda index: float(scores[index]), default=None)
    if best_supported is None:
        rank = None
        margin = None
        agrees = False
    else:
        rank = ranked.index(best_supported) + 1
        alternatives = [index for index in answer_indices if index not in supported_indices]
        margin = float(scores[best_supported]) - max((float(scores[index]) for index in alternatives), default=float("-inf"))
        if margin == float("inf"):
            margin = None
        agrees = best_index in supported_indices
    return {
        "available": True,
        "supported_target_rank": rank,
        "supported_target_margin_raw": margin,
        "best_answer_target_id": str(nodes[best_index]["canonical_id"]),
        "agrees_with_supported_target": agrees,
        "raw_scores_are_probabilities": False,
    }


def resolve_identity(
    *,
    query: str,
    candidates: list[dict[str, Any]],
    nodes: list[dict[str, Any]],
    claims: list[dict[str, Any]],
    documents: list[dict[str, Any]],
    answer_types: list[str],
    relation_specs: list[dict[str, Any]],
    candidate_conditioned_scores: list[dict[str, Any]],
    request_id_sha256: str,
    graph_snapshot_sha256: str,
) -> dict[str, Any]:
    """Select only a unique text/graph/GFM-supported identity; otherwise defer."""

    text_baseline = public_text_matcher(
        query=query, candidates=candidates, nodes=nodes, documents=documents,
        answer_types=answer_types, relation_specs=relation_specs,
    )
    doc_bytes = _document_index(documents)
    by_id = {str(node["canonical_id"]): node for node in nodes}
    score_by_candidate = {
        int(row["node_index"]): [float(value) for value in row["scores_raw_by_node"]]
        for row in candidate_conditioned_scores
    }
    per_candidate: list[dict[str, Any]] = []
    supported_candidates: list[tuple[int, str, set[str]]] = []
    global_contradiction = False
    direction_conflict = False
    intent_count = 0
    rejected_claim_evidence_count = 0

    for candidate in candidates:
        index = int(candidate["node_index"])
        node = nodes[index]
        candidate_id = str(node["canonical_id"])
        intents = _relation_intents(query, str(node.get("entity_type", "")), answer_types, relation_specs)
        intent_count += len(intents)
        correct_pairs: set[tuple[str, str]] = set()
        reverse_pairs: set[tuple[str, str]] = set()
        typed_pairs: set[tuple[str, str]] = set()
        confidences: list[float] = []
        graph_only_nonlocal_pairs: set[tuple[str, str]] = set()
        graph_only_local_pairs: set[tuple[str, str]] = set()
        for claim in claims:
            if (str(claim.get("admission", "")).casefold() not in {"admitted", "verified"}
                    or str(claim.get("polarity", "Positive")).casefold() != "positive"
                    or str(claim.get("modality", "Asserted")).casefold() != "asserted"):
                continue
            predicate = _spec_name({"name": claim.get("predicate", "")})
            subject = str(claim.get("subject", ""))
            object_id = str(claim.get("object", ""))
            subject_node, object_node = by_id.get(subject), by_id.get(object_id)
            if subject_node is None or object_node is None:
                continue
            if not _claim_binds_exact_endpoints(claim, subject_node, object_node, doc_bytes):
                rejected_claim_evidence_count += 1
                continue
            for intent_predicate, orientation, answer_type in intents:
                if predicate != intent_predicate:
                    continue
                if orientation == "forward":
                    if subject == candidate_id and str(object_node.get("entity_type", "")).casefold() == answer_type:
                        correct_pairs.add((predicate, object_id))
                        confidences.append(float(claim.get("score", 0.0)))
                        pair_candidate, pair_target = node, object_node
                    elif object_id == candidate_id and str(subject_node.get("entity_type", "")).casefold() == answer_type:
                        reverse_pairs.add((predicate, subject))
                        pair_candidate, pair_target = None, None
                    else:
                        pair_candidate, pair_target = None, None
                else:
                    if object_id == candidate_id and str(subject_node.get("entity_type", "")).casefold() == answer_type:
                        correct_pairs.add((predicate, subject))
                        confidences.append(float(claim.get("score", 0.0)))
                        pair_candidate, pair_target = node, subject_node
                    elif subject == candidate_id and str(object_node.get("entity_type", "")).casefold() == answer_type:
                        reverse_pairs.add((predicate, object_id))
                        pair_candidate, pair_target = None, None
                    else:
                        pair_candidate, pair_target = None, None
                if pair_candidate is not None and pair_target is not None:
                    source_key = _source_key(pair_candidate)
                    pair_text = doc_bytes.get(source_key)
                    if pair_text is not None and _source_key(pair_target) == source_key:
                        candidate_sentence = _sentence_bounds(pair_text, *_span(pair_candidate))
                        target_sentence = _sentence_bounds(pair_text, *_span(pair_target))
                        pair = (predicate, str(pair_target["canonical_id"]))
                        if candidate_sentence == target_sentence:
                            graph_only_local_pairs.add(pair)
                        else:
                            graph_only_nonlocal_pairs.add(pair)
        for claim in claims:
            subject, object_id = str(claim.get("subject", "")), str(claim.get("object", ""))
            subject_node, object_node = by_id.get(subject), by_id.get(object_id)
            if subject_node is None or object_node is None:
                continue
            if subject == candidate_id and str(object_node.get("entity_type", "")).casefold() in {x.casefold() for x in answer_types}:
                typed_pairs.add((str(claim.get("predicate", "")), object_id))
            elif object_id == candidate_id and str(subject_node.get("entity_type", "")).casefold() in {x.casefold() for x in answer_types}:
                typed_pairs.add((str(claim.get("predicate", "")), subject))

        text_row = next((row for row in text_baseline["candidates"] if int(row["node_index"]) == index), {})
        text_pairs = {
            (str(row.get("predicate", "")), str(row.get("target_id", "")))
            for row in text_row.get("evidence", [])
        }
        text_target_ids = set(str(value) for value in text_row.get("matched_target_ids", []))
        graph_target_ids = {target for _predicate, target in correct_pairs}
        matched_pairs = text_pairs & correct_pairs
        matched_target_ids = {target for _predicate, target in matched_pairs}
        graph_only_nonlocal_target_ids = {
            target for predicate, target in graph_only_nonlocal_pairs
            if (predicate, target) not in text_pairs
        }
        graph_only_local_target_ids = {
            target for predicate, target in graph_only_local_pairs
            if (predicate, target) not in text_pairs
        }
        eligible_target_ids = matched_target_ids | graph_only_nonlocal_target_ids
        if len(graph_target_ids) > 1 or len(text_target_ids) > 1:
            global_contradiction = True
        if text_target_ids and graph_target_ids and not (text_target_ids & graph_target_ids):
            global_contradiction = True
        if reverse_pairs and not correct_pairs:
            direction_conflict = True
        gfm = _gfm_features(index, eligible_target_ids, nodes, score_by_candidate, answer_types)
        candidate_output = {
            "node_index": index,
            "canonical_id": candidate_id,
            "name": str(node.get("name", "")),
            "entity_type": str(node.get("entity_type", "")),
            "query_relation_intents": [
                {"predicate": predicate, "orientation": orientation, "answer_type": answer_type}
                for predicate, orientation, answer_type in intents
            ],
            "public_text_target_ids": sorted(text_target_ids),
            "directed_graph_target_ids": sorted(graph_target_ids),
            "graph_only_nonlocal_target_ids": sorted(graph_only_nonlocal_target_ids),
            "graph_only_local_unsubstantiated_target_ids": sorted(graph_only_local_target_ids),
            "typed_graph_targets_any_predicate": sorted({target for _predicate, target in typed_pairs}),
            "matched_target_ids": sorted(matched_target_ids),
            "reverse_direction_target_ids": sorted({target for _predicate, target in reverse_pairs}),
            "admitted_claim_confidence_raw": confidences,
            "gfm": gfm,
            "has_contradictory_targets": len(graph_target_ids) > 1 or len(text_target_ids) > 1,
        }
        per_candidate.append(candidate_output)
        if matched_target_ids:
            supported_candidates.append((index, candidate_id, matched_target_ids))
        elif graph_only_nonlocal_target_ids:
            # A graph proposal can bridge distinct sentence spans only when its
            # evidence binds both exact endpoint mentions in the same document.
            supported_candidates.append((index, candidate_id, graph_only_nonlocal_target_ids))

    if len(candidates) == 1:
        status, reason = "SELECTED", "UNIQUE_PUBLIC_SURFACE_MATCH"
        selected_entity = str(candidates[0]["canonical_id"])
    elif global_contradiction:
        status, reason, selected_entity = "DEFERRED", "CONTRADICTORY_TARGET_EVIDENCE", None
    elif direction_conflict and not supported_candidates:
        status, reason, selected_entity = "DEFERRED", "RELATION_DIRECTION_CONFLICT", None
    elif len(supported_candidates) > 1:
        status, reason, selected_entity = "DEFERRED", "MULTIPLE_CANDIDATES_HAVE_RELATIONAL_SUPPORT", None
    elif len(supported_candidates) == 1:
        index, candidate_id, targets = supported_candidates[0]
        feature_row = per_candidate[[int(row["node_index"]) for row in per_candidate].index(index)]
        if len(targets) != 1:
            status, reason, selected_entity = "DEFERRED", "MULTIPLE_SUPPORTED_TARGETS", None
        elif not feature_row["gfm"]["available"]:
            status, reason, selected_entity = "DEFERRED", "MISSING_CANDIDATE_CONDITIONED_MODEL_EVIDENCE", None
        elif not feature_row["gfm"]["agrees_with_supported_target"]:
            status, reason, selected_entity = "DEFERRED", "GRAPH_MODEL_DISAGREES_WITH_SUPPORTED_TARGET", None
        else:
            status, reason, selected_entity = "SELECTED", "UNIQUE_PUBLIC_GRAPH_AND_GFM_AGREEMENT", candidate_id
    elif intent_count == 0:
        status, reason, selected_entity = "DEFERRED", "NO_QUERY_RELATION_INTENT", None
    elif any(row["graph_only_local_unsubstantiated_target_ids"] for row in per_candidate):
        status, reason, selected_entity = "DEFERRED", "SAME_SENTENCE_GRAPH_SUPPORT_NOT_TEXT_CORROBORATED", None
    elif any(row["directed_graph_target_ids"] for row in per_candidate):
        status, reason, selected_entity = "DEFERRED", "GRAPH_AND_TEXT_EVIDENCE_DO_NOT_AGREE", None
    elif any(row["public_text_target_ids"] for row in per_candidate):
        status, reason, selected_entity = "DEFERRED", "TEXT_ONLY_SUPPORT", None
    else:
        status, reason, selected_entity = "DEFERRED", "INSUFFICIENT_RELATIONAL_EVIDENCE", None

    return {
        "format": "CHIMERA_IDENTITY_RESOLUTION_V03",
        "status": status,
        "reason": reason,
        "request_id_sha256": request_id_sha256,
        "graph_snapshot_sha256": graph_snapshot_sha256,
        "selected_entity": selected_entity,
        "retained_candidate_ids": [str(candidate["canonical_id"]) for candidate in candidates],
        "candidate_features": per_candidate,
        "rejected_claim_evidence_count": rejected_claim_evidence_count,
        "public_text_matcher": text_baseline,
        "decision_policy": (
            "Select a unique candidate only when query-compatible direction/type graph support is corroborated "
            "by an exact sentence-local relation cue, or when an exact-endpoint source-backed graph claim bridges "
            "distinct sentence spans in one document, and the candidate-conditioned G-reasoner ranks a supported "
            "answer-type target first. Same-sentence graph-only proposals cannot resolve identity. Otherwise "
            "retain all candidates and defer."
        ),
        "score_semantics": "G-reasoner values are raw, uncalibrated scores used only for within-request target ranking.",
    }
