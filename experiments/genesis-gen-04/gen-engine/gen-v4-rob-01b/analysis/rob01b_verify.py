#!/usr/bin/env python3
"""ROB-01B label-blind verifier. Reads only inputs/rob01b_packets.json.

Arms:
  U   unresolved baseline
  P   surface-match shortcut (diagnostic; never native identity credit)
  V1  grammar- and scope-aware verification (candidate passage + specification)
  V2  V1 + bounded explicit-relation extractor (declared vocabulary), no time
  V3  V2 + temporal validity and evidence accumulation with conflict preservation

Cost model. A source REGION is one passage (a field). Reading a region costs its
full byte length. Finding the passages that mention an identifier is a lookup
(counted separately, as a dictionary/postings probe would be). Budgets:
  low: 256 bytes, 1 region; medium: 1024 bytes, 2 regions; high: 4096 bytes, 4 regions.
Truncation policy: if the planned regions are not all read within budget, no
SAME / NOT_SAME / CONFLICT commitment is returned (reason budget_exhausted).

Feature flags for ablation: grammar, scope, relation, polarity, modality, time,
provenance. Conflict policy: 'preserve' or 'order' (first item in source order).

Evaluator labels are never loaded here.
"""
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SPEC_TITLE = "Identifier specification"

ID_RE = re.compile(r"\b([A-Za-z]{2,5})([-.])(\d{2,5})(?:-R(\d+))?\b(?![-.]\d)")
TAG_RE = re.compile(r"\(ns=([\w,]+)\)")
RANGE_RE = re.compile(r"^From (\d{4}) to (\d{4}),")
SINCE_RE = re.compile(r"^Since (\d{4}),")
MODAL_RE = re.compile(r"\b(If|Suppose|suppose|would|might|rejected|withdrawn)\b")
SEP_RE = re.compile(r"Identifiers in the (\w+) series accept '-' or '\.' between")

SPEC_EXACT = {
    "Identifiers are unique within a namespace.": "UNIQ",
    "Entities with different prefixes or numbers are distinct.": "DISJ",
    "Identifiers are case-insensitive.": "CASE",
    "Leading zeros are significant.": "ZERO",
    "A suffix -R<n> denotes a separate revision.": "REV",
}

REL_PATTERNS = [
    ("same", r"@0 (?:is|are) the same as @1\b"),
    ("same", r"@0 is identical to @1\b"),
    ("same", r"@0 is an alias of @1\b"),
    ("same", r"@0 was renamed to @1\b"),
    ("same", r"@0 is mirrored as @1\b"),
    ("neg", r"@0 is not the same as @1\b"),
    ("neg", r"@0 is not an alias of @1\b"),
    ("neg", r"@0 is distinct from @1\b"),
    ("neg", r"@0 is not @1\b"),
    ("family", r"@0 and @1 belong to the \w+ family\b"),
    ("succession", r"@0 succeeded @1\b"),
    ("fork", r"@0 is a fork of @1\b"),
    ("implements", r"@0 implements @1\b"),
    ("derived", r"@0 was derived from @1\b"),
]

BUDGETS = {"low": (256, 1), "medium": (1024, 2), "high": (4096, 4)}
ALL_FEATS = frozenset(["grammar", "scope", "relation", "polarity", "modality", "time", "provenance"])
ARMS = {
    "V1": dict(feats=frozenset(["grammar", "scope", "provenance"]), conflict="preserve", relations=False),
    "V2": dict(feats=ALL_FEATS - {"time"}, conflict="order", relations=True),
    "V3": dict(feats=ALL_FEATS, conflict="preserve", relations=True),
}
REASON_PRIORITY = [
    "budget_exhausted", "operand_not_located", "modal_excluded", "scope_mismatch", "time_outside",
    "time_unknown", "notation_unauthorized", "case_unauthorized", "leading_zero_unauthorized",
    "disjoint_unauthorized", "rev_unauthorized", "spec_missing_UNIQ", "unsupported_syntax",
    "no_applicable_statement", "provenance_withheld", "baseline", "surface_only",
]


class Id:
    __slots__ = ("raw", "prefix", "pci", "sep", "num", "rev")

    def __init__(self, raw, prefix, sep, num, rev):
        self.raw, self.prefix, self.sep, self.num, self.rev = raw, prefix, sep, num, rev
        self.pci = prefix.upper()

    @property
    def key(self):
        return (self.pci, self.num, self.rev)


