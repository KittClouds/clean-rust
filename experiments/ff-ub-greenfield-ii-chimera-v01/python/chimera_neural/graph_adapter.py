"""Direct typed adapter for the pinned G-reasoner GraphReasoner interface.

No answer-generation or autoregressive model is used here. The caller supplies
Qwen query/node/relation embeddings and public, lawfully acquired start nodes.
"""

from __future__ import annotations

from dataclasses import dataclass, replace
from typing import Any, Callable, Sequence

import torch


@dataclass(frozen=True, slots=True)
class GraphInputs:
    node_features: torch.Tensor
    relation_features: torch.Tensor
    edge_index: torch.Tensor
    edge_type: torch.Tensor
    question_embeddings: torch.Tensor
    start_nodes_mask: torch.Tensor
    canonical_node_ids: Sequence[str]
    relation_texts: Sequence[str]

    @property
    def node_count(self) -> int:
        return len(self.canonical_node_ids)

    @property
    def relation_count(self) -> int:
        return len(self.relation_texts)

    def validate(self) -> None:
        x = self.node_features
        rel = self.relation_features
        edge_index = self.edge_index
        edge_type = self.edge_type
        question = self.question_embeddings
        starts = self.start_nodes_mask

        if x.ndim != 2 or x.shape[0] != self.node_count:
            raise ValueError("node_features must have shape [N, D] matching canonical_node_ids")
        if rel.ndim != 2 or rel.shape[0] != self.relation_count:
            raise ValueError("relation_features must have shape [R, D] matching relation_texts")
        if x.shape[1] != rel.shape[1] or x.shape[1] != question.shape[-1]:
            raise ValueError("node, relation, and question feature dimensions must match")
        if edge_index.dtype != torch.long or edge_index.ndim != 2 or edge_index.shape[0] != 2:
            raise ValueError("edge_index must be torch.long with shape [2, E]")
        if edge_type.dtype != torch.long or edge_type.ndim != 1 or edge_type.numel() != edge_index.shape[1]:
            raise ValueError("edge_type must be torch.long with shape [E]")
        if question.ndim != 2:
            raise ValueError("question_embeddings must have shape [B, D]")
        if starts.shape != (question.shape[0], self.node_count):
            raise ValueError("start_nodes_mask must have shape [B, N]")
        if starts.dtype not in (torch.float16, torch.float32, torch.float64, torch.bool):
            raise ValueError("start_nodes_mask must be floating point or bool")
        if self.node_count == 0 or self.relation_count == 0:
            raise ValueError("graph must contain at least one node and one relation feature")
        if edge_index.numel() and (
            int(edge_index.min()) < 0 or int(edge_index.max()) >= self.node_count
        ):
            raise ValueError("edge_index contains an out-of-range node index")
        if edge_type.numel() and (
            int(edge_type.min()) < 0 or int(edge_type.max()) >= self.relation_count
        ):
            raise ValueError("edge_type contains an out-of-range relation index")
        if not torch.isfinite(x).all() or not torch.isfinite(rel).all() or not torch.isfinite(question).all():
            raise ValueError("embedding tensors must be finite")
        if starts.dtype != torch.bool and (not torch.isfinite(starts).all() or ((starts != 0) & (starts != 1)).any()):
            raise ValueError("initial Chimera start-node masks must be binary")
        if (starts.sum(dim=1) == 0).any():
            raise ValueError("every query must have at least one publicly grounded start node")


def make_pyg_graph(inputs: GraphInputs, data_type: type | None = None) -> Any:
    """Build the minimum upstream GraphReasoner Data contract.

    `data_type` is injectable for CPU-only adapter tests. Production defaults to
    `torch_geometric.data.Data`; import stays lazy so the Rust/fixture path can
    run without importing PyG.
    """

    inputs.validate()
    if data_type is None:
        from torch_geometric.data import Data

        data_type = Data
    return data_type(
        edge_index=inputs.edge_index,
        edge_type=inputs.edge_type,
        num_nodes=inputs.node_count,
        num_relations=inputs.relation_count,
        x=inputs.node_features,
        rel_attr=inputs.relation_features,
        feat_dim=inputs.node_features.shape[1],
    )


