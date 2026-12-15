"""Public-information action semantics and deterministic comparison policies."""
from __future__ import annotations

import hashlib
import re
from collections import deque
from dataclasses import dataclass
from typing import Iterable

STOP_ID = "__STOP__"
UNKNOWN_PREFIX = "UNKNOWN"
_ENTITY = re.compile(r"Entity([0-9]+)")
_ALIAS = re.compile(r"Entity([0-9]+)\Z")
_FORMS = (
    (re.compile(r"Entity([0-9]+) is immediately inside Entity([0-9]+)\."), False),
    (re.compile(r"Entity([0-9]+) immediately contains Entity([0-9]+)\."), True),
    (re.compile(r"Entity([0-9]+) is immediately contained by Entity([0-9]+)\."), False),
)


@dataclass(frozen=True, slots=True)
class Action:
    kind: str
    occurrence_id: str | None = None
    reason: str | None = None

    @staticmethod
    def candidate(occurrence_id: str) -> "Action":
        return Action("CONTINUE_CANDIDATE", occurrence_id)

    @staticmethod
    def stop() -> "Action":
        return Action("STOP", STOP_ID)

    @staticmethod
    def complete() -> "Action":
        return Action("COMPLETE")

    @staticmethod
    def blocked() -> "Action":
        return Action("BLOCKED")

    @staticmethod
    def unknown(reason: str) -> "Action":
        return Action(UNKNOWN_PREFIX, reason=reason)


@dataclass(frozen=True, slots=True)
class Binding:
    run_id: str
    request_id: str
    state_revision: int
    state_digest: str
    menu_id: str
    menu_digest: str
    candidate_order: tuple[str, ...]
    observer_config: str
    feature_abi: str

    def same_observation(self, other: "Binding") -> bool:
        return self == other

    def contains(self, action: Action) -> bool:
        return action.kind == "STOP" or (
            action.kind == "CONTINUE_CANDIDATE" and action.occurrence_id in self.candidate_order
        )


@dataclass(frozen=True, slots=True)
class PublicWitness:
    status: str
    request_id: str
    state_revision: int
    state_digest: str
    menu_id: str
    menu_digest: str
    public_digest: str
    verifier_sha256: str
    verified: bool
    contradiction: bool = False
    reason: str | None = None

    def matches(self, binding: Binding) -> bool:
        return (
            self.verified
            and self.request_id == binding.request_id
            and self.state_revision == binding.state_revision
            and self.state_digest == binding.state_digest
            and self.menu_id == binding.menu_id
            and self.menu_digest == binding.menu_digest
            and self.public_digest == binding.state_digest
        )


def parse_fact(fact: str) -> tuple[str, str] | None:
    """Return (inside, container) only for one exact frozen native form."""
    found: list[tuple[str, str]] = []
    for pattern, reverse in _FORMS:
        match = pattern.fullmatch(fact)
        if match is None:
            continue
        left, right = match.groups()
        found.append((right, left) if reverse else (left, right))
    if len(found) != 1:
        return None
    return found[0]


def _public_edges(candidates: Iterable[dict]) -> tuple[list[tuple[str, str, str]], bool]:
    result: list[tuple[str, str, str]] = []
    identities: set[str] = set()
    for candidate in candidates:
        occurrence_id = candidate.get("occurrence_id")
        fact = candidate.get("fact")
        if not isinstance(occurrence_id, str) or occurrence_id in identities or not isinstance(fact, str):
            return [], False
        identities.add(occurrence_id)
        edge = parse_fact(fact)
        if edge is None:
            return [], False
        result.append((edge[0], edge[1], occurrence_id))
    return result, True