def parse_ids(text):
    return [Id(m.group(0), m.group(1), m.group(2), m.group(3), m.group(4)) for m in ID_RE.finditer(text)]


def parse_one(s):
    ids = parse_ids(s)
    return ids[0] if ids else None


def scope_ok(tags, qscope, feats):
    if "scope" not in feats:
        return True
    if qscope is None:
        return not tags
    return (not tags) or (qscope in tags)


def sentence_meta(text):
    tm = TAG_RE.search(text)
    tags = set(tm.group(1).split(",")) if tm else set()
    clean = TAG_RE.sub("", text).strip()
    trange = None
    m = RANGE_RE.match(clean)
    if m:
        trange = (int(m.group(1)), int(m.group(2)))
    else:
        m = SINCE_RE.match(clean)
        if m:
            trange = (int(m.group(1)), 10 ** 9)
    modal = bool(MODAL_RE.search(clean)) or ('"' in clean)
    return tags, trange, modal, clean


def template_and_ids(clean):
    ids, out, last = [], [], 0
    for m in ID_RE.finditer(clean):
        out.append(clean[last:m.start()])
        out.append(f"@{len(ids)}")
        ids.append(Id(m.group(0), m.group(1), m.group(2), m.group(3), m.group(4)))
        last = m.end()
    out.append(clean[last:])
    return "".join(out), ids


def statements(clean):
    tmpl, ids = template_and_ids(clean)
    found = []
    for kind, pat in REL_PATTERNS:
        for m in re.finditer(pat, tmpl):
            toks = re.findall(r"@(\d)", m.group(0))
            if len(toks) == 2:
                i, j = int(toks[0]), int(toks[1])
                if i < len(ids) and j < len(ids):
                    found.append((kind, ids[i].key, ids[j].key))
    return found


class Packet:
    """Passage-structured packet. The lookup index maps an identifier key to the
    passages containing it (a lexical lookup, charged separately from reads)."""

    def __init__(self, root):
        self.root = root
        self.passages = []      # list of pid in order
        self.p_spec = {}
        self.p_sids = {}
        self.sents = {}
        self.pid_of = {}
        self.order = []
        self.lookup = {}
        for p in root["passages"]:
            pid = p["pid"]
            self.passages.append(pid)
            self.p_spec[pid] = p["title"] == SPEC_TITLE
            self.p_sids[pid] = []
            for s in p["sentences"]:
                tags, trange, modal, clean = sentence_meta(s["text"])
                self.sents[s["sid"]] = dict(sid=s["sid"], text=s["text"], tags=tags, trange=trange,
                                            modal=modal, clean=clean, spec=self.p_spec[pid], pid=pid)
                self.pid_of[s["sid"]] = pid
                self.p_sids[pid].append(s["sid"])
                self.order.append(s["sid"])
                for i in parse_ids(s["text"]):
                    self.lookup.setdefault(i.key, set()).add(pid)
        self.spec_pids = [pid for pid in self.passages if self.p_spec[pid]]

    def pbytes(self, pid):
        return sum(len(self.sents[s]["text"].encode("utf-8")) for s in self.p_sids[pid])


def read_plan(arm, pk, dec, ka, kb):
    """Return (plan of pids, lookups charged)."""
    cand_pid = pk.pid_of[dec["cand_sid"]]
    if arm == "U":
        return [], 0
    if arm == "P":
        return [cand_pid], 0
    if arm == "V1":
        return [cand_pid] + pk.spec_pids, 1
    mentions = set()
    for key in (ka.key, kb.key):
        mentions |= pk.lookup.get(key, set())
    mentions = [pid for pid in pk.passages if pid in mentions and pid != cand_pid and not pk.p_spec[pid]]
    return [cand_pid] + mentions + pk.spec_pids, 2


def read_specs(pk, read_sids):
    S = {}
    for sid in read_sids:
        s = pk.sents[sid]
        if not s["spec"]:
            continue
        t = s["text"]
        if t in SPEC_EXACT:
            S[SPEC_EXACT[t]] = (sid, None)
        else:
            m = SEP_RE.search(t)
            if m:
                S["SEP"] = (sid, m.group(1).upper())
    return S