def score_all_nodes(
    model: Any,
    inputs: GraphInputs,
    *,
    data_type: type | None = None,
    entities_weight: torch.Tensor | None = None,
) -> torch.Tensor:
    """Run one direct `GraphReasoner.forward` call and return `[B, N]` scores."""

    graph = make_pyg_graph(inputs, data_type=data_type)
    device = next(model.parameters()).device
    graph = graph.to(device)
    batch = {
        "question_embeddings": inputs.question_embeddings.to(device),
        "start_nodes_mask": inputs.start_nodes_mask.to(device=device, dtype=torch.float32),
    }
    weight = None if entities_weight is None else entities_weight.to(device)
    model.eval()
    with torch.inference_mode():
        scores = model(graph, batch, entities_weight=weight)
    if not isinstance(scores, torch.Tensor) or scores.shape != (
        inputs.question_embeddings.shape[0], inputs.node_count
    ):
        raise RuntimeError("GraphReasoner returned a tensor outside the declared [B, N] score ABI")
    if not torch.isfinite(scores).all():
        raise RuntimeError("GraphReasoner returned non-finite node scores")
    return scores


def direct_reference_scores(
    model: Any,
    inputs: GraphInputs,
    *,
    data_type: type | None = None,
    entities_weight: torch.Tensor | None = None,
) -> torch.Tensor:
    """Independent, explicit GraphReasoner call used as an adapter reference."""
    inputs.validate()
    if data_type is None:
        from torch_geometric.data import Data

        data_type = Data
    device = next(model.parameters()).device
    graph = data_type(
        edge_index=inputs.edge_index,
        edge_type=inputs.edge_type,
        num_nodes=len(inputs.canonical_node_ids),
        num_relations=len(inputs.relation_texts),
        x=inputs.node_features,
        rel_attr=inputs.relation_features,
        feat_dim=inputs.node_features.shape[1],
    ).to(device)
    batch = {
        "question_embeddings": inputs.question_embeddings.to(device),
        "start_nodes_mask": inputs.start_nodes_mask.to(device=device, dtype=torch.float32),
    }
    weight = None if entities_weight is None else entities_weight.to(device)
    model.eval()
    with torch.inference_mode():
        result = model(graph, batch, entities_weight=weight)
    if not isinstance(result, torch.Tensor):
        raise TypeError("direct GraphReasoner reference did not return a tensor")
    return result


def ranked_candidates(scores: torch.Tensor, node_ids: Sequence[str]) -> list[list[tuple[str, float]]]:
    """Return stable descending rankings, breaking equal scores by canonical ID."""

    if scores.ndim != 2 or scores.shape[1] != len(node_ids):
        raise ValueError("score matrix columns must match canonical node IDs")
    result: list[list[tuple[str, float]]] = []
    for row in scores.detach().to(device="cpu", dtype=torch.float32).tolist():
        order = sorted(range(len(row)), key=lambda i: (-row[i], node_ids[i]))
        result.append([(node_ids[i], row[i]) for i in order])
    return result


