"""C13-01 & C13-02: ANAMNESIS-00 — Minimum-Cost Span Alignment, Interior/Ordered Grammar,
Counterfactual Version-Space Interrogation, and Protected Rare-Event Quota Archives.

Clean-room Python + NumPy:
- Minimum-unit-cost DP alignment (delta_spans / exact offset inversion lift_spans)
- Three feature tiers:
    1) BASIC: unordered span zone + op + C/U
    2) ORDERED: adds FIRST(e) / LAST(e) edge predicates
    3) UNIVERSAL (Pylara Lock #1): adds ANY_NON_ASCII(e) and ANY_CHAR_CLASS(e) interior predicates
- Counterfactual Sensor Interrogation: finds minimax-split witness q* across version space V_k
- Archive builder supporting equal-CAP (2,816 B) byte accounting across 6 policies including
  Hybrid_RareQuota preserving n=1 rare diagnostic events!
"""

from __future__ import annotations

import itertools as it
import json
import math
import random
import struct
import unicodedata as ud
from collections import Counter, defaultdict
from functools import lru_cache
from typing import Any, Callable, Dict, FrozenSet, List, Optional, Sequence, Set, Tuple

ARCHIVE_CAP_B = 2816


@lru_cache(16384)
def delta_spans(x: str, t: str) -> Tuple[Tuple[str, str, int, int, str, str], ...]:
    """Deterministic minimum-unit-cost Levenshtein span extractor with exact offset tracking."""
    if x == t:
        return ()
    n, m = len(x), len(t)
    d = [[0] * (m + 1) for _ in range(n + 1)]
    for i in range(n, -1, -1):
        for j in range(m, -1, -1):
            if i == n:
                d[i][j] = m - j
            elif j == m:
                d[i][j] = n - i
            else:
                d[i][j] = min(d[i + 1][j] + 1, d[i][j + 1] + 1, d[i + 1][j + 1] + (x[i] != t[j]))
    i = j = 0
    spans: List[Tuple[int, int, int, int]] = []
    start: Optional[Tuple[int, int]] = None
    while i < n or j < m:
        if i < n and j < m and x[i] == t[j]:
            if start is not None:
                spans.append((*start, i, j))
                start = None
            i += 1
            j += 1
            continue
        if start is None:
            start = (i, j)
        if i < n and j < m and d[i][j] == 1 + d[i + 1][j + 1]:
            i += 1
            j += 1
        elif i < n and d[i][j] == 1 + d[i + 1][j]:
            i += 1
        else:
            j += 1
    if start is not None:
        spans.append((*start, i, j))
    out = []
    for a, b, k, l in spans:
        zone = "P" if b == 0 else ("S" if l == m else "I")
        op = "D" if b == l else ("A" if a == k else "R")
        out.append((zone, op, b, l, x[a:k], t[b:l]))
    return tuple(out)


def lift_spans(t: str, edits: Tuple[Tuple[str, str, int, int, str, str], ...]) -> str:
    """Exact causal inversion reconstructing raw surface x from canonical t and spans."""
    out = []
    p = 0
    for _z, _op, i, j, x_seg, y_seg in edits:
        if not (p <= i <= j <= len(t) and t[i:j] == y_seg):
            raise AssertionError(f"Span inversion contract violated at [{i}:{j}] on {t!r}")
        out.append(t[p:i])
        out.append(x_seg)
        p = j
    out.append(t[p:])
    return "".join(out)


