"""Matched extractive proposal arms. Neither arm supplies semantic verification."""
from collections import Counter
from hashlib import sha256
from pathlib import Path
import re

SELECT, MENU, TOKENS, BATCH = 8, 24, 160, 8
WORDS = re.compile(r"[\w]+(?:[-.][\w]+)*")
STOP = frozenset("the and did what which were has have was with from about whether does how after before "
                 "document documents record records this that still remained between remain their evidence".split())
HYPOTHESES = {
    "assertion": "The passage asserts or reports a specific fact or result.",
    "proposal": "The passage describes a proposal or planned work rather than a completed result.",
    "requirement": "The passage specifies a condition, requirement, or prerequisite.",
    "adverse": "The passage states a restriction, denial, exception, or withdrawal.",
    "historical": "The passage specifically reports an earlier observation or measurement.",
    "contradiction": "The passage explicitly says that two statements or reports disagree.",
}
ADVERSE = re.compile(r"\b(not|never|cannot|denied|rejected|withdrawn|withdraws|revoked|only|"
                     r"outside|excluded|except|unless|ineligible|blocked|unresolved|insufficient)\b", re.I)
REQUIREMENT = re.compile(r"\b(requires?|must|prerequisites?|subject to|at least|at most|provided that)\b", re.I)
PROPOSED = re.compile(r"\b(proposal|proposed|draft|planned|hypothetical|would|pending)\b", re.I)
HISTORY = re.compile(r"\b(historical|previously|earlier measurement|prior audit|formerly)\b", re.I)
CONFLICT = re.compile(r"\b(conflicts? with|contradicts?|disagrees? with|inconsistent with)\b", re.I)
FENCE = re.compile(r"^[ ]{0,3}(\x60{3,}|~{3,})(.*)$")


def digest(raw):
    return sha256(raw).hexdigest()


def terms(text):
    return {word for word in WORDS.findall(text.casefold()) if len(word) >= 2 and word not in STOP}


def source_blocks(raw):
    """Yield exact UTF-8 byte ranges with a conservative presentation label."""
    start, pending, heading, fence = 0, None, "", None
    for mixed in raw.splitlines(keepends=True):
        end = start + len(mixed)
        text = mixed.decode("utf-8").rstrip("\r\n")
        marker = FENCE.fullmatch(text)
        if fence is not None:
            a, code, width, during = fence
            if marker and marker[1][0] == code and len(marker[1]) >= width and not marker[2].strip():
                yield a, end, during, "literal"
                fence = None
        elif marker or not text.strip() or text.startswith(("#", "- ", "|", ">")):
            if pending is not None:
                yield pending, start, heading, "prose"
                pending = None
            if marker:
                fence = (start, marker[1][0], len(marker[1]), heading)
            elif text.startswith("#"):
                heading = text.lstrip("#").strip()
            elif text.strip():
                yield start, end, heading, "quotation" if text.startswith(">") else "prose"
        elif pending is None:
            pending = start
        start = end
    if fence is not None:
        yield fence[0], start, fence[3], "unresolved_boundary"
    elif pending is not None:
        yield pending, start, heading, "prose"


def clause_ranges(text):
    if len(text) <= 640:
        return [(0, len(text))]
    boundaries = [0] + [m.end() for m in re.finditer(r"(?<=[.!?])\s+(?=[A-Z])", text)] + [len(text)]
    return list(zip(boundaries, boundaries[1:]))


def lexical_role(text, presentation):
    if presentation in {"unresolved_boundary", "quotation"}:
        return "unresolved"
    for pattern, label in [(CONFLICT, "contradiction"), (ADVERSE, "adverse"),
                           (REQUIREMENT, "requirement"), (PROPOSED, "proposal"),
                           (HISTORY, "historical")]:
        if pattern.search(text):
            return label
    return "assertion"