def grammar(ka, yb, S, exhausted):
    """Return (polarity or None, provenance sids, reason or None)."""
    def why(reason):
        return "budget_exhausted" if exhausted else reason

    same_pci = ka.pci == yb.pci
    num_eq = ka.num == yb.num
    rev_eq = ka.rev == yb.rev
    if same_pci and num_eq and rev_eq:
        prov = []
        if ka.sep != yb.sep:
            if "SEP" in S and S["SEP"][1] == ka.pci:
                prov.append(S["SEP"][0])
            else:
                return None, [], why("notation_unauthorized")
        if ka.prefix != yb.prefix:
            if "CASE" in S:
                prov.append(S["CASE"][0])
            else:
                return None, [], why("case_unauthorized")
        if "UNIQ" not in S:
            return None, [], why("spec_missing_UNIQ")
        return "pos", [S["UNIQ"][0]] + prov, None
    if not same_pci or not num_eq:
        if "DISJ" not in S:
            return None, [], why("disjoint_unauthorized")
        prov = [S["DISJ"][0]]
        if same_pci and ka.num != yb.num and ka.num.lstrip("0") == yb.num.lstrip("0"):
            if "ZERO" not in S:
                return None, [], why("leading_zero_unauthorized")
            prov.append(S["ZERO"][0])
        return "neg", prov, None
    if "REV" not in S:
        return None, [], why("rev_unauthorized")
    return "neg", [S["REV"][0]], None