@lru_cache(16384)
def extract_features(x: str, t: str, grammar: str = "UNIVERSAL") -> FrozenSet[Tuple[str, str, str]]:
    """Extract sensory predicates under BASIC, ORDERED, or UNIVERSAL (Lock #1) grammar."""
    r: Set[Tuple[str, str, str]] = set()
    for z, o, _i, _j, v, _w in delta_spans(x, t):
        chars = v if v else "∅"
        for c in chars:
            for sym in ("", "C" + ud.category(c), "U" + c):
                for a, b in it.product(("", z), ("", o)):
                    r.add((a, b, sym))
        if grammar in ("ORDERED", "UNIVERSAL") and v:
            for k, c in (("F", v[0]), ("L", v[-1])):
                for b in (z, ""):
                    for s in ("C" + ud.category(c), "U" + c):
                        r.add((b, "", k + s))
        if grammar == "UNIVERSAL" and v:
            # Pylara's Lock #1: interior existential + ASCII-boundary predicates!
            has_non_ascii = any(not ch.isascii() for ch in v)
            if has_non_ascii:
                for b in (z, ""):
                    r.add((b, o, "ANY_NON_ASCII"))
                    r.add((b, "", "ANY_NON_ASCII"))
            for ch in v:
                cat_sym = "ACC" + ud.category(ch)
                for b in (z, ""):
                    r.add((b, "", cat_sym))
                    if not ch.isascii():
                        r.add((b, "", "ACC_NON_ASCII_" + ud.category(ch)))
    return frozenset(r)


def predicate_cost(g: Tuple[str, str, str]) -> int:
    a, b, c = g
    base = 3 + 2 * int(bool(a)) + 2 * int(bool(b))
    if not c:
        return base
    if c.startswith(("F", "L")):
        return base + (8 if c[1:2] == "C" else 24)
    if c.startswith(("ANY_NON_ASCII", "ACC")):
        return base + 8
    return base + (6 if c[0] == "C" else 22)


def binary_ctw_bits(seq: Sequence[int], depth: int = 4) -> float:
    """Fast binary KT-CTW code length in bits over residual parity stream."""
    nodes: Dict[str, List[int]] = defaultdict(lambda: [0, 0])
    hist = ""
    for bit in seq:
        for i in range(depth + 1):
            nodes[hist.ljust(depth, "0")[:i]][int(bit) & 1] += 1
        hist = (str(int(bit) & 1) + hist)[:depth]

    def mix(s: str) -> float:
        if s not in nodes:
            return 0.0
        ca, cb = nodes[s]
        q = (math.lgamma(ca + 0.5) + math.lgamma(cb + 0.5) - math.lgamma(ca + cb + 1.0) - 2.0 * math.lgamma(0.5)) / math.log(2.0)
        if len(s) == depth:
            return q
        w = mix(s + "0") + mix(s + "1")
        return max(q, w) + math.log2(1.0 + 2.0 ** (-abs(q - w))) - 1.0

    return -mix("")


# Fixed 12-bit empirical signature (matching Luz's alphabet.py ops)
_STR_IS_OPS = [getattr(str, s) for s in sorted(n for n in dir(str) if n.startswith("is"))]


def empirical_signature(s: str) -> int:
    sig = 0
    for idx, fn in enumerate(_STR_IS_OPS):
        if fn(s):
            sig |= 1 << idx
    return sig


def dream_score(
    g: Tuple[str, str, str],
    X: Sequence[Tuple[str, str, FrozenSet[Tuple[str, str, str]]]],
    ctx: Sequence[int],
    min_support: int = 8,
) -> float:
    """Conditional KL + CTW compressibility option value (explicitly tracks min_support suppression)."""
    z = [int(g in f) for _x, _t, f in X]
    n = sum(z)
    if min(n, len(z) - n) < min_support:
        return -1.0
    p1 = (sum(c for c, b in zip(ctx, z) if b == 1) + 0.5) / (z.count(1) + 1.0)
    p0 = (sum(c for c, b in zip(ctx, z) if b == 0) + 0.5) / (z.count(0) + 1.0)
    kl = p1 * math.log2(p1 / p0) + (1.0 - p1) * math.log2((1.0 - p1) / (1.0 - p0))
    res_parity = [sum(len(e[4]) for e in delta_spans(x, t)) % 2 for (x, t, _f), b in zip(X, z) if b]
    cnt = Counter(res_parity)
    H = sum(k * math.log2(n / k) for k in cnt.values()) if n > 0 else 0.0
    ctw_gain = max(0.0, 1.0 - binary_ctw_bits(res_parity, 4) / H) if H > 1e-9 else 0.0
    return kl + ctw_gain