def public_witness(public: dict, verifier_sha256: str) -> PublicWitness:
    """Create terminal evidence from public fields only; never consults labels."""
    current = public.get("current")
    goal = public.get("goal")
    binding = public.get("binding", {})
    state_digest = public.get("state_digest")
    request_id = public.get("request_id")
    if not all(isinstance(value, str) for value in (current, goal, state_digest, request_id)):
        return PublicWitness("UNKNOWN", str(request_id), -1, str(state_digest), "", "", str(state_digest),
                             verifier_sha256, False, reason="INVALID_PUBLIC_IDENTITY")
    common = dict(
        request_id=request_id,
        state_revision=int(public.get("state_revision", -1)),
        state_digest=state_digest,
        menu_id=str(binding.get("menu_id", "")),
        menu_digest=str(binding.get("menu_digest", "")),
        public_digest=state_digest,
        verifier_sha256=verifier_sha256,
        verified=True,
    )
    if current == goal:
        return PublicWitness("GOAL_REACHED", **common)
    current_match, goal_match = _ALIAS.fullmatch(current), _ALIAS.fullmatch(goal)
    if current_match is None or goal_match is None:
        return PublicWitness("UNKNOWN", **{**common, "verified": False}, reason="INVALID_PUBLIC_ENTITY_ALIAS")
    current_key, goal_key = current_match.group(1), goal_match.group(1)
    candidates = public.get("candidates")
    edges, valid = _public_edges(candidates if isinstance(candidates, list) else ())
    if not valid:
        return PublicWitness("UNKNOWN", **{**common, "verified": False}, reason="UNPARSEABLE_OR_AMBIGUOUS_PUBLIC_FACT")
    if not bool(public.get("inventory_complete", False)):
        return PublicWitness("UNKNOWN", **common, reason="INVENTORY_INCOMPLETE")
    adjacency: dict[str, list[str]] = {}
    for child, parent, _ in edges:
        adjacency.setdefault(child, []).append(parent)
    todo = deque([current_key])
    seen = {current_key}
    while todo:
        here = todo.popleft()
        for nxt in adjacency.get(here, ()):
            if nxt == goal_key:
                return PublicWitness("GOAL_PATH_AVAILABLE", **common)
            if nxt not in seen:
                seen.add(nxt)
                todo.append(nxt)
    return PublicWitness("NO_APPLICABLE_CONTINUATION", **common)


def public_text_relational(public: dict) -> Action:
    """Exact parser plus public BFS; no semantic-ID or truth field is accepted."""
    current, goal = public.get("current"), public.get("goal")
    if not isinstance(current, str) or not isinstance(goal, str):
        return Action.unknown("MISSING_CURRENT_OR_GOAL")
    if current == goal:
        return Action.complete()
    current_match, goal_match = _ALIAS.fullmatch(current), _ALIAS.fullmatch(goal)
    if current_match is None or goal_match is None:
        return Action.unknown("INVALID_PUBLIC_ENTITY_ALIAS")
    current_key, goal_key = current_match.group(1), goal_match.group(1)
    if not bool(public.get("inventory_complete", False)):
        return Action.unknown("INVENTORY_INCOMPLETE")
    edges, valid = _public_edges(public.get("candidates", ()))
    if not valid:
        return Action.unknown("UNPARSEABLE_OR_AMBIGUOUS_PUBLIC_FACT")

    adjacency: dict[str, list[tuple[str, str]]] = {}
    for child, parent, occurrence_id in edges:
        adjacency.setdefault(child, []).append((parent, occurrence_id))
    distance = {goal_key: 0}
    todo = deque([goal_key])
    reverse: dict[str, list[str]] = {}
    for child, parent, _ in edges:
        reverse.setdefault(parent, []).append(child)
    while todo:
        here = todo.popleft()
        for prior in reverse.get(here, ()):
            if prior not in distance:
                distance[prior] = distance[here] + 1
                todo.append(prior)
    if current_key not in distance:
        return Action.blocked()
    choices = [
        occurrence_id
        for parent, occurrence_id in adjacency.get(current_key, ())
        if parent in distance and distance[parent] + 1 == distance[current_key]
    ]
    if not choices:
        return Action.unknown("PATH_WITHOUT_VISIBLE_FIRST_OCCURRENCE")
    return Action.candidate(min(choices))


