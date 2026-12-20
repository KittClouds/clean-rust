"""Provenance and continuation primitives (AE-04R, R09).

A persistent artifact is a canonical belief-state table plus a checkpoint, written as JSON and signed with
HMAC-SHA256. The signing key is a per-run TEST key passed to child processes through an environment variable;
it is not persisted, not custody, and carries no authority (AE04R-INFORMATION-AUTHORITY-CONTRACT item 6).

The artifact never contains the hidden target. The environment's outcomes are supplied by the harness.
"""
from __future__ import annotations

import hashlib
import hmac
import json
from fractions import Fraction as F

from ae04r import tabular as T
from ae04 import exact as X


def enc(x) -> str:
    return f"{x.numerator}/{x.denominator}"


def dec(s: str):
    n, d = s.split("/")
    return F(int(n), int(d))


def key_hash(key) -> str:
    return hashlib.sha256(repr(key).encode()).hexdigest()


def serialise_table(table) -> list:
    rows = []
    for (k, b), (val, act) in table.items():
        post, avail = k
        rows.append({"post": [[int(w), enc(p)] for w, p in post], "avail": sorted(avail), "b": int(b),
                     "value": enc(val), "action": act})
    rows.sort(key=lambda r: json.dumps(r, sort_keys=True))
    return rows


def deserialise_table(rows) -> dict:
    table = {}
    for r in rows:
        k = (tuple((int(w), dec(p)) for w, p in r["post"]), frozenset(r["avail"]))
        table[(k, int(r["b"]))] = (dec(r["value"]), r["action"])
    return table


def joint_to_json(j) -> list:
    return [[int(w), enc(p)] for w, p in sorted(j.items())]


def joint_from_json(rows) -> dict:
    return {int(w): dec(p) for w, p in rows}


def _payload(bundle: dict) -> bytes:
    body = {k: v for k, v in bundle.items() if k != "hmac"}
    return json.dumps(body, sort_keys=True, separators=(",", ":")).encode()


def sign(bundle: dict, key: bytes) -> dict:
    out = dict(bundle)
    out["hmac"] = hmac.new(key, _payload(out), hashlib.sha256).hexdigest()
    return out


def verify(bundle: dict, key: bytes) -> bool:
    if "hmac" not in bundle:
        return False
    expect = hmac.new(key, _payload(bundle), hashlib.sha256).hexdigest()
    return hmac.compare_digest(expect, bundle["hmac"])


def decide(table, wmap, nmap, inv, joint, avail, b):
    """Stored decision for an ORIGINAL-problem state, mapped to canonical coordinates. Raises KeyError on a miss."""
    k = (T.key_of(joint, frozenset(nmap[n] for n in avail), b, wmap), b)
    _, act = table[k]
    if act is None or b == 0:
        return None
    return inv[act]


def truth_outcome(action, w):
    """Harness-side environment: the most likely outcome of the true world (deterministic, reproducible)."""
    ch = action.channel(w)
    return sorted(ch.items(), key=lambda kv: (-kv[1], repr(kv[0])))[0][0]


def continue_episode(prob, table, wmap, nmap, w_star, joint, avail, b, log, pending=None,
                     apply_avail=True, apply_budget=True):
    """Continue an episode. A pending action's outcome is delivered by the harness and applied.

    apply_avail / apply_budget are used only by the ablation arms (CR2, CR0) to remove one piece of state.
    Returns (log, guess, correct, table_misses).
    """
    acts = {a.name: a for a in prob.actions}
    inv = {c: o for o, c in nmap.items()}
    misses = 0
    if pending is not None:
        y = truth_outcome(acts[pending], w_star)
        log.append([pending, str(y)])
        joint = X.update(joint, acts[pending], y)
        if apply_avail:
            avail = avail - {pending}
        if apply_budget:
            b = b - 1
    while True:
        try:
            name = decide(table, wmap, nmap, inv, joint, avail, b)
        except KeyError:
            misses += 1
            log.append(["TABLE_MISS", ""])
            break
        if name is None:
            break
        y = truth_outcome(acts[name], w_star)
        log.append([name, str(y)])
        joint = X.update(joint, acts[name], y)
        avail = avail - {name}
        b -= 1
    mass = {}
    for w, m in joint.items():
        v = prob.target(w)
        mass[v] = mass.get(v, F(0)) + m
    guess = max(mass, key=lambda v: (mass[v], repr(v))) if mass else None
    correct = guess == prob.target(w_star)
    return log, guess, correct, misses