def version_space_candidates(
    rows: Sequence[Tuple[str, str, int]],
    grammar: str = "UNIVERSAL",
) -> List[Tuple[Tuple[str, str, str], int]]:
    """Return ALL (predicate, polarity) hypotheses consistent with every observed (raw, canonical, label)."""
    feats_list = [(extract_features(x, t, grammar=grammar), y) for x, t, y in rows]
    gs: Set[Tuple[str, str, str]] = set().union(*(f for f, _ in feats_list))
    cands: List[Tuple[Tuple[str, str, str], int]] = []
    for g in sorted(gs, key=lambda item: (predicate_cost(item), item)):
        for b in (0, 1):
            if all(((g in f) ^ b) == y for f, y in feats_list):
                cands.append((g, b))
    return cands


def interrogate_version_space(
    V: List[Tuple[Tuple[str, str, str], int]],
    pool: Sequence[str],
    reader_fn: Callable[[str], str],
    oracle_fn: Callable[[str], int],
    grammar: str = "UNIVERSAL",
    max_questions: int = 8,
) -> Dict[str, Any]:
    """Counterfactual Sensor Interrogation: select minimax-split witness q* until V shrinks cleanly."""
    V_cur = list(V)
    questions: List[Dict[str, Any]] = []
    for _step in range(max_questions):
        if len(V_cur) <= 1:
            break
        best_q = None
        best_split = 0
        for q in pool:
            t_q = reader_fn(q)
            f_q = extract_features(q, t_q, grammar=grammar)
            ones = sum(((g in f_q) ^ pol) for g, pol in V_cur)
            sp = min(ones, len(V_cur) - ones)
            if sp > best_split:
                best_split = sp
                best_q = q
        if best_q is None or best_split == 0:
            break
        y_q = int(oracle_fn(best_q))
        t_q = reader_fn(best_q)
        f_q = extract_features(best_q, t_q, grammar=grammar)
        before = len(V_cur)
        V_cur = [(g, pol) for g, pol in V_cur if ((g in f_q) ^ pol) == y_q]
        questions.append({"q": best_q, "y": y_q, "before": before, "after": len(V_cur)})
    return {
        "initial_V_count": len(V),
        "final_V_count": len(V_cur),
        "survivors": V_cur,
        "questions_asked": questions,
        "status": "UNIQUE_PATCH" if len(V_cur) == 1 else ("FALSIFIED_ALL" if len(V_cur) == 0 else "AMBIGUOUS_MULTI_SURVIVOR"),
    }


