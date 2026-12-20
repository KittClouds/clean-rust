"""ROB-01B-R isolated typed-evidence validator (frozen before any run).

Input: operands A and B (typed), requested relation and granularity, provenance flag,
and an authority contract. The verdict is computed here from those inputs only.
The validator does not read text, does not parse sources and does not consult the
reference ledger. Any input carrying a judgment-like field is refused.

Verdicts: EQUIVALENT, NOT_EQUIVALENT, REJECT.
"""
import re

VERDICTS = ("EQUIVALENT", "NOT_EQUIVALENT", "REJECT")
FORBIDDEN_KEYS = frozenset([
    "verdict", "label", "expected", "expect", "judgment", "judgement", "state",
    "answer", "reference", "ref", "gold", "decision_label", "outcome", "result",
])


def _scan_forbidden(obj, path="$"):
    if isinstance(obj, dict):
        for k, v in obj.items():
            if str(k).lower() in FORBIDDEN_KEYS:
                raise ValueError(f"forbidden judgment-like field {path}.{k}")
            _scan_forbidden(v, f"{path}.{k}")
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            _scan_forbidden(v, f"{path}[{i}]")


def _reject(reason):
    return {"verdict": "REJECT", "reason": reason}


def _surface_ok(contract, operand):
    rule = contract["surface_rule"]
    s = operand["surface"]
    if rule["type"] == "regex":
        flags = re.IGNORECASE if "IGNORECASE" in rule.get("flags", "") else 0
        return re.search(rule["pattern"], s, flags) is not None
    if rule["type"] == "alias_table":
        prop = operand.get("property")
        table = contract["properties"].get(prop, {})
        return s in table
    raise ValueError("unknown surface rule type")


def _canonical(contract, operand):
    c = contract["canonical"]
    s = operand["surface"]
    if c["type"] == "sub_then_lower":
        return re.sub(c["pattern"], c["replacement"], s).lower()
    if c["type"] == "alias_table_short_form":
        return contract["properties"][operand["property"]][s]
    if c["type"] == "hex_digits_lower":
        return s.replace(c.get("strip", ""), "").lower()
    if c["type"] == "identity":
        return s
    raise ValueError("unknown canonical type")


def validate(inp, contract):
    """inp: dict with keys a, b, relation, granularity, provenance (bool), authority.
    contract: authority contract dict (R1 or R2 compiled). Returns dict with verdict and reason."""
    _scan_forbidden(inp)
    _scan_forbidden(contract)
    a, b = inp["a"], inp["b"]

    if contract.get("status") != "active":
        return _reject("authority_not_active")
    if not inp.get("provenance"):
        return _reject("provenance_missing")
    if inp.get("authority") != contract.get("authority"):
        return _reject("authority_mismatch")
    if inp["relation"] not in contract["relations"]:
        return _reject("relation_not_licensed")
    if inp["granularity"] not in contract["granularities"]:
        return _reject("granularity_not_licensed")
    for op in (a, b):
        if op.get("namespace") != contract["namespace"]:
            return _reject("namespace_mismatch")
        if op.get("kind") != contract["kind"]:
            return _reject("kind_mismatch")
    if a.get("namespace") != b.get("namespace"):
        return _reject("namespace_mismatch")
    if contract["kind"] == "property_value" and a.get("property") != b.get("property"):
        return _reject("property_context_mismatch")
    if not (_surface_ok(contract, a) and _surface_ok(contract, b)):
        return _reject("surface_invalid")

    ca, cb = _canonical(contract, a), _canonical(contract, b)
    if ca == cb:
        return {"verdict": "EQUIVALENT", "reason": "canonical_keys_equal", "canonical": [ca, cb]}
    return {"verdict": "NOT_EQUIVALENT", "reason": "canonical_keys_differ", "canonical": [ca, cb]}
