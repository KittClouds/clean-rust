"""CPU-first GLiNER2 -> Qwen3 -> G-reasoner developmental vertical slice.

This is an engineering smoke path, not an accuracy evaluation. GLiNER JointIE
proposes source-linked relations; only claims above a declared development
cutoff enter the G-reasoner graph. Scores remain raw, uncalibrated values.
The graph is explicitly incomplete and ranked nodes are not truth claims.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import shutil
import time
from collections import deque
from dataclasses import replace
from pathlib import Path
from typing import Any

os.environ.setdefault("OMP_NUM_THREADS", "2")
os.environ.setdefault("MKL_NUM_THREADS", "2")

import torch

from .gfm_loader import load_g_reasoner
from .graph_adapter import (
    GraphInputs,
    direct_reference_scores,
    ranked_candidates,
    score_all_nodes,
    score_start_hypotheses,
)
from .identity_resolver import resolve_identity
from .qwen_encoder import Qwen3Encoder
from .resource_metrics import process_host_snapshot


GLINER_REVISION = "b5d42bf7dc7d01c40304ae4ed43c2f13c325a75b"
QWEN_REVISION = "97b0c614be4d77ee51c0cef4e5f07c00f9eb65b3"
GREASONER_REVISION = "a3a4ed2c62281e1c3e0551bd42f2072d9204674f"
DEFAULT_ENTITY_TYPES = ["person", "organization", "location"]
DEFAULT_RELATIONS = [
    {"name": "works_for", "head": ["person"], "tail": ["organization"]},
    {"name": "located_in", "head": ["organization"], "tail": ["location"]},
]


def _digest_id(*parts: str) -> str:
    h = hashlib.sha256(b"CHIMERA-NODE-V1\0")
    for part in parts:
        raw = part.encode("utf-8")
        h.update(len(raw).to_bytes(8, "little"))
        h.update(raw)
    return "e:" + h.hexdigest()


def _normal(value: str) -> str:
    return " ".join(value.casefold().split())


def _as_dict(value: Any) -> dict[str, Any]:
    if hasattr(value, "to_dict"):
        try:
            return value.to_dict(include_confidence=True, include_spans=True)
        except TypeError:
            return value.to_dict()
    if isinstance(value, dict):
        return value
    raise TypeError(f"expected a mapping-like extraction result, got {type(value).__name__}")


def _text_mentions(result: Any) -> list[dict[str, Any]]:
    """Flatten standalone GLiNER output without losing its label or span."""
    payload = _as_dict(result)
    entities = payload.get("entities", {})
    mentions: list[dict[str, Any]] = []
    if isinstance(entities, dict):
        for label, values in entities.items():
            for item in values if isinstance(values, list) else []:
                if isinstance(item, dict) and isinstance(item.get("text"), str):
                    mentions.append({"label": label, **item})
    elif isinstance(entities, list):
        mentions = [item for item in entities if isinstance(item, dict)]
    return mentions


def _utf8_span(text: str, start: int, end: int) -> tuple[int, int]:
    if start < 0 or end <= start or end > len(text):
        raise ValueError(f"invalid character span [{start}, {end}) for {len(text)} characters")
    return len(text[:start].encode("utf-8")), len(text[:end].encode("utf-8"))


def _source_revision(document: dict[str, Any]) -> str:
    revision = document.get("revision")
    if revision:
        return str(revision)
    return hashlib.sha256(document["text"].encode("utf-8")).hexdigest()


def _file_identity(path: Path) -> dict[str, Any]:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"path": str(path.resolve()), "bytes": path.stat().st_size, "sha256": digest.hexdigest()}


def _tensor_sha256(tensor: torch.Tensor) -> str:
    value = tensor.detach().to(device="cpu").contiguous()
    digest = hashlib.sha256()
    digest.update(str(value.dtype).encode("ascii"))
    digest.update(json.dumps(list(value.shape), separators=(",", ":")).encode("ascii"))
    digest.update(value.numpy().tobytes())
    return digest.hexdigest()


def _request_identity(query: str, question_embeddings: torch.Tensor) -> str:
    payload = {
        "query": query,
        "question_embedding_sha256": _tensor_sha256(question_embeddings),
    }
    encoded = json.dumps(payload, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(b"CHIMERA-REQUEST-V01\0" + encoded).hexdigest()


def _graph_snapshot_identity(inputs: GraphInputs) -> str:
    payload = {
        "canonical_node_ids": list(inputs.canonical_node_ids),
        "relation_texts": list(inputs.relation_texts),
        "node_features_sha256": _tensor_sha256(inputs.node_features),
        "relation_features_sha256": _tensor_sha256(inputs.relation_features),
        "edge_index_sha256": _tensor_sha256(inputs.edge_index),
        "edge_type_sha256": _tensor_sha256(inputs.edge_type),
    }
    encoded = json.dumps(payload, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(b"CHIMERA-GRAPH-SNAPSHOT-V01\0" + encoded).hexdigest()


def _model_artifact_identities(gliner: Path, qwen: Path, greasoner: Path) -> dict[str, Any]:
    return {
        "gliner": {
            "config": _file_identity(gliner / "config.json"),
            "weights": _file_identity(gliner / "model.safetensors"),
        },
        "qwen": {
            "config": _file_identity(qwen / "config.json"),
            "weights": _file_identity(qwen / "model.safetensors"),
            "tokenizer": _file_identity(qwen / "tokenizer.json"),
        },
        "greasoner": {
            "config": _file_identity(greasoner / "config.json"),
            "weights": _file_identity(greasoner / "model.pth"),
        },
    }


def _resource_snapshot(output_path: Path) -> dict[str, Any]:
    snapshot = process_host_snapshot()
    disk = shutil.disk_usage(output_path.parent)
    snapshot["output_volume_free_bytes"] = disk.free
    return snapshot


def _compare_native_entities(
    native_payload: dict[str, Any] | None,
    documents: list[dict[str, Any]],
    extractions: list[dict[str, Any]],
) -> dict[str, Any]:
    if native_payload is None:
        return {"status": "UNAVAILABLE_NOT_BUILT", "matched": None, "joint_only": None, "native_only": None}
    reports = []
    aggregate_matched = aggregate_joint_only = aggregate_native_only = 0
    by_source = {str(row.get("source_id")): row for row in native_payload.get("documents", [])}
    for document, result in zip(documents, extractions, strict=True):
        source_id = str(document["source_id"])
        native_row = by_source.get(source_id, {})
        native_values = set()
        for occurrence in native_row.get("occurrences", []):
            span = occurrence.get("span", {})
            type_hypotheses = occurrence.get("type_hypotheses", [])
            label = type_hypotheses[0].get("label", "") if type_hypotheses else ""
            native_values.add((str(occurrence.get("surface", "")), int(span.get("start", -1)),
                               int(span.get("end", -1)), str(label)))
        joint_values = set()
        text = document["text"]
        for entity in result.get("entities", []):
            byte_start, byte_end = _utf8_span(text, int(entity["start"]), int(entity["end"]))
            joint_values.add((str(entity["text"]), byte_start, byte_end, str(entity["type"])))
        matched = len(native_values & joint_values)
        joint_only = len(joint_values - native_values)
        native_only = len(native_values - joint_values)
        aggregate_matched += matched
        aggregate_joint_only += joint_only
        aggregate_native_only += native_only
        reports.append({"source_id": source_id, "matched": matched, "joint_only": joint_only,
                        "native_only": native_only})
    return {"status": "COMPARED", "documents": reports, "matched": aggregate_matched,
            "joint_only": aggregate_joint_only, "native_only": aggregate_native_only,
            "interpretation": "exact byte-span/type intersection; not an accuracy measure"}


def _extract_joint(joint: Any, document: dict[str, Any], schema: Any, config: Any) -> dict[str, Any]:
    result = joint.extract(document["text"], schema, config=config)
    payload = _as_dict(result)
    payload["feasible"] = bool(getattr(result, "feasible", True))
    return payload


def _build_projection(
    documents: list[dict[str, Any]],
    extracted: list[dict[str, Any]],
    admission_threshold: float,
) -> dict[str, Any]:
    nodes_by_id: dict[str, dict[str, Any]] = {}
    joint_ids: dict[tuple[int, str], str] = {}
    claims: list[dict[str, Any]] = []

    for doc_index, (document, result) in enumerate(zip(documents, extracted, strict=True)):
        text = document["text"]
        source_id = str(document["source_id"])
        revision = _source_revision(document)
        local_to_id: dict[str, str] = {}
        for entity in result.get("entities", []):
            if not isinstance(entity, dict):
                continue
            start, end = int(entity["start"]), int(entity["end"])
            byte_start, byte_end = _utf8_span(text, start, end)
            surface = str(entity["text"])
            if text[start:end] != surface:
                raise ValueError(f"JointIE span does not reproduce {surface!r} in {source_id}")
            local_id = str(entity["id"])
            entity_type = str(entity["type"])
            canonical = _digest_id(source_id, revision, str(byte_start), str(byte_end), surface, entity_type)
            local_to_id[local_id] = canonical
            joint_ids[(doc_index, local_id)] = canonical
            nodes_by_id[canonical] = {
                "canonical_id": canonical,
                "name": surface,
                "entity_type": entity_type,
                "description": None,
                "embedding_text": f"name: {surface}\ntype: {entity_type}",
                "source": {"source_id": source_id, "revision": revision},
                "span_bytes": {"start": byte_start, "end": byte_end},
                "joint_entity_id": local_id,
                "joint_score": entity.get("confidence"),
            }

        for relation in result.get("relations", []):
            if not isinstance(relation, dict):
                continue
            subject = local_to_id.get(str(relation.get("head")))
            object_ = local_to_id.get(str(relation.get("tail")))
            if subject is None or object_ is None:
                raise ValueError("JointIE relation endpoint has no entity in its source result")
            score = float(relation.get("confidence", 0.0))
            admission = "Admitted" if score >= admission_threshold else "Proposed"
            source_ref = {"source_id": source_id, "revision": revision}
            subject_node, object_node = nodes_by_id[subject], nodes_by_id[object_]
            claims.append(
                {
                    "subject": subject,
                    "predicate": str(relation["type"]),
                    "object": object_,
                    "polarity": "Positive",
                    "modality": "Asserted",
                    "admission": admission,
                    "score": score,
                    "evidence": [
                        {
                            "source": source_ref,
                            "span": subject_node["span_bytes"],
                            "occurrence": None,
                        },
                        {
                            "source": source_ref,
                            "span": object_node["span_bytes"],
                            "occurrence": None,
                        },
                    ],
                    "model": {
                        "family": "fastino/gliner2.5-small-v1-joint-ie",
                        "revision": GLINER_REVISION,
                        "schema_revision": "chimera-joint-schema-v01",
                    },
                }
            )

    nodes = sorted(nodes_by_id.values(), key=lambda node: node["canonical_id"])
    admitted = [claim for claim in claims if claim["admission"] in ("Admitted", "Verified")]
    predicates = sorted({claim["predicate"] for claim in admitted})
    relations = [
        {"predicate": name, "inverse": False, "embedding_text": f"name: {name}"}
        for name in predicates
    ] + [
        {"predicate": name, "inverse": True, "embedding_text": f"name: inverse_{name}"}
        for name in predicates
    ]
    node_index = {node["canonical_id"]: i for i, node in enumerate(nodes)}
    relation_index = {name: i for i, name in enumerate(predicates)}
    relation_count = len(predicates)
    edges: list[dict[str, Any]] = []
    for claim_index, claim in enumerate(claims):
        if claim["admission"] not in ("Admitted", "Verified"):
            continue
        direct = relation_index[claim["predicate"]]
        source, target = node_index[claim["subject"]], node_index[claim["object"]]
        edges.append(
            {"source": source, "target": target, "relation": direct,
             "claim_index": claim_index, "origin": "ExplicitClaim"}
        )
        edges.append(
            {"source": target, "target": source, "relation": direct + relation_count,
             "claim_index": claim_index, "origin": "SyntheticInverse"}
        )
    edges.sort(key=lambda edge: (edge["source"], edge["target"], edge["relation"], edge["claim_index"]))
    return {"nodes": nodes, "relations": relations, "edges": edges, "claims": claims}


def _native_mention_set(native_payload: dict[str, Any] | None, source_id: str) -> set[tuple[str, int, int, str]]:
    if not native_payload:
        return set()
    for document in native_payload.get("documents", []):
        if str(document.get("source_id")) != source_id:
            continue
        output: set[tuple[str, int, int, str]] = set()
        for item in document.get("occurrences", []):
            span = item.get("span", {})
            output.add((str(item.get("surface", "")), int(span.get("start", -1)),
                        int(span.get("end", -1)), str(item.get("type_hypotheses", [{}])[0].get("label", ""))))
        return output
    return set()


def _start_matches(
    query_mentions: list[dict[str, Any]],
    nodes: list[dict[str, Any]],
    start_surface: str | None,
) -> tuple[list[int], list[dict[str, Any]]]:
    surfaces = {_normal(str(item.get("text", ""))) for item in query_mentions}
    if start_surface:
        normalized = _normal(start_surface)
        if normalized not in {_normal(text) for text in (str(item.get("text", "")) for item in query_mentions)}:
            raise ValueError("declared start_surface was not extracted from the public query")
        surfaces = {normalized}
    matches = [i for i, node in enumerate(nodes) if _normal(node["name"]) in surfaces]
    candidates = [
        {"node_index": index, "canonical_id": nodes[index]["canonical_id"],
         "name": nodes[index]["name"], "entity_type": nodes[index]["entity_type"]}
        for index in matches
    ]
    if not matches:
        raise ValueError("query entity extraction found no exact public surface match in the document graph")
    return matches, candidates


def _answer_type_hints(query: str, entity_types: list[str], declared: list[str] | None) -> dict[str, Any]:
    if declared is not None:
        unknown = sorted(set(declared) - set(entity_types))
        if unknown:
            raise ValueError(f"declared answer_types are not in entity_types: {unknown}")
        return {"types": sorted(set(declared)), "source": "input_schema", "used_for_filtering": bool(declared)}
    folded = f" {query.casefold().replace('_', ' ')} "
    found = [
        kind for kind in entity_types
        if f" {kind.casefold().replace('_', ' ')} " in folded
    ]
    return {"types": sorted(set(found)), "source": "exact_public_type_mention",
            "used_for_filtering": bool(found)}


def _identity_groups(nodes: list[dict[str, Any]]) -> list[dict[str, Any]]:
    groups: dict[tuple[str, str], list[dict[str, Any]]] = {}
    for node in nodes:
        key = (_normal(node["name"]), node["entity_type"])
        groups.setdefault(key, []).append(node)
    return [
        {
            "normalized_surface": key[0],
            "entity_type": key[1],
            "status": "AMBIGUOUS_IDENTITY_CANDIDATES" if len(values) > 1 else "SINGLE_OBSERVATION",
            "canonical_ids": [node["canonical_id"] for node in values],
            "occurrences": [
                {"source": node["source"], "span_bytes": node["span_bytes"],
                 "canonical_id": node["canonical_id"]}
                for node in values
            ],
            "merged": False,
        }
        for key, values in sorted(groups.items())
    ]


def _classify_request(model_path: Path, query: str) -> dict[str, Any]:
    from gliner2.classification import ClassificationSchema, Classifier

    labels = ["relational_query", "entity_lookup", "attribute_query", "other"]
    classifier = Classifier.from_pretrained(str(model_path), local_files_only=True, device="cpu")
    schema = ClassificationSchema().single("request_type", labels)
    result = classifier.classify(query, schema)
    payload = _as_dict(result)
    del classifier
    return {
        "status": "OBSERVER_OUTPUT",
        "model_revision": GLINER_REVISION,
        "schema_revision": "chimera-request-type-v01",
        "labels": labels,
        "result": payload,
        "used_for_routing": False,
        "scores_are_calibrated": False,
    }


def _support_path(start_nodes: set[int], target: int, edges: list[dict[str, Any]], max_hops: int = 6) -> list[dict[str, Any]] | None:
    adjacency: dict[int, list[dict[str, Any]]] = {}
    for edge in edges:
        adjacency.setdefault(edge["source"], []).append(edge)
    queue = deque((start, []) for start in sorted(start_nodes))
    visited = set(start_nodes)
    while queue:
        node, path = queue.popleft()
        if node == target:
            return path
        if len(path) >= max_hops:
            continue
        for edge in sorted(adjacency.get(node, []), key=lambda item: (item["target"], item["relation"])):
            if edge["target"] not in visited:
                visited.add(edge["target"])
                queue.append((edge["target"], path + [edge]))
    return None


def _run(args: argparse.Namespace) -> dict[str, Any]:
    torch.set_num_threads(2)
    try:
        torch.set_num_interop_threads(2)
    except RuntimeError:
        pass
    if args.device != "cpu":
        raise ValueError("first-light is CPU-only until an explicit nonconflicting GPU allocation is recorded")
    resource_start = _resource_snapshot(args.output)
    payload = json.loads(args.input.read_text(encoding="utf-8"))
    artifact_identities = _model_artifact_identities(args.gliner_model, args.qwen_model, args.grease_model)
    native_payload = json.loads(args.native_extraction.read_text(encoding="utf-8")) if args.native_extraction else None
    query = str(payload["query"])
    documents = payload["documents"]
    if not documents or any(not row.get("text") or not row.get("source_id") for row in documents):
        raise ValueError("input needs nonempty source_id and text for each document")
    entity_types = payload.get("entity_types", DEFAULT_ENTITY_TYPES)
    relation_specs = payload.get("relations", DEFAULT_RELATIONS)
    threshold = float(payload.get("relation_admission_threshold", 0.5))
    if not 0 <= threshold <= 1:
        raise ValueError("relation_admission_threshold must be within [0,1]")

    from gliner2.joint_ie import JointIE, JointIEConfig

    started = time.perf_counter()
    joint = JointIE.from_pretrained(args.gliner_model, local_files_only=True, device="cpu")
    schema = joint.create_schema().entities(entity_types)
    for relation in relation_specs:
        schema.relation(
            relation["name"], relation["head"], relation["tail"],
            description=relation.get("description"),
            candidate_threshold=float(relation.get("candidate_threshold", 0.05)),
            unique_head=bool(relation.get("unique_head", False)),
        )
    if payload.get("no_self_loops", False):
        schema.no_self_loops()
    config = JointIEConfig(optimizer="beam", beam_size=32, include_confidence=True, include_spans=True)
    joint_started = time.perf_counter()
    extractions = [_extract_joint(joint, document, schema, config) for document in documents]
    joint_ms = (time.perf_counter() - joint_started) * 1000.0
    query_entity_result = joint.model.extract_entities(
        query, entity_types, threshold=0.5, include_spans=True, include_confidence=True
    )
    query_mentions = _text_mentions(query_entity_result)
    native_query_mentions = []
    if native_payload is not None:
        native_query_mentions = [
            {"text": str(item.get("surface", "")), "label": str((item.get("type_hypotheses") or [{}])[0].get("label", "")),
             "score": (item.get("type_hypotheses") or [{}])[0].get("score")}
            for item in native_payload.get("query_occurrences", [])
        ]
    projection = _build_projection(documents, extractions, threshold)
    joint_checkpoint_path = args.output.with_name(args.output.stem + ".jointie-stage.json")
    joint_checkpoint_path.parent.mkdir(parents=True, exist_ok=True)
    joint_checkpoint_path.write_text(
        json.dumps(
            {
                "format": "CHIMERA_JOINTIE_STAGE_V01",
                "model": f"fastino/gliner2.5-small-v1@{GLINER_REVISION}",
                "query_entities": query_mentions,
                "document_outputs": [
                    {"source_id": str(document["source_id"]),
                     "revision": _source_revision(document),
                     "result": extraction}
                    for document, extraction in zip(documents, extractions, strict=True)
                ],
                "graph_candidates": projection,
                "graph_admission_threshold": threshold,
                "raw_scores_are_calibrated": False,
            },
            indent=2,
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    if not projection["nodes"] or not projection["relations"]:
        return {
            "format": "CHIMERA_FIRST_LIGHT_V06",
            "status": "NO_ADMITTED_GRAPH_TOPOLOGY",
            "classification": "synthetic engineering smoke; extractor diagnostic only",
            "qualification": "HOLD",
            "query": query,
            "identity": {
                "gliner_model": f"fastino/gliner2.5-small-v1@{GLINER_REVISION}",
                "device": "cpu",
                "model_artifacts": artifact_identities,
            },
            "jointie_document_outputs": [
                {"source_id": str(document["source_id"]), "revision": _source_revision(document),
                 "text": document["text"], "result": extraction}
                for document, extraction in zip(documents, extractions, strict=True)
            ],
            "query_entities": query_mentions,
            "graph_candidates": projection,
            "jointie_stage_receipt": str(joint_checkpoint_path.resolve()),
            "qwen_loaded": False,
            "greasoner_loaded": False,
            "reason": "no nodes or no admitted relation predicates were available for graph reasoning",
            "claims_are_truth": False,
            "scores_are_calibrated": False,
        }
    start_evidence = native_query_mentions or query_mentions
    start_indices, start_candidates = _start_matches(start_evidence, projection["nodes"], payload.get("start_surface"))
    del joint

    classification_started = time.perf_counter()
    try:
        request_classification = _classify_request(args.gliner_model, query)
    except Exception as exc:
        request_classification = {
            "status": "OBSERVER_ERROR", "error_type": type(exc).__name__, "error": str(exc),
            "used_for_routing": False,
        }
    classification_ms = (time.perf_counter() - classification_started) * 1000.0

    qwen_started = time.perf_counter()
    qwen = Qwen3Encoder(args.qwen_model, device="cpu")
    node_vectors = qwen.encode([node["embedding_text"] for node in projection["nodes"]], is_query=False)
    relation_vectors = qwen.encode([relation["embedding_text"] for relation in projection["relations"]], is_query=False)
    question_vector = qwen.encode([query], is_query=True)
    qwen_ms = (time.perf_counter() - qwen_started) * 1000.0

    edge_index = torch.tensor(
        [[edge["source"] for edge in projection["edges"]],
         [edge["target"] for edge in projection["edges"]]], dtype=torch.long
    ) if projection["edges"] else torch.empty((2, 0), dtype=torch.long)
    edge_type = torch.tensor([edge["relation"] for edge in projection["edges"]], dtype=torch.long)
    start_mask = torch.zeros((1, len(projection["nodes"])), dtype=torch.float32)
    start_mask[0, start_indices] = 1.0
    graph_inputs = GraphInputs(
        node_features=node_vectors,
        relation_features=relation_vectors,
        edge_index=edge_index,
        edge_type=edge_type,
        question_embeddings=question_vector,
        start_nodes_mask=start_mask,
        canonical_node_ids=[node["canonical_id"] for node in projection["nodes"]],
        relation_texts=[relation["embedding_text"] for relation in projection["relations"]],
    )

    gfm_started = time.perf_counter()
    reasoner = load_g_reasoner(
        model_dir=args.grease_model,
        gfm_rag_source=args.gfm_source,
        device="cpu",
        portable_aggregation=True,
    )
    scores = score_all_nodes(reasoner, graph_inputs)
    identity_hypothesis_started = time.perf_counter()
    candidate_conditioned_scores = (
        score_start_hypotheses(reasoner, graph_inputs, start_indices)
        if len(start_indices) > 1 else []
    )
    identity_hypothesis_ms = (time.perf_counter() - identity_hypothesis_started) * 1000.0
    reference_scores = direct_reference_scores(reasoner, graph_inputs)
    exact_adapter_parity = torch.equal(scores, reference_scores)
    max_adapter_deviation = float(torch.max(torch.abs(scores - reference_scores)).item())
    if not exact_adapter_parity:
        raise RuntimeError(
            f"G-reasoner adapter/direct-reference mismatch; max absolute deviation={max_adapter_deviation}"
        )
    gfm_ms = (time.perf_counter() - gfm_started) * 1000.0
    ranking = ranked_candidates(scores, graph_inputs.canonical_node_ids)[0]
    conditioned_by_index = {item["node_index"]: item for item in candidate_conditioned_scores}
    identity_hypotheses = {
        "format": "CHIMERA_IDENTITY_HYPOTHESES_V01",
        "status": "AMBIGUOUS_NO_AUTOMATIC_RESOLUTION" if len(start_indices) > 1 else "UNIQUE_PUBLIC_SURFACE_MATCH",
        "request_id_sha256": _request_identity(query, graph_inputs.question_embeddings),
        "graph_snapshot_sha256": _graph_snapshot_identity(graph_inputs),
        "public_surface": payload.get("start_surface"),
        "resolution": "NONE",
        "selected_entity": None,
        "union_start_node_indices": list(start_indices),
        "union_start_mask_scores_raw_by_node": scores[0].detach().to(device="cpu", dtype=torch.float32).tolist(),
        "union_start_mask_ranking": [
            {"canonical_node_id": node_id, "score_raw": score} for node_id, score in ranking
        ],
        "candidates": [
            {
                **candidate,
                "conditioned_scores_raw_by_node": conditioned_by_index.get(candidate["node_index"], {}).get(
                    "scores_raw_by_node"
                ),
                "conditioned_ranking": conditioned_by_index.get(candidate["node_index"], {}).get("ranking"),
            }
            for candidate in start_candidates
        ],
        "score_semantics": (
            "Conditional raw G-reasoner node scores under one candidate start node; not probabilities, "
            "not calibrated identity evidence, and not an automatic resolution rule."
        ),
    }
    answer_hints = _answer_type_hints(query, entity_types, payload.get("answer_types"))
    identity_resolution_started = time.perf_counter()
    request_id = _request_identity(query, graph_inputs.question_embeddings)
    graph_snapshot_id = _graph_snapshot_identity(graph_inputs)
    identity_resolution = resolve_identity(
        query=query,
        candidates=start_candidates,
        nodes=projection["nodes"],
        claims=projection["claims"],
        documents=documents,
        answer_types=answer_hints["types"],
        relation_specs=relation_specs,
        candidate_conditioned_scores=candidate_conditioned_scores,
        request_id_sha256=request_id,
        graph_snapshot_sha256=graph_snapshot_id,
    )

    feedback_start_indices = list(start_indices)
    feedback_scores = scores
    feedback_parity = {
        "status": "PASS_EXACT",
        "bitwise_equal": True,
        "max_absolute_deviation": 0.0,
        "reference": "union-mask direct-reference parity reused",
    }
    feedback_additional_forward = False
    if identity_resolution["status"] == "SELECTED":
        selected_id = identity_resolution["selected_entity"]
        selected_index = next(
            index for index, node in enumerate(projection["nodes"])
            if node["canonical_id"] == selected_id
        )
        feedback_start_indices = [selected_index]
        if set(start_indices) != {selected_index}:
            selected_mask = torch.zeros_like(start_mask)
            selected_mask[0, selected_index] = 1.0
            selected_inputs = replace(graph_inputs, start_nodes_mask=selected_mask)
            selected_scores = score_all_nodes(reasoner, selected_inputs)
            selected_reference = direct_reference_scores(reasoner, selected_inputs)
            selected_parity = torch.equal(selected_scores, selected_reference)
            selected_deviation = float(torch.max(torch.abs(selected_scores - selected_reference)).item())
            if not selected_parity:
                raise RuntimeError(
                    f"identity-feedback G-reasoner parity mismatch; max absolute deviation={selected_deviation}"
                )
            feedback_scores = selected_scores
            feedback_parity = {
                "status": "PASS_EXACT" if selected_parity else "FAIL",
                "bitwise_equal": selected_parity,
                "max_absolute_deviation": selected_deviation,
                "reference": "separately assembled PyG Data and direct GraphReasoner.forward call",
            }
            feedback_additional_forward = True
    feedback_ranking = ranked_candidates(feedback_scores, graph_inputs.canonical_node_ids)[0]
    feedback_node_by_id = {node["canonical_id"]: node for node in projection["nodes"]}
    identity_feedback = {
        "status": "SELECTED_START_RECOMPUTED" if identity_resolution["status"] == "SELECTED"
        else "UNRESOLVED_UNION_START_RETAINED",
        "selected_entity": identity_resolution["selected_entity"],
        "active_start_node_indices": feedback_start_indices,
        "start_mask_semantics": "single selected public identity" if identity_resolution["status"] == "SELECTED"
        else "all retained surface-match hypotheses; no candidate selected",
        "additional_gfm_forward": feedback_additional_forward,
        "adapter_reference_parity": feedback_parity,
        "final_ranked_nodes": [
            {
                "canonical_node_id": node_id,
                "name": feedback_node_by_id[node_id]["name"],
                "entity_type": feedback_node_by_id[node_id]["entity_type"],
                "score_raw": score,
            }
            for node_id, score in feedback_ranking
        ],
        "final_answer_type_candidates": [
            {
                "canonical_node_id": node_id,
                "name": feedback_node_by_id[node_id]["name"],
                "score_raw": score,
            }
            for node_id, score in feedback_ranking
            if not answer_hints["types"]
            or feedback_node_by_id[node_id]["entity_type"] in answer_hints["types"]
        ],
    }
    identity_resolution_ms = (time.perf_counter() - identity_resolution_started) * 1000.0

    node_by_id = {node["canonical_id"]: node for node in projection["nodes"]}
    node_index = {node["canonical_id"]: i for i, node in enumerate(projection["nodes"])}
    claim_by_index = projection["claims"]
    edge_by_claim = {i: claim for i, claim in enumerate(claim_by_index)}
    results = []
    for node_id, score in ranking:
        target_index = node_index[node_id]
        path = _support_path(set(start_indices), target_index, projection["edges"])
        path_rows = []
        for edge in path or []:
            claim = edge_by_claim[edge["claim_index"]]
            path_rows.append({
                "from": projection["nodes"][edge["source"]]["canonical_id"],
                "to": projection["nodes"][edge["target"]]["canonical_id"],
                "predicate": projection["relations"][edge["relation"]]["embedding_text"],
                "claim_index": edge["claim_index"],
                "claim_score_raw": claim["score"],
                "source": claim["evidence"][0]["source"],
                "origin": edge["origin"],
            })
        results.append({"node": node_by_id[node_id], "score_raw": score, "source_backed_path": path_rows})

    answer_type_candidates = [
        row for row in results
        if not answer_hints["types"] or row["node"]["entity_type"] in answer_hints["types"]
    ]

    total_ms = (time.perf_counter() - started) * 1000.0
    resource_end = _resource_snapshot(args.output)
    return {
        "format": "CHIMERA_FIRST_LIGHT_V06",
        "status": "SMOKE_COMPLETE",
        "classification": "nonblind developmental engineering smoke; no accuracy evaluation",
        "qualification": "HOLD",
        "query": query,
        "identity": {
            "gliner_model": f"fastino/gliner2.5-small-v1@{GLINER_REVISION}",
            "qwen_model": f"Qwen/Qwen3-Embedding-0.6B@{QWEN_REVISION}",
            "greasoner_model": f"rmanluo/G-reasoner-34M@{GREASONER_REVISION}",
            "device": "cpu",
            "gfm_source_commit": "b441d578f4853f7c149225eb9aeccc82fe69eb8d",
            "aggregation": "PyG generic message/aggregate path; fused RSPMM parity not yet verified",
            "qwen_backend": "Transformers compatibility implementation; upstream vLLM parity not yet verified",
            "model_artifacts": artifact_identities,
        },
        "thresholds": {
            "relation_admission_cutoff": threshold,
            "meaning": "fixed development cutoff for graph inclusion; raw GLiNER scores are not calibrated probabilities",
        },
        "query_entities": query_mentions,
        "request_classification": request_classification,
        "classification_used_for_routing": False,
        "answer_type_hints": answer_hints,
        "answer_type_filtered_candidates": answer_type_candidates,
        "native_query_entities": native_query_mentions if native_payload is not None else None,
        "native_gliner_jointie_comparison": _compare_native_entities(native_payload, documents, extractions),
        "start_node_candidates": start_candidates,
        "identity_hypotheses": identity_hypotheses,
        "identity_resolution": identity_resolution,
        "identity_feedback": identity_feedback,
        "jointie_document_outputs": [
            {"source_id": str(document["source_id"]), "revision": _source_revision(document),
             "text": document["text"], "result": extraction}
            for document, extraction in zip(documents, extractions, strict=True)
        ],
        "jointie_stage_receipt": str(joint_checkpoint_path.resolve()),
        "graph": projection,
        "identity_candidate_groups": _identity_groups(projection["nodes"]),
        "ranked_nodes": results,
        "adapter_reference_parity": {
            "status": "PASS_EXACT" if exact_adapter_parity else "FAIL",
            "bitwise_equal": exact_adapter_parity,
            "max_absolute_deviation": max_adapter_deviation,
            "reference": "separately assembled PyG Data and direct GraphReasoner.forward call",
        },
        "claims_are_truth": False,
        "graph_is_complete": False,
        "scores_are_calibrated": False,
        "limitations": [
            "GLiNER outputs are proposals with source pointers, not verified facts.",
            "The graph contains only supplied documents and is incomplete.",
            "A source-backed path is provenance, not a logical proof of the answer.",
            "This smoke run does not estimate task accuracy or generalization.",
            "Native Rust GLiNER parity on this fixture covers entity spans and types only, not JointIE relation claims.",
            "Identity selection is developmental and limited to retained candidates plus public extracted relation evidence.",
            "No entity merging, learned identity head, or calibrated identity probability is provided.",
        ],
        "timings_ms": {
            "jointie_extraction": joint_ms,
            "request_classification": classification_ms,
            "qwen_embedding_and_load": qwen_ms,
            "greasoner_load_and_forward": gfm_ms,
            "candidate_conditioned_identity_scoring": identity_hypothesis_ms,
            "identity_resolution_and_graph_feedback": identity_resolution_ms,
            "total": total_ms,
        },
        "runtime": {"python": platform.python_version(), "torch": torch.__version__,
                    "torch_threads": torch.get_num_threads()},
        "resource": {
            "measurement": "psutil or Windows-native process counters plus OS-visible available memory; CPU-only process",
            "start": resource_start,
            "end": resource_end,
            "cpu_user_seconds_delta": resource_end["cpu_user_seconds"] - resource_start["cpu_user_seconds"],
            "cpu_system_seconds_delta": resource_end["cpu_system_seconds"] - resource_start["cpu_system_seconds"],
            "peak_working_set_bytes": resource_end["process_peak_working_set_bytes"],
            "cuda_used": False,
        },
    }


def _self_test() -> None:
    from .graph_adapter import ranked_candidates

    text = "Zoë works for Acme."
    assert _utf8_span(text, 0, 3) == (0, 4)
    assert _normal("  ACME\n Inc. ") == "acme inc."
    entities = [
        {"id": "e1", "type": "person", "text": "Alice", "start": 0, "end": 5, "confidence": 0.9},
        {"id": "e2", "type": "organization", "text": "Acme", "start": 16, "end": 20, "confidence": 0.9},
    ]
    document = {"source_id": "d1", "revision": "r1", "text": "Alice works for Acme."}
    projection = _build_projection(
        [document], [{"entities": entities, "relations": [
            {"type": "works_for", "head": "e1", "tail": "e2", "confidence": 0.8}
        ]}], 0.5
    )
    assert len(projection["nodes"]) == 2 and len(projection["edges"]) == 2
    assert projection["relations"][0]["embedding_text"] == "name: works_for"
    assert projection["relations"][1]["embedding_text"] == "name: inverse_works_for"
    starts, candidates = _start_matches([{"text": "Alice", "label": "person"}], projection["nodes"], "Alice")
    assert len(starts) == len(candidates) == 1
    ambiguous_starts, ambiguous_candidates = _start_matches(
        [{"text": "Acme", "label": "organization"}],
        [
            {"canonical_id": "e:acme-1", "name": "Acme", "entity_type": "organization"},
            {"canonical_id": "e:acme-2", "name": "Acme", "entity_type": "organization"},
        ],
        "Acme",
    )
    assert ambiguous_starts == [0, 1]
    assert [item["canonical_id"] for item in ambiguous_candidates] == ["e:acme-1", "e:acme-2"]
    path = _support_path(set(starts), 1 - starts[0], projection["edges"])
    assert path and len(path) == 1
    assert _support_path(set(starts), starts[0], projection["edges"]) == []
    assert _answer_type_hints("Which organization hired Alice?", ["person", "organization"], None)["types"] == ["organization"]
    assert len(_identity_groups(projection["nodes"])) == 2
    print("first-light pure adapter self-test: PASS")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--gliner-model", type=Path, default=Path(r"D:\phoenix-models\gliner2.5-small-v1-source"))
    parser.add_argument("--qwen-model", type=Path, default=Path(r"D:\phoenix-models\chimera\qwen-97b0c614be4d77ee51c0cef4e5f07c00f9eb65b3"))
    parser.add_argument("--grease-model", type=Path, default=Path(r"D:\phoenix-models\chimera\greasoner-a3a4ed2c62281e1c3e0551bd42f2072d9204674f"))
    parser.add_argument("--gfm-source", type=Path, default=Path(__file__).resolve().parents[2] / "vendor" / "gfm-rag")
    parser.add_argument("--native-extraction", type=Path,
                        help="optional JSON receipt from chimera-extract-entities; comparison only")
    parser.add_argument("--device", choices=("cpu", "cuda"), default="cpu")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        _self_test()
        return
    if args.input is None or args.output is None:
        parser.error("--input and --output are required unless --self-test is used")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    try:
        output = _run(args)
    except Exception as exc:
        output = {
            "format": "CHIMERA_FIRST_LIGHT_V06",
            "status": "FAILED",
            "qualification": "HOLD",
            "error_type": type(exc).__name__,
            "error": str(exc),
            "prior_jointie_stage_receipt": str(args.output.with_name(args.output.stem + ".jointie-stage.json"))
            if args.output.with_name(args.output.stem + ".jointie-stage.json").is_file() else None,
        }
        args.output.write_text(json.dumps(output, indent=2, ensure_ascii=False), encoding="utf-8")
        raise
    args.output.write_text(json.dumps(output, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({"status": output.get("status", "UNKNOWN"), "output": str(args.output),
                      "ranked_nodes": len(output.get("ranked_nodes", [])),
                      "timings_ms": output.get("timings_ms")}, indent=2))


if __name__ == "__main__":
    main()