def build_priced_archive(
    X: Sequence[Tuple[str, str, FrozenSet[Tuple[str, str, str]]]],
    ctx: Sequence[int],
    policy: str,
    seed: int,
    cap_bytes: int = ARCHIVE_CAP_B,
) -> Tuple[bytes, Dict[str, int]]:
    """Build equal-ceiling <= 2,816 B persistent archive with full byte-ledger breakdown."""
    rng = random.Random(seed)
    G = sorted(set().union(*(f for _x, _t, f in X)), key=lambda g: (predicate_cost(g), g))
    g = max(G, key=lambda item: dream_score(item, X, ctx, min_support=8)) if policy in ("Dreamer", "Hybrid_RareQuota") else None

    # Identify first-seen n=1..3 diagnostic rare signatures for Protected Rare-Event Quota
    canon_sig_counts = Counter((t, empirical_signature(x)) for x, t, _f in X)
    rare_indices = [j for j, (x, t, _f) in enumerate(X) if canon_sig_counts[(t, empirical_signature(x))] <= 2]

    order = list(range(len(X)))
    rng.shuffle(order)
    if policy == "Archivist":
        order.sort(reverse=True)
    elif policy == "Doubter":
        groups: Dict[str, Set[int]] = defaultdict(set)
        for x, t, _f in X:
            groups[t].add(empirical_signature(x))
        order.sort(key=lambda j: -len(groups[X[j][1]]))
    elif policy == "Inventor":
        seen: Counter[Any] = Counter()
        rank: Dict[int, int] = {}
        for j in order:
            z = X[j][2]
            rank[j] = seen[z]
            seen[z] += 1
        order.sort(key=rank.get)
    elif policy == "Hybrid_RareQuota":
        # Priority order: 1) Protected Rare-Event residual indices (count<=2) FIRST, then diversity/Inventor!
        rare_set = set(rare_indices)
        seen_h: Counter[Any] = Counter()
        rank_h: Dict[int, Tuple[int, int]] = {}
        for j in order:
            r_pri = 0 if j in rare_set else 1
            rank_h[j] = (r_pri, seen_h[X[j][2]])
            seen_h[X[j][2]] += 1
        order.sort(key=rank_h.get)
    elif policy in ("Minimalist", "Dreamer"):
        order = []

    header = json.dumps([1, list(g) if g else None, policy, "closed-fiber-or-refuse"], separators=(",", ":")).encode("utf-8") + b"\n"
    buf = bytearray(header)
    base_table_bytes = 0
    for x, t, f in X:
        tb = t.encode("utf-8")
        row = struct.pack("<BH", len(tb), empirical_signature(x) | ((int(g in f) if g else 0) << 12)) + tb
        buf += row
        base_table_bytes += len(row)

    assert len(buf) <= cap_bytes, f"Base table {len(buf)} exceeded {cap_bytes}"
    rare_quota_cap = 384 if policy == "Hybrid_RareQuota" else 0
    rare_bytes_used = 0
    replay_bytes_used = 0
    rare_retained = 0
    replay_retained = 0
    rare_set_all = set(rare_indices)
    for j in order:
        raw_b = X[j][0].encode("utf-8")
        entry = struct.pack("<HB", j, len(raw_b)) + raw_b
        if len(buf) + len(entry) <= cap_bytes:
            if policy == "Hybrid_RareQuota" and j in rare_set_all and (rare_bytes_used + len(entry) <= rare_quota_cap):
                buf += entry
                rare_bytes_used += len(entry)
                rare_retained += 1
            else:
                buf += entry
                replay_bytes_used += len(entry)
                replay_retained += 1

    accounting = {
        "total_bytes": len(buf),
        "header_and_policy_bytes": len(header),
        "base_table_and_tags_bytes": base_table_bytes,
        "rare_quota_bytes": rare_bytes_used,
        "replay_bytes": replay_bytes_used,
        "rare_retained_count": rare_retained,
        "replay_retained_count": replay_retained,
    }
    return bytes(buf), accounting


def wake_priced_archive(buf: bytes) -> Tuple[Optional[Tuple[str, str, str]], str, List[Tuple[str, int]], Dict[int, str]]:
    h, data = buf.split(b"\n", 1)
    epoch, g_list, policy, guard = json.loads(h.decode("utf-8"))
    assert epoch == 1 and guard == "closed-fiber-or-refuse"
    g = tuple(g_list) if g_list else None
    rows: List[Tuple[str, int]] = []
    raw: Dict[int, str] = {}
    i = 0
    for _ in range(256):
        ln, val = struct.unpack_from("<BH", data, i)
        i += 3
        rows.append((data[i : i + ln].decode("utf-8"), val))
        i += ln
    while i < len(data):
        j, ln = struct.unpack_from("<HB", data, i)
        i += 3
        raw[j] = data[i : i + ln].decode("utf-8")
        i += ln
    return (tuple(g) if g else None), policy, rows, raw