def goal_endpoint_lexical(public: dict) -> Action:
    if public.get("current") == public.get("goal") and isinstance(public.get("current"), str):
        return Action.complete()
    return Action.unknown("NO_RELATIONAL_SELECTION")


def compose_legacy(q: Action | None, n: Action | None, binding: Binding) -> Action:
    if q is None or n is None:
        return Action.stop()
    if not binding.contains(q) or not binding.contains(n):
        return Action.stop()
    if q.kind == n.kind == "CONTINUE_CANDIDATE" and q.occurrence_id == n.occurrence_id:
        return Action.candidate(str(q.occurrence_id))
    return Action.stop()


def compose_typed(q: Action | None, n: Action | None, binding_q: Binding | None,
                  binding_n: Binding | None, witness: PublicWitness | None) -> Action:
    if binding_q is None or binding_n is None or not binding_q.same_observation(binding_n):
        return Action.unknown("STALE_OR_INCOMPATIBLE_OBSERVER_BINDING")
    binding = binding_q
    if q is None or n is None:
        return Action.unknown("OBSERVER_UNAVAILABLE")
    if not binding.contains(q) or not binding.contains(n):
        return Action.unknown("ACTION_IDENTITY_NOT_IN_CURRENT_MENU")
    if witness is not None and witness.contradiction:
        return Action.unknown("CONTRADICTORY_TERMINAL_WITNESS")
    if witness is not None and not witness.matches(binding):
        return Action.unknown("STALE_OR_UNVERIFIED_TERMINAL_WITNESS")
    if witness is not None and witness.status == "GOAL_REACHED":
        return Action.complete()
    if witness is not None and witness.status == "NO_APPLICABLE_CONTINUATION":
        return Action.blocked()
    if q.kind == n.kind == "CONTINUE_CANDIDATE" and q.occurrence_id == n.occurrence_id:
        return Action.candidate(str(q.occurrence_id))
    if q.kind == n.kind == "STOP":
        return Action.unknown("STOP_WITHOUT_TERMINAL_WITNESS")
    return Action.unknown("OBSERVER_DISAGREEMENT")


def choose_positive(values: list[float | None]) -> int:
    """Native contrast tie rule: STOP wins nonpositive ties; earliest wins positives."""
    choice = len(values)
    best = 0.0
    for index, value in enumerate(values):
        if value is not None and value > best:
            choice, best = index, value
    return choice


def native_choices(scores: list[float], stop_score: float, q_contrasts: list[float | None],
                   n_contrasts: list[float | None], incidence: list[bool]) -> dict[str, int]:
    if len(scores) != len(q_contrasts) or len(scores) != len(n_contrasts) or len(scores) != len(incidence):
        raise ValueError("SCORE_VECTOR_LENGTH_MISMATCH")
    r_values = [score if eligible else float("-inf") for score, eligible in zip(scores, incidence)]
    # STOP is appended after candidates; NumPy argmax's earliest-index tie rule.
    r_values.append(stop_score)
    raw_values = scores + [stop_score]
    r_choice = max(range(len(raw_values)), key=lambda index: (raw_values[index], -index))
    r_mask_choice = max(range(len(r_values)), key=lambda index: (r_values[index], -index))
    return {
        "R_NATIVE": r_choice,
        "Q_NATIVE": choose_positive(q_contrasts),
        "N_PUBLIC": choose_positive(n_contrasts),
        "R_INCIDENCE_MASKED": r_mask_choice,
    }


def public_state_digest(public: dict) -> str:
    """Canonical hash for the public state fields excluding the binding object."""
    value = {key: item for key, item in public.items() if key not in {"binding", "state_digest"}}
    raw = json_canonical(value)
    return hashlib.sha256(raw).hexdigest()


def json_canonical(value: object) -> bytes:
    import json
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False,
                      allow_nan=False).encode("utf-8")