def menu(case, root):
    wanted, subject = terms(case["question"]), terms(case["subject"])
    candidates, deferred = [], []
    for side in ("before", "after"):
        pin = case[side]
        path = (root / pin["path"]).resolve()
        if not path.is_relative_to(root.resolve()):
            raise ValueError("source path outside packet")
        raw = path.read_bytes()
        raw.decode("utf-8", "strict")
        if digest(raw) != pin["sha256"] or len(raw) > 2_000_000:
            raise ValueError("source pin or size")
        for a, b, heading, presentation in source_blocks(raw):
            body = raw[a:b].decode("utf-8")
            offset = a
            for lo, hi in clause_ranges(body):
                original = body[lo:hi]
                text = " ".join(original.split())
                start = offset
                end = start + len(original.encode("utf-8"))
                offset = end
                if not text:
                    continue
                ref = {"source_id": pin["source_id"], "version_id": pin["version_id"],
                       "source_sha256": pin["sha256"], "byte_start": start, "byte_end": end,
                       "span_sha256": digest(raw[start:end])}
                if len(text) > 640 or presentation == "unresolved_boundary":
                    deferred.append({"evidence": ref, "reason": "bounded_length_or_presentation"})
                    continue
                role = lexical_role(text, presentation)
                hits = terms(text)
                header = wanted & terms(heading)
                score = 4*len(wanted & hits) + 2*len(header) + len(subject & hits)
                if role in {"adverse", "requirement", "contradiction"}:
                    score += 3 if score else 1
                focus = sorted((wanted & hits) | header, key=lambda t: (-len(t), t))[:3]
                candidates.append({"text": text, "side": side, "evidence": ref, "heading": heading,
                                   "presentation": presentation, "role": role, "score": score,
                                   "facet": " ".join(focus) or (heading[:80] if heading else "documentary scope")})
    candidates.sort(key=lambda row: (-row["score"], row["evidence"]["byte_start"], row["side"]))
    selected = set()
    for side in ("before", "after"):
        rows = [i for i, row in enumerate(candidates) if row["side"] == side]
        material = [i for i in rows if candidates[i]["score"] > 3 and
                    candidates[i]["role"] in {"adverse","requirement","contradiction"}][:4]
        selected.update(material)
        selected.update([i for i in rows if i not in selected][:MENU//2-len(material)])
    chosen = [row for i, row in enumerate(candidates) if i in selected]
    deferred.extend({"evidence":row["evidence"],"reason":"outside_common_candidate_menu"}
                    for i,row in enumerate(candidates) if i not in selected)
    return chosen, deferred


class Neural:
    def __init__(self, model: Path):
        import onnxruntime as ort
        from tokenizers import Tokenizer
        self.tok = Tokenizer.from_file(str(model / "tokenizer.json"))
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 4
        opts.inter_op_num_threads = 1
        self.session = ort.InferenceSession(str(model / "onnx/model.onnx"), sess_options=opts,
                                            providers=["CPUExecutionProvider"])
        self.inputs = {item.name for item in self.session.get_inputs()}

    def score(self, pairs):
        import numpy as np
        rows = []
        for start in range(0, len(pairs), BATCH):
            batch = pairs[start:start + BATCH]
            encoded = self.tok.encode_batch(batch)
            indices = [i for i, e in enumerate(encoded) if len(e.ids) <= TOKENS]
            output = [None] * len(batch)
            if indices:
                n = max(len(encoded[i].ids) for i in indices)
                ids = np.zeros((len(indices), n), dtype=np.int64)
                mask, types = ids.copy(), ids.copy()
                for j, i in enumerate(indices):
                    seq = encoded[i]
                    ids[j, :len(seq.ids)] = seq.ids
                    mask[j, :len(seq.ids)] = 1
                    types[j, :len(seq.ids)] = seq.type_ids
                logits = self.session.run(None, {k:v for k,v in {
                    "input_ids":ids,"attention_mask":mask,"token_type_ids":types}.items()
                    if k in self.inputs})[0]
                probs = np.exp(logits - logits.max(axis=1, keepdims=True))
                probs /= probs.sum(axis=1, keepdims=True)
                for i, row in zip(indices, probs, strict=True):
                    output[i] = float(row[1])
            rows.extend(output)
        return rows


def propose(case, rows, model=None, unscored=None):
    scored = []
    if model is not None:
        hypotheses = list(HYPOTHESES.items())
        inputs = []
        for row in rows:
            context = ("Section: " + row["heading"] + ". " if row["heading"] else "") + row["text"]
            inputs.append((context, "This passage provides evidence to answer the question: " + case["question"]))
            inputs.extend((context, hypothesis) for _, hypothesis in hypotheses)
        predictions = model.score(inputs)
        width = len(hypotheses) + 1
    for i, row in enumerate(rows):
        role, score, operator_score = row["role"], row["score"], None
        if model is not None:
            rel, *scores = predictions[i*width:(i+1)*width]
            valid = [(value, label) for value, (label, _) in zip(scores, hypotheses, strict=True) if value is not None]
            if rel is None or not valid:
                if unscored is not None:
                    unscored.append({"candidate":i,"reason":"pair_exceeds_token_cap"})
                continue
            operator_score, role = max(valid)
            if row["presentation"] == "quotation":
                role = "unresolved"
            score = 1.5*rel + operator_score + 0.12*min(score, 16)
        scored.append((score, i, role, operator_score))
    largest = sorted(scored, key=lambda s: (-s[0], s[1]))
    selected, side_count = [], Counter()
    for score, i, role, operator_score in largest:
        row = rows[i]
        if side_count[row["side"]] >= SELECT//2:
            continue
        side_count[row["side"]] += 1
        polarity = "denied" if role == "adverse" and ADVERSE.search(row["text"]) else (
            "affirmed" if role == "assertion" else "unresolved")
        proposal = {
            "id": f"candidate-{i}", "proposer": "frozen-nli" if model else "lexical",
            "facet": row["facet"], "scope": case["scope"], "role": role, "polarity": polarity,
            "proposition": row["text"], "evidence": [row["evidence"]],
            "obligations": ["independent documentary interpretation"] if role != "unresolved" else ["resolve source meaning"],
        }
        selected.append({"proposal": proposal, "ranking_score": score, "operator_score": operator_score})
    return selected
