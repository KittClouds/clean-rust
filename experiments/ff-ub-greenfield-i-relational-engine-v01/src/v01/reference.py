"""Independent slow reference for finite action-composition verification."""
from __future__ import annotations


def legacy_reference(q: tuple[str, str | None] | None, n: tuple[str, str | None] | None,
                     menu: tuple[str, ...]) -> tuple[str, str | None]:
    if q is None or n is None:
        return "STOP", "__STOP__"
    if q[0] != "CONTINUE_CANDIDATE" or n[0] != "CONTINUE_CANDIDATE":
        return "STOP", "__STOP__"
    if q[1] != n[1] or q[1] not in menu:
        return "STOP", "__STOP__"
    return "CONTINUE_CANDIDATE", q[1]


def typed_reference(q: tuple[str, str | None] | None, n: tuple[str, str | None] | None,
                    same_binding: bool, menu: tuple[str, ...], witness: tuple[str, bool, bool] | None
                    ) -> tuple[str, str | None]:
    if not same_binding:
        return "UNKNOWN", "STALE_OR_INCOMPATIBLE_OBSERVER_BINDING"
    if q is None or n is None:
        return "UNKNOWN", "OBSERVER_UNAVAILABLE"
    for action in (q, n):
        if action[0] == "CONTINUE_CANDIDATE" and action[1] not in menu:
            return "UNKNOWN", "ACTION_IDENTITY_NOT_IN_CURRENT_MENU"
    if witness is not None:
        status, valid, contradiction = witness
        if contradiction:
            return "UNKNOWN", "CONTRADICTORY_TERMINAL_WITNESS"
        if not valid:
            return "UNKNOWN", "STALE_OR_UNVERIFIED_TERMINAL_WITNESS"
        if status == "GOAL_REACHED":
            return "COMPLETE", None
        if status == "NO_APPLICABLE_CONTINUATION":
            return "BLOCKED", None
    if q[0] == n[0] == "CONTINUE_CANDIDATE" and q[1] == n[1]:
        return "CONTINUE_CANDIDATE", q[1]
    if q[0] == n[0] == "STOP":
        return "UNKNOWN", "STOP_WITHOUT_TERMINAL_WITNESS"
    return "UNKNOWN", "OBSERVER_DISAGREEMENT"


def native_reference(raw: tuple[float, ...], stop: float,
                     q: tuple[float | None, ...], n: tuple[float | None, ...],
                     eligible: tuple[bool, ...]) -> tuple[int, int, int, int]:
    def argmax(values: tuple[float, ...]) -> int:
        best = 0
        for index in range(1, len(values)):
            if values[index] > values[best]:
                best = index
        return best

    r = argmax(raw + (stop,))
    masked = tuple(value if eligible[index] else float("-inf") for index, value in enumerate(raw)) + (stop,)
    mr = argmax(masked)

    def contrast(values: tuple[float | None, ...]) -> int:
        best, choice = 0.0, len(values)
        for index, value in enumerate(values):
            if value is not None and value > best:
                best, choice = value, index
        return choice

    return r, contrast(q), contrast(n), mr
