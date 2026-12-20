"""Small, deterministic, non-neural Arc-Hybrid parser for 15B-ext."""
from __future__ import annotations

import collections
import math
import re
import time
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Sentence:
    forms: tuple[str, ...]
    upos: tuple[str, ...]
    heads: tuple[int, ...]
    rels: tuple[str, ...]


@dataclass(frozen=True)
class State:
    stack: tuple[int, ...]
    b: int
    arcs: tuple[tuple[int, int, str], ...]
    score: float


def read_conllu(path: Path) -> list[Sentence]:
    result: list[Sentence] = []
    forms: list[str] = []
    tags: list[str] = []
    heads: list[int] = []
    rels: list[str] = []
    def flush() -> None:
        if forms:
            result.append(Sentence(("<ROOT>", *forms), ("ROOT", *tags), (0, *heads), ("root", *rels)))
            forms.clear(); tags.clear(); heads.clear(); rels.clear()
    with path.open(encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line:
                flush(); continue
            if line.startswith("#"):
                continue
            cols = line.split("\t")
            if len(cols) != 10 or "-" in cols[0] or "." in cols[0]:
                continue
            try:
                idx, head = int(cols[0]), int(cols[6])
            except ValueError:
                continue
            if idx != len(forms) + 1:
                continue
            forms.append(cols[1].lower())
            tags.append(cols[3] or "X")
            heads.append(head)
            rels.append(cols[7].split(":", 1)[0] or "dep")
    flush()
    return result


def is_projective(s: Sentence) -> bool:
    arcs = [(min(i, h), max(i, h)) for i, h in enumerate(s.heads) if i and h >= 0 and h != i]
    for j, (a, b) in enumerate(arcs):
        for c, d in arcs[j + 1:]:
            if (a < c < b < d) or (c < a < d < b):
                return False
    return True


def _bucket(n: int) -> str:
    return "0" if n == 0 else "1" if n == 1 else "2" if n == 2 else "3-4" if n <= 4 else "5+"


def features(s: Sentence, stack: tuple[int, ...], b: int, arcs: tuple[tuple[int, int, str], ...]) -> tuple[str, ...]:
    n = len(s.forms)
    ss = list(stack[-3:])
    bs = list(range(b, min(n, b + 3)))
    keys: list[str] = []
    def val(idx: int, field: str) -> str:
        if idx < 0 or idx >= n:
            return "_"
        return s.forms[idx] if field == "w" else s.upos[idx]
    for k, idx in enumerate(reversed(ss)):
        pos = f"s{k}"
        keys.extend((f"{pos}w={val(idx,'w')}", f"{pos}p={val(idx,'p')}"))
    for k, idx in enumerate(bs):
        pos = f"b{k}"
        keys.extend((f"{pos}w={val(idx,'w')}", f"{pos}p={val(idx,'p')}"))
    pairs = ((ss[-1] if ss else -1, bs[0] if bs else -1, "s0b0"),
             (ss[-2] if len(ss) > 1 else -1, bs[0] if bs else -1, "s1b0"),
             (ss[-1] if ss else -1, bs[1] if len(bs) > 1 else -1, "s0b1"))
    for x, y, name in pairs:
        keys.extend((f"{name}w={val(x,'w')}|{val(y,'w')}", f"{name}p={val(x,'p')}|{val(y,'p')}"))
    if ss and bs:
        keys.append(f"dist={_bucket(bs[0]-ss[-1])}")
    children: dict[int, list[tuple[int, str]]] = collections.defaultdict(list)
    for h, d, r in arcs:
        children[h].append((d, r))
    for depth, idx in enumerate(reversed(ss)):
        kids = children.get(idx, ())
        left = [(d, r) for d, r in kids if d < idx]
        right = [(d, r) for d, r in kids if d > idx]
        name = f"s{depth}"
        keys.extend((f"{name}val={_bucket(len(kids))}",
                     f"{name}left={val(left[0][0],'p') if left else '_'}:{left[0][1] if left else '_'}",
                     f"{name}right={val(right[-1][0],'p') if right else '_'}:{right[-1][1] if right else '_'}"))
    return ("BIAS", *keys)


class Averaged:
    def __init__(self) -> None:
        self.w: dict[tuple[str, str], float] = {}
        self.totals: dict[tuple[str, str], float] = {}
        self.last: dict[tuple[str, str], int] = {}
        self.step = 0

    def score(self, feats: tuple[str, ...], label: str) -> float:
        return sum(self.w.get((f, label), 0.0) for f in feats)

    def update(self, feats: tuple[str, ...], truth: str, pred: str) -> None:
        self.step += 1
        if truth == pred:
            return
        for f, delta in ((f, 1.0) for f in feats):
            self._add((f, truth), delta)
        for f, delta in ((f, -1.0) for f in feats):
            self._add((f, pred), delta)

    def _add(self, key: tuple[str, str], delta: float) -> None:
        self.totals[key] = self.totals.get(key, 0.0) + (self.step - self.last.get(key, 0)) * self.w.get(key, 0.0)
        self.last[key] = self.step
        self.w[key] = self.w.get(key, 0.0) + delta

    def averaged_weights(self) -> dict[tuple[str, str], float]:
        out = {}
        for key, weight in self.w.items():
            total = self.totals.get(key, 0.0) + (self.step - self.last.get(key, 0)) * weight
            value = total / max(1, self.step)
            if value:
                out[key] = value
        return out


class ArcHybrid:
    def __init__(self, beam: int = 8) -> None:
        self.beam = beam
        self.trans = Averaged()
        self.rel = Averaged()
        self.rel_inventory: set[str] = set()
        self.rel_pair: dict[tuple[str, str, str], list[str]] = {}
        self.pos_counts: dict[str, collections.Counter[str]] = collections.defaultdict(collections.Counter)
        self.num_counts: dict[str, set[str]] = collections.defaultdict(set)

    def learn_lexical_tables(self, train: list[Sentence], conllu_paths: list[Path]) -> None:
        # Majority UPOS and feature-number maps are learned only from pinned TRAIN files.
        for s in train:
            for w, p in zip(s.forms[1:], s.upos[1:]):
                self.pos_counts[w][p] += 1
        for path in conllu_paths:
            with path.open(encoding="utf-8") as f:
                for line in f:
                    if not line or line.startswith("#"):
                        continue
                    c = line.rstrip("\n").split("\t")
                    if len(c) == 10 and c[0].isdigit() and c[3] in {"NOUN", "PROPN", "PRON"}:
                        feats = c[5].split("|")
                        for feat in feats:
                            if feat.startswith("Number="):
                                self.num_counts[c[1].lower()].add(feat.split("=", 1)[1])

    def train(self, train: list[Sentence], epochs: int = 3, deadline: float = 340.0) -> dict[str, int]:
        projective = [s for s in train if is_projective(s)]
        relation_pairs: dict[tuple[str, str, str], collections.Counter[str]] = collections.defaultdict(collections.Counter)
        for s in projective:
            for d in range(1, len(s.forms)):
                h = s.heads[d]
                kind = "LA" if h > d else "RA"
                relation_pairs[(s.upos[h], s.upos[d], kind)][s.rels[d]] += 1
                self.rel_inventory.add(s.rels[d])
        self.rel_pair = {k: [r for r, _ in c.most_common(6)] for k, c in relation_pairs.items()}
        for epoch in range(epochs):
            for s in projective:
                self._train_sentence(s)
                if time.process_time() > deadline:
                    raise TimeoutError("CPU cap guard reached during Arc-Hybrid fitting")
        self.trans.w = self.trans.averaged_weights()
        self.rel.w = self.rel.averaged_weights()
        return {"train_sentences": len(train), "projective_train_sentences": len(projective),
                "epochs": epochs, "transition_parameters": len(self.trans.w), "relation_parameters": len(self.rel.w)}

    @staticmethod
    def _gold_action(s: Sentence, stack: tuple[int, ...], b: int, attached: set[int],
                     children: list[list[int]]) -> tuple[str, int | None, int | None]:
        if b < len(s.forms) and stack:
            d = stack[-1]
            if d != 0 and s.heads[d] == b and all(x in attached for x in children[d]):
                return "LA", b, d
        if b < len(s.forms) and len(stack) > 1:
            h, d = stack[-2], stack[-1]
            if s.heads[d] == h and all(x in attached for x in children[d]):
                return "RA", h, d
            return "SH", None, None
        if b < len(s.forms):
            return "SH", None, None
        return "END", None, None

    def _train_sentence(self, s: Sentence) -> None:
        stack: tuple[int, ...] = (0,)
        b = 1
        arcs: tuple[tuple[int, int, str], ...] = ()
        attached: set[int] = set()
        children: list[list[int]] = [[] for _ in s.forms]
        for child in range(1, len(s.forms)):
            if 0 <= s.heads[child] < len(s.forms):
                children[s.heads[child]].append(child)
        while b < len(s.forms) or len(stack) > 1:
            gold, h, d = self._gold_action(s, stack, b, attached, children)
            feats = features(s, stack, b, arcs)
            valid = ["SH"] if b < len(s.forms) else []
            if b < len(s.forms) and stack and stack[-1] != 0:
                valid.append("LA")
            if len(stack) > 1:
                valid.append("RA")
            pred = max(valid, key=lambda x: (self.trans.score(feats, x), x))
            self.trans.update(feats, gold, pred)
            if gold == "SH":
                stack = stack + (b,); b += 1
            elif gold in ("LA", "RA") and h is not None and d is not None:
                rel_feats = self._rel_features(s, h, d, gold, feats)
                label = s.rels[d]
                rp = max(self.rel_inventory, key=lambda x: (self.rel.score(rel_feats, x), x))
                self.rel.update(rel_feats, label, rp)
                arcs = arcs + ((h, d, label),)
                attached.add(d)
                stack = stack[:-1] if gold == "RA" else stack[:-1]
            else:
                raise RuntimeError("static oracle produced invalid terminal action")

    @staticmethod
    def _rel_features(s: Sentence, h: int, d: int, kind: str, base: tuple[str, ...]) -> tuple[str, ...]:
        return tuple(base) + (f"RELK={kind}", f"RELP={s.upos[h]}>{s.upos[d]}",
                              f"RELW={s.forms[h]}>{s.forms[d]}", f"RELD={_bucket(abs(h-d))}")

    def _label(self, s: Sentence, h: int, d: int, kind: str, feats: tuple[str, ...]) -> tuple[str, float]:
        rel_feats = self._rel_features(s, h, d, kind, feats)
        labels = self.rel_pair.get((s.upos[h], s.upos[d], kind), [])
        if not labels:
            labels = sorted(self.rel_inventory)
        if not labels:
            return "dep", 0.0
        label = max(labels, key=lambda x: (self.rel.score(rel_feats, x), x))
        return label, self.rel.score(rel_feats, label)

    def parse(self, s: Sentence) -> dict[str, object]:
        n = len(s.forms)
        beam = [State((0,), 1, (), 0.0)]
        for _ in range(2 * max(0, n - 1) + 1):
            expanded: list[State] = []
            for st in beam:
                if st.b >= n and len(st.stack) == 1:
                    expanded.append(st); continue
                feats = features(s, st.stack, st.b, st.arcs)
                if st.b < n:
                    expanded.append(State(st.stack + (st.b,), st.b + 1, st.arcs,
                                          st.score + self.trans.score(feats, "SH")))
                if st.b < n and st.stack and st.stack[-1] != 0:
                    h, d = st.b, st.stack[-1]
                    lab, rscore = self._label(s, h, d, "LA", feats)
                    expanded.append(State(st.stack[:-1], st.b, st.arcs + ((h, d, lab),),
                                          st.score + self.trans.score(feats, "LA") + rscore))
                if len(st.stack) > 1:
                    h, d = st.stack[-2], st.stack[-1]
                    lab, rscore = self._label(s, h, d, "RA", feats)
                    expanded.append(State(st.stack[:-1], st.b, st.arcs + ((h, d, lab),),
                                          st.score + self.trans.score(feats, "RA") + rscore))
            expanded.sort(key=lambda x: (x.score, len(x.arcs), x.stack, x.b), reverse=True)
            beam = expanded[:self.beam]
            if not beam:
                break
        complete = [x for x in beam if x.b == n and x.stack == (0,) and len(x.arcs) == n - 1]
        if not complete:
            return {"complete": False, "margin": None, "arcs": [], "robust_arcs": []}
        complete.sort(key=lambda x: x.score, reverse=True)
        best = complete[0]
        margin = best.score - complete[1].score if len(complete) > 1 else None
        common = set(best.arcs)
        for item in complete[1:]:
            common.intersection_update(item.arcs)
        return {"complete": True, "margin": margin, "arcs": list(best.arcs),
                "robust_arcs": sorted(common), "beam_complete_count": len(complete), "score": best.score}

    def evaluate(self, sents: list[Sentence], deadline: float = 350.0) -> dict[str, object]:
        total = uas = las = complete = robust = 0
        margins: list[float] = []
        root_seen = 0
        for s in sents:
            total += len(s.forms) - 1
            out = self.parse(s)
            if out["complete"]:
                complete += 1
                pred = {d: (h, r) for h, d, r in out["arcs"]}
                for d in range(1, len(s.forms)):
                    ph, pr = pred.get(d, (-1, ""))
                    uas += int(ph == s.heads[d])
                    las += int(ph == s.heads[d] and pr == s.rels[d])
                robust += len(out["robust_arcs"])
                if out["margin"] is not None:
                    margins.append(float(out["margin"]))
                root_seen += sum(1 for h, d, _ in out["arcs"] if h == 0)
            if time.process_time() > deadline:
                raise TimeoutError("CPU cap guard reached during parser evaluation")
        return {"sentences": len(sents), "complete_parse_sentences": complete,
                "complete_parse_rate": complete / len(sents) if sents else None,
                "tokens": total, "UAS": uas / total if total else None,
                "LAS": las / total if total else None,
                "robust_arc_rate_of_tokens": robust / total if total else None,
                "root_arcs": root_seen, "mean_complete_beam_margin": sum(margins) / len(margins) if margins else None,
                "margin_count": len(margins)}


def tokenize(text: str) -> list[str]:
    return [x.lower() for x in re.findall(r"[\w]+(?:['’][\w]+)?|[^\w\s]", text, flags=re.UNICODE)]


def tag_raw(tokens: list[str], pos_counts: dict[str, collections.Counter[str]]) -> tuple[str, ...]:
    tags = ["ROOT"]
    for w in tokens:
        if re.fullmatch(r"[^\w\s]", w):
            tags.append("PUNCT")
        elif w.isdigit():
            tags.append("NUM")
        else:
            c = pos_counts.get(w)
            tags.append(max(c, key=lambda x: (c[x], x)) if c else "X")
    return tuple(tags)


def raw_sentence(text: str, pos_counts: dict[str, collections.Counter[str]]) -> Sentence:
    forms = tuple(["<ROOT>", *tokenize(text)])
    tags = tag_raw(list(forms[1:]), pos_counts)
    return Sentence(forms, tags, tuple([-1] * len(forms)), tuple(["dep"] * len(forms)))

