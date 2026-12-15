"""Independent GF1 typed-composition specification; no scorer imports."""


def _accepted(choice, ids):
    kind = choice.get("kind")
    if kind == "SELECT":
        return choice.get("candidate_id") in ids
    return kind in ("STOP", "UNAVAILABLE")


def legacy(q, n, ids):
    if not _accepted(q, ids) or not _accepted(n, ids):
        return {"kind": "STOP", "reason": "INVALID_CANDIDATE_ID"}
    same = q.get("kind") == "SELECT" and n.get("kind") == "SELECT" and q.get("candidate_id") == n.get("candidate_id")
    return {"kind": "CONTINUE", "candidate_id": q["candidate_id"]} if same else {"kind": "STOP"}


def typed(q, n, ids, terminal):
    if not _accepted(q, ids) or not _accepted(n, ids):
        return {"kind": "UNKNOWN", "reason": "INVALID_CANDIDATE_ID"}
    if terminal.get("evidence_kind") == "EVIDENCE_UNAVAILABLE":
        return {"kind": "UNKNOWN", "reason": "TERMINAL_WITNESS_UNAVAILABLE"}
    q_select = q.get("kind") == "SELECT"
    n_select = n.get("kind") == "SELECT"
    if (terminal.get("goal_reached") or terminal.get("no_applicable_continuation")) and (q_select or n_select):
        return {"kind": "UNKNOWN", "reason": "TERMINAL_ACTION_CONFLICT"}
    if terminal.get("goal_reached"):
        return {"kind": "COMPLETE", "objective_precedence": True}
    if terminal.get("no_applicable_continuation"):
        return {"kind": "BLOCKED", "reason": "COMPLETE_INVENTORY_NO_APPLICABLE_ACTION"}
    if q.get("kind") == "UNAVAILABLE" or n.get("kind") == "UNAVAILABLE":
        return {"kind": "UNKNOWN", "reason": "OBSERVER_UNAVAILABLE"}
    if q_select and n_select and q.get("candidate_id") == n.get("candidate_id"):
        return {"kind": "CONTINUE_CANDIDATE", "candidate_id": q["candidate_id"]}
    if q.get("kind") == "STOP" and n.get("kind") == "STOP":
        return {"kind": "UNKNOWN", "reason": "AGREED_STOP_WITHOUT_TERMINAL_PROOF"}
    return {"kind": "UNKNOWN", "reason": "OBSERVER_DISAGREEMENT"}

