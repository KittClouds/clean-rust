"""ROB-02A compatibility operator (frozen before any instrument generation or outcome).

Offline. Imports only the standard library and the frozen ROB-01B-R validator (canonical
witnesses). No native GENESIS module, state or score is imported or read.

gamma(Q, W) applies the contract checks in fixed order and returns an applicability record.
accumulate() turns applicability records of one query into states, keeping bindings separate.
arm_bearing(arm, Q, W) implements the observation arms B, P, O, S (bearing decisions only).
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROB01BR_ANALYSIS = os.path.abspath(os.path.join(HERE, "..", "..", "gen-v4-rob-01br", "analysis"))
ROB01BR_CONTRACTS = os.path.abspath(os.path.join(HERE, "..", "..", "gen-v4-rob-01br", "inputs", "rob01br_contracts_R1.json"))
sys.path.insert(0, ROB01BR_ANALYSIS)
import rob01br_validator as VAL  # noqa: E402  (frozen ROB-01B-R validator)

SIGNATURES = {
    "depends_on": {"order": "ordered", "authority": False},
    "implements": {"order": "ordered", "authority": False},
    "supersedes": {"order": "ordered", "authority": False},
    "derived_from": {"order": "ordered", "authority": False},
    "member_of": {"order": "ordered", "authority": False},
    "merged_into": {"order": "ordered", "authority": False},
    "same_entity": {"order": "symmetric", "authority": True},
    "canonical_key_equivalence": {"order": "symmetric", "authority": True},
}
AUTHORITIES = {"pypa-name-normalization", "unicode-PropertyValueAliases", "rfc9562-representation"}
STATES = ("SUPPORT", "OPPOSE", "CONFLICT", "PREDICATE_MISMATCH", "BINDING_MISMATCH", "UNRESOLVED")
OPS = {"count": 0}


def _tick(n=1):
    OPS["count"] += n


def _contracts():
    with open(ROB01BR_CONTRACTS, encoding="utf-8") as f:
        return {c["authority"]: c for c in json.load(f)["contracts"]}


_CONTRACTS = None


def is_variable(slot):
    return isinstance(slot, str) and slot.startswith("?")


def _slot_match(slot, operand_id):
    """Return variable bindings for a slot against an operand id, or None if mismatch."""
    if is_variable(slot):
        return {slot: operand_id}
    return {} if slot == operand_id else None


def _orient(Q, W):
    """Ordered match. Returns ('direct'|'swapped'|None, binding dict or None)."""
    ops = [W["a1"]["id"], W["a2"]["id"]]
    for mode, pair in (("direct", (ops[0], ops[1])), ("swapped", (ops[1], ops[0]))):
        _tick()
        b = {}
        ok = True
        for slot, oid in zip(Q["slots"], pair):
            m = _slot_match(slot, oid)
            if m is None:
                ok = False
                break
            for k, v in m.items():
                if k in b and b[k] != v:
                    ok = False
                    break
                b[k] = v
            if not ok:
                break
        if ok:
            return mode, b
    return None, None


def _match_pair(slots, pair):
    """Match query slots against an operand pair in the given order. Dict of bindings or None."""
    _tick()
    b = {}
    for slot, oid in zip(slots, pair):
        m = _slot_match(slot, oid)
        if m is None:
            return None
        for k, v in m.items():
            if k in b and b[k] != v:
                return None
            b[k] = v
    return b


def _binding_key(b):
    return tuple(sorted(b.items()))


def gamma(Q, W, grounded_spans):
    """Applicability record for one (query, witness) pair. No accumulation here."""
    rec = {"applicable": False, "polarity": W["p"], "binding": None, "state": None, "reason": None,
           "contextual": False}
    _tick()
    if W["pred"] not in SIGNATURES:
        rec.update(state="UNRESOLVED", reason="unsupported_predicate")
        return rec
    sig = SIGNATURES[W["pred"]]
    constants = [s for s in Q["slots"] if not is_variable(s)]
    ids = {W["a1"]["id"], W["a2"]["id"]}
    _tick(len(constants) + 1)
    if any(c not in ids for c in constants):
        rec.update(state="BINDING_MISMATCH", reason="entity_absent")
        return rec
    if W["pred"] != Q["pred"]:
        rec.update(state="PREDICATE_MISMATCH", reason="predicate_mismatch")
        return rec
    if W.get("order", "ordered") == "unordered" and sig["order"] == "ordered":
        rec.update(state="UNRESOLVED", reason="order_unknown")
        return rec
    # repeated variable: both slots the same variable must bind to the same entity
    if len(Q["slots"]) == 2 and is_variable(Q["slots"][0]) and Q["slots"][0] == Q["slots"][1]:
        _tick()
        if W["a1"]["id"] != W["a2"]["id"]:
            rec.update(state="BINDING_MISMATCH", reason="repeated_variable")
            return rec
        binding = {Q["slots"][0]: W["a1"]["id"]}
        orient = "direct"
    elif sig["order"] == "ordered":
        orient = "direct"
        binding = _match_pair(Q["slots"], [W["a1"]["id"], W["a2"]["id"]])
        if binding is None:
            swapped_ok = _match_pair(Q["slots"], [W["a2"]["id"], W["a1"]["id"]]) is not None
            rec.update(state="BINDING_MISMATCH",
                       reason="reversed" if swapped_ok else "binding_mismatch",
                       contextual=swapped_ok)
            return rec
    else:
        orient, binding = _orient(Q, W)
        if orient is None:
            rec.update(state="BINDING_MISMATCH", reason="binding_mismatch")
            return rec
    rec["binding"] = _binding_key(binding)
    # scope, granularity, time
    _tick(3)
    if Q.get("sigma"):
        if W.get("sigma") is None:
            rec.update(state="UNRESOLVED", reason="scope_unknown")
            return rec
        if W["sigma"] != Q["sigma"]:
            rec.update(state="UNRESOLVED", reason="scope_mismatch")
            return rec
    if Q.get("granularity"):
        gq = Q["granularity"]
        slot_ops = [W["a1"], W["a2"]] if orient == "direct" else [W["a2"], W["a1"]]
        for i, want in enumerate(gq):
            if want is not None and slot_ops[i]["gran"] != want:
                rec.update(state="UNRESOLVED", reason="granularity_mismatch")
                return rec
    if Q.get("t"):
        if W.get("t") is None:
            rec.update(state="UNRESOLVED", reason="time_unknown")
            return rec
        if W["t"] != Q["t"]:
            rec.update(state="UNRESOLVED", reason="time_mismatch")
            return rec
    if W.get("m", "established") == "hypothetical":
        rec.update(state="UNRESOLVED", reason="hypothetical")
        return rec
    rho = W.get("rho") or []
    if not rho:
        rec.update(state="UNRESOLVED", reason="provenance_missing")
        return rec
    if any(s not in grounded_spans for s in rho):
        rec.update(state="UNRESOLVED", reason="provenance_invalid")
        return rec
    if sig["authority"]:
        alpha = W.get("alpha")
        if alpha is None:
            rec.update(state="UNRESOLVED", reason="authority_missing")
            return rec
        if alpha not in AUTHORITIES:
            rec.update(state="UNRESOLVED", reason="authority_unknown")
            return rec
        if W["pred"] == "same_entity":
            rec.update(state="UNRESOLVED", reason="authority_rejects")
            return rec
        global _CONTRACTS
        if _CONTRACTS is None:
            _CONTRACTS = _contracts()
        c = _CONTRACTS[alpha]
        _tick()
        op_a = {"surface": W["a1"]["id"], "kind": W["a1"]["kind"], "namespace": c["namespace"]}
        op_b = {"surface": W["a2"]["id"], "kind": W["a2"]["kind"], "namespace": c["namespace"]}
        inp = {"a": op_a, "b": op_b, "relation": "canonical_key_equivalence",
               "granularity": W["a1"]["gran"], "provenance": True, "authority": alpha}
        v = VAL.validate(inp, c)["verdict"]
        if v == "REJECT":
            rec.update(state="UNRESOLVED", reason="authority_rejects")
            return rec
        agrees = (v == "EQUIVALENT" and W["p"] == "asserted") or (v == "NOT_EQUIVALENT" and W["p"] == "negated")
        if not agrees:
            rec.update(state="UNRESOLVED", reason="authority_contradicts")
            return rec
    rec["applicable"] = True
    return rec


def accumulate(records):
    """records: list of (witness_id, record). Returns {witness_id: state} with per-binding CONFLICT.
    Different-revision applicable witnesses with opposite polarity under an unrevised query
    become revision_ambiguous (no conflict is manufactured)."""
    by_b = {}
    for wid, rec in records:
        if rec["applicable"]:
            by_b.setdefault(rec["binding"], []).append((wid, rec))
    out = {}
    for wid, rec in records:
        out[wid] = dict(rec)
    for b, items in by_b.items():
        pols = {r["polarity"] for _, r in items}
        for wid, r in items:
            out[wid]["state"] = "SUPPORT" if r["polarity"] == "asserted" else "OPPOSE"
            out[wid]["reason"] = "applicable"
        if len(pols) == 2:
            for wid, r in items:
                out[wid]["state"] = "CONFLICT"
                out[wid]["reason"] = "conflict_same_binding"
    return out


def evaluate(Q, witnesses, grounded_spans):
    """Full F-arm evaluation of a query over a menu. Returns {wid: rec} with state/reason."""
    recs = [(W["wid"], gamma(Q, W, grounded_spans)) for W in witnesses]
    out = accumulate(recs)
    # revision ambiguity: unrevised query; applicable revision-tagged witnesses in one binding
    # that disagree in both revision and polarity are not conflict; they stay unresolved.
    if not Q.get("t"):
        by_b = {}
        for W in witnesses:
            rec = out[W["wid"]]
            if rec["state"] in ("SUPPORT", "OPPOSE", "CONFLICT") and W.get("t") is not None:
                by_b.setdefault(rec["binding"], []).append(W)
        for b, items in by_b.items():
            revs = {w["t"] for w in items}
            pols = {w["p"] for w in items}
            if len(revs) > 1 and len(pols) > 1:
                for w in items:
                    out[w["wid"]]["state"] = "UNRESOLVED"
                    out[w["wid"]]["reason"] = "revision_ambiguous"
    return out


def arm_bearing(arm, Q, W):
    """Bearing decisions for observation arms B, P, O, S (F is evaluate())."""
    constants = [s for s in Q["slots"] if not is_variable(s)]
    ids = {W["a1"]["id"], W["a2"]["id"]}
    _tick(len(constants) + 1)
    if any(c not in ids for c in constants):
        return False
    if arm == "B":
        return True
    if W["pred"] not in SIGNATURES or W["pred"] != Q["pred"]:
        return False
    if arm == "P":
        return True
    sig = SIGNATURES[W["pred"]]
    if sig["order"] == "ordered":
        if W.get("order", "ordered") == "unordered":
            return False
        if len(Q["slots"]) == 2 and is_variable(Q["slots"][0]) and Q["slots"][0] == Q["slots"][1]:
            if W["a1"]["id"] != W["a2"]["id"]:
                return False
        else:
            if _match_pair(Q["slots"], [W["a1"]["id"], W["a2"]["id"]]) is None:
                return False
    else:
        mode, _ = _orient(Q, W)
        if mode is None:
            return False
    if arm == "O":
        return True
    # arm S: scope, granularity and time visible
    if Q.get("sigma") and W.get("sigma") != Q["sigma"]:
        return False
    if Q.get("granularity"):
        slot_ops = [W["a1"], W["a2"]]
        for i, want in enumerate(Q["granularity"]):
            if want is not None and slot_ops[i]["gran"] != want:
                return False
    if Q.get("t") and W.get("t") != Q["t"]:
        return False
    return arm == "S"


def bearing_from_state(state):
    return state in ("SUPPORT", "OPPOSE", "CONFLICT")