def score_start_hypotheses(
    model: Any,
    inputs: GraphInputs,
    candidate_indices: Sequence[int],
    *,
    data_type: type | None = None,
    entities_weight: torch.Tensor | None = None,
) -> list[dict[str, Any]]:
    """Score each public start-identity hypothesis independently.

    This emits conditional score evidence only. It deliberately has no
    selection, confidence threshold, or identity-resolution behavior.
    """

    inputs.validate()
    if inputs.question_embeddings.shape[0] != 1:
        raise ValueError("candidate-conditioned identity scoring currently requires one query")
    indices = list(candidate_indices)
    if not indices:
        raise ValueError("at least one start-identity candidate is required")
    if any(not isinstance(index, int) or index < 0 or index >= inputs.node_count for index in indices):
        raise ValueError("candidate start indices must be valid graph node indices")
    if len(set(indices)) != len(indices):
        raise ValueError("candidate start indices must be unique")
    active = torch.nonzero(inputs.start_nodes_mask[0], as_tuple=False).flatten().tolist()
    if set(active) != set(indices):
        raise ValueError("candidate indices must exactly match the admitted union start mask")

    evidence: list[dict[str, Any]] = []
    for index in indices:
        candidate_mask = torch.zeros_like(inputs.start_nodes_mask)
        candidate_mask[0, index] = 1
        candidate_inputs = replace(inputs, start_nodes_mask=candidate_mask)
        candidate_scores = score_all_nodes(
            model,
            candidate_inputs,
            data_type=data_type,
            entities_weight=entities_weight,
        )
        ranking = ranked_candidates(candidate_scores, inputs.canonical_node_ids)[0]
        evidence.append(
            {
                "node_index": index,
                "canonical_node_id": inputs.canonical_node_ids[index],
                "scores_raw_by_node": candidate_scores[0].detach().to(device="cpu", dtype=torch.float32).tolist(),
                "ranking": [
                    {"canonical_node_id": node_id, "score_raw": score}
                    for node_id, score in ranking
                ],
            }
        )
    return evidence


class _FakeData:
    def __init__(self, **kwargs: Any) -> None:
        self.__dict__.update(kwargs)

    def to(self, _device: torch.device) -> _FakeData:
        return self


class _FakeReasoner(torch.nn.Module):
    def __init__(self) -> None:
        super().__init__()
        self.anchor = torch.nn.Parameter(torch.zeros(()))

    def forward(self, graph: Any, batch: dict[str, torch.Tensor], entities_weight: Any = None) -> torch.Tensor:
        return batch["start_nodes_mask"] + self.anchor


def _self_test() -> None:
    graph = GraphInputs(
        node_features=torch.zeros((2, 3)),
        relation_features=torch.zeros((2, 3)),
        edge_index=torch.tensor([[0, 1], [1, 0]], dtype=torch.long),
        edge_type=torch.tensor([0, 1], dtype=torch.long),
        question_embeddings=torch.zeros((1, 3)),
        start_nodes_mask=torch.tensor([[1.0, 0.0]]),
        canonical_node_ids=["entity:a", "entity:b"],
        relation_texts=["knows", "inverse_knows"],
    )
    model = _FakeReasoner()
    scores = score_all_nodes(model, graph, data_type=_FakeData)
    reference = direct_reference_scores(model, graph, data_type=_FakeData)
    assert scores.shape == (1, 2)
    assert torch.equal(scores, reference)
    assert ranked_candidates(scores, graph.canonical_node_ids)[0][0][0] == "entity:a"
    ambiguous_graph = replace(
        graph,
        start_nodes_mask=torch.tensor([[1.0, 1.0]]),
    )
    hypotheses = score_start_hypotheses(model, ambiguous_graph, [0, 1], data_type=_FakeData)
    assert [item["canonical_node_id"] for item in hypotheses] == ["entity:a", "entity:b"]
    assert hypotheses[0]["ranking"][0]["canonical_node_id"] == "entity:a"
    assert hypotheses[1]["ranking"][0]["canonical_node_id"] == "entity:b"
    assert all(len(item["scores_raw_by_node"]) == 2 for item in hypotheses)
    for bad_indices in ([0, 0], [0]):
        try:
            score_start_hypotheses(model, ambiguous_graph, bad_indices, data_type=_FakeData)
        except ValueError:
            pass
        else:
            raise AssertionError(f"invalid candidate index set was accepted: {bad_indices}")
    print("graph adapter synthetic self-test: PASS")


if __name__ == "__main__":
    _self_test()