def run(pk, dec, arm, budget, feats=None, conflict=None, relations=None, plan_override=None,
        withhold=True):
    """Evaluate one decision under one arm and budget."""
    if arm in ("U", "P"):
        feats = feats or frozenset()
        conflict = conflict or "preserve"
        relations = False
    elif feats is None:
        cfg = ARMS[arm]
        feats, conflict = cfg["feats"], conflict or cfg["conflict"]
        relations = cfg["relations"] if relations is None else relations
    conflict = conflict or "preserve"
    relations = True if relations is None else relations

    ka, kb = parse_one(dec["a"]), parse_one(dec["b"])
    if arm == "U":
        return dict(state="UNRESOLVED", reason="baseline", prov=[], relations=[], read=[], bytes=0,
                    exhausted=False, lookups=0)
    if ka is None or kb is None:
        return dict(state="UNRESOLVED", reason="operand_not_located", prov=[], relations=[], read=[],
                    bytes=0, exhausted=False, lookups=0)

    if plan_override is not None:
        plan, lookups = plan_override, 0
    else:
        plan, lookups = read_plan(arm, pk, dec, ka, kb)
    max_bytes, max_regions = BUDGETS[budget] if isinstance(budget, str) else budget
    read_pids, used, exhausted = [], 0, False
    for pid in plan:
        nb = pk.pbytes(pid)
        if len(read_pids) + 1 > max_regions or used + nb > max_bytes:
            exhausted = True
            break
        read_pids.append(pid)
        used += nb
    read = [sid for pid in read_pids for sid in pk.p_sids[pid]]
    cand = dec["cand_sid"]
    if pk.pid_of[cand] not in read_pids:
        return dict(state="UNRESOLVED", reason="budget_exhausted", prov=[], relations=[], read=read,
                    bytes=used, exhausted=True, lookups=lookups)

    yb = None
    for i in parse_ids(pk.sents[cand]["text"]):
        if i.raw == dec["b"]:
            yb = i
            break
    if yb is None:
        for i in parse_ids(pk.sents[cand]["text"]):
            if i.key == kb.key:
                yb = i
                break
    if yb is None:
        return dict(state="UNRESOLVED", reason="operand_not_located", prov=[], relations=[], read=read,
                    bytes=used, exhausted=exhausted, lookups=lookups)

    if arm == "P":
        st = "SAME" if ka.key == yb.key else "UNRESOLVED"
        return dict(state=st, reason="surface_only", prov=[cand] if st == "SAME" else [], relations=[],
                    read=read, bytes=used, exhausted=exhausted, lookups=lookups)

    S = read_specs(pk, read)
    items, rel_tags, reasons = [], [], []
    cand_tags = pk.sents[cand]["tags"]
    qscope, qtime = dec.get("scope"), dec.get("time")

    if "grammar" in feats:
        if not scope_ok(cand_tags, qscope, feats):
            reasons.append("scope_mismatch")
        else:
            pol, prov, reason = grammar(ka, yb, S, exhausted)
            if pol:
                items.append((pk.order.index(prov[0]), pol, prov, "grammar"))
            elif reason:
                reasons.append(reason)

    keys = frozenset([ka.key, kb.key])
    if relations:
        for sid in read:
            s = pk.sents[sid]
            if s["spec"]:
                continue
            ids_here = {i.key for i in parse_ids(s["text"])}
            matched = [st for st in statements(s["clean"]) if frozenset([st[1], st[2]]) == keys]
            if not matched:
                if keys <= ids_here:
                    reasons.append("unsupported_syntax")
                continue
            for kind, _, _ in matched:
                if "modality" in feats and s["modal"]:
                    reasons.append("modal_excluded")
                    continue
                if not scope_ok(s["tags"], qscope, feats):
                    reasons.append("scope_mismatch")
                    continue
                if "time" in feats and s["trange"] is not None:
                    if qtime is None:
                        reasons.append("time_unknown")
                        continue
                    lo, hi = s["trange"]
                    if not (lo <= qtime <= hi):
                        reasons.append("time_outside")
                        continue
                if kind in ("same", "neg"):
                    pol = "pos" if kind == "same" else "neg"
                    if "polarity" not in feats and pol == "neg":
                        pol = "pos"
                    items.append((pk.order.index(sid), pol, [sid], "relation"))
                else:
                    rel_tags.append(kind)

    pos = [i for i in items if i[1] == "pos"]
    neg = [i for i in items if i[1] == "neg"]
    rel_out = sorted(set(rel_tags))
    if not pos and not neg:
        cause = [r for r in REASON_PRIORITY if r in reasons]
        reason = cause[0] if cause else "no_applicable_statement"
        return dict(state="UNRESOLVED", reason=reason, prov=[], relations=rel_out, read=read,
                    bytes=used, exhausted=exhausted, lookups=lookups)
    if pos and neg:
        if conflict == "preserve":
            state = "CONFLICT"
            prov = sorted({p for i in items for p in i[2]}, key=lambda x: pk.order.index(x))
        else:
            first = min(items, key=lambda i: i[0])
            state = "SAME" if first[1] == "pos" else "NOT_SAME"
            prov = first[2]
    elif pos:
        state = "SAME"
        prov = sorted({p for i in pos for p in i[2]}, key=lambda x: pk.order.index(x))
    else:
        state = "NOT_SAME"
        prov = sorted({p for i in neg for p in i[2]}, key=lambda x: pk.order.index(x))

    if withhold and exhausted:
        return dict(state="UNRESOLVED", reason="budget_exhausted", prov=[], relations=rel_out, read=read,
                    bytes=used, exhausted=True, lookups=lookups)
    if "provenance" not in feats:
        return dict(state="UNRESOLVED", reason="provenance_withheld", prov=[], relations=rel_out,
                    read=read, bytes=used, exhausted=exhausted, lookups=lookups)
    return dict(state=state, reason=None, prov=prov, relations=rel_out, read=read, bytes=used,
                exhausted=exhausted, lookups=lookups)


def load_packets(path=None):
    path = path or os.path.join(ROOT, "inputs", "rob01b_packets.json")
    with open(path, encoding="utf-8") as f:
        return json.load(f)["roots"]


def evaluate_all(roots, arms=("U", "P", "V1", "V2", "V3"), budgets=("low", "medium", "high")):
    out = {}
    for r in roots:
        pk = Packet(r)
        for dec in r["decisions"]:
            for arm in arms:
                buds = ("low", "medium", "high") if arm in ("U", "P") else budgets
                for bud in buds:
                    out[f"{dec['did']}|{arm}|{bud}"] = run(pk, dec, arm, bud)
    return out


if __name__ == "__main__":
    roots = load_packets()
    res = evaluate_all(roots)
    outp = os.path.join(ROOT, "raw", "rob01b", "verify_all.json")
    os.makedirs(os.path.dirname(outp), exist_ok=True)
    with open(outp, "w", encoding="utf-8") as f:
        json.dump(res, f, indent=0)
    print("decision-arm-budget records:", len(res))
    print("written", outp)
