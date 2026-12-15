"""Bounded contextual menu over immutable UTF-8 source regions."""
from collections import Counter
from dataclasses import dataclass
import math
import os
from pathlib import Path
import re

from incumbent_propose import ADVERSE, REQUIREMENT, CONFLICT, digest, lexical_role, terms as incumbent_terms

REGION_LIMIT = 24
TOKEN_LIMIT = 2048
REGION_TOKENS = 320
REGION_BYTES = 1800
SOURCE_BYTES = 2_000_000
TOKENIZER = re.compile(r"\w+|[^\w\s]", re.UNICODE)
WORD = re.compile(r"[^\W_]+", re.UNICODE)
HEADER = re.compile(r"^[ ]{0,3}(#{1,6})[ \t]+(.+?)\s*$")
FENCE = re.compile(r"^[ ]{0,3}(\x60{3,}|~{3,})(.*)$")
TABLE = re.compile(r"^\s*\|.+")
LIST = re.compile(r"^\s*(?:[-+*]|\d+\.)\s+")
TIME = re.compile(r"\b(?:as of|effective|before|after|previous|current|later|until|expiry|since|at the time)\b",re.I)
LIMIT = re.compile(r"\b(?:reported|qualification|out of scope|scope|pending|withdraw\w*|reject\w*|"
                   r"denial|unchanged|no longer|still|missing|unverified|not yet)\b",re.I)
CHOICE = re.compile(r"\b(?:decision|approved|adopted|changed|replaced|requires|policy|must)\b",re.I)
STOP = frozenset(("what which did does was were and are the how this does that with when from who "
                  "about both there these those their does state document documents record records "
                  "stayed remain remains still after before recorded newly exist true which same "
                  "under expected question say says later make whether had work have older current").split())


def tokens(text):
    return len(TOKENIZER.findall(text))


def read_sources(case, root):
    root = Path(root).resolve()
    sources = {}
    for side in ("before", "after"):
        path = (root / case[side]["path"]).resolve()
        if not path.is_relative_to(root):
            raise ValueError("source path outside packet")
        with path.open("rb") as handle:
            info = os.fstat(handle.fileno())
            if info.st_size > SOURCE_BYTES:
                raise ValueError("source exceeds size bound")
            raw = handle.read(info.st_size + 1)
            if len(raw) != info.st_size:
                raise ValueError("source size changed during read")
            sources[side] = raw
    return sources


def words(text):
    def root(word):
        # Match ordinary plural forms without expanding the query into facts.
        return word[:-1] if len(word) > 4 and word.endswith("s") and not word.endswith("ss") else word
    return {root(word) for word in WORD.findall(text.casefold()) if len(word) >= 3 and word not in STOP}


@dataclass(frozen=True)
class Block:
    start: int
    end: int
    kind: str
    headings: tuple


def blocks(raw):
    headings, pending, fence = [], None, None
    output = []
    offset = 0
    for line in raw.splitlines(keepends=True):
        start, offset = offset, offset + len(line)
        literal = line.decode("utf-8").rstrip("\r\n")
        marker = FENCE.fullmatch(literal)
        if fence:
            a, code, width, path = fence
            if marker and marker[1][0] == code and len(marker[1]) >= width and not marker[2].strip():
                output.append(Block(a,offset,"fence",path))
                fence = None
            continue
        heading = HEADER.fullmatch(literal)
        if heading or marker or not literal.strip():
            if pending:
                output.append(pending)
                pending = None
            if heading:
                level = len(heading[1])
                while headings and headings[-1][0] >= level:
                    headings.pop()
                headings.append((level,start,offset,heading[2]))
            elif marker:
                fence = (start,marker[1][0],len(marker[1]),tuple(headings))
            continue
        # Separate tables and quotations from prose, preserving multiline
        # wrapped paragraphs and contiguous list items as authored.
        if TABLE.match(literal):
            kind = "table"
        elif literal.lstrip().startswith(">"):
            kind = "quotation"
        elif LIST.match(literal) or (pending and pending.kind == "list" and literal[:1].isspace()):
            kind = "list"
        else:
            kind = "prose"
        if pending and pending.kind != kind:
            output.append(pending)
            pending = None
        pending = Block(pending.start if pending else start,offset,kind,tuple(headings))
    if fence:
        output.append(Block(fence[0],len(raw),"unresolved_fence",fence[3]))
    elif pending:
        output.append(pending)
    return output


def bounded_blocks(raw, original):
    """Split large tables by intact rows, with column headers carried along."""
    result = []
    for entry in original:
        a = entry.start
        b = entry.end
        path = entry.headings
        if entry.kind == "unresolved_fence" or (
                b-a <= REGION_BYTES and tokens(raw[a:b].decode()) <= REGION_TOKENS):
            result.append(entry)
            continue
        if entry.kind == "fence":
            # A split command fence cannot retain its complete authored recipe.
            result.append(Block(a,b,"oversize_fence",path))
            continue
        parts = raw[a:b].splitlines(keepends=True)
        if entry.kind == "table" and len(parts) >= 3 and re.fullmatch(rb"[\s|:\-]+",parts[1]):
            header_end = a + len(parts[0]) + len(parts[1])
            path = (*path,(7,a,header_end,"table column context"))
        start = end = a
        used = 0
        for line in parts:
            count = tokens(line.decode())
            if end > start and (end-start+len(line) > REGION_BYTES or used+count > REGION_TOKENS):
                result.append(Block(start,end,entry.kind,path))
                start,used = end,0
            end += len(line)
            used += count
        if end > start:
            result.append(Block(start,end,entry.kind,path))
    return result


def pin_span(pin, raw, start, end):
    return {"source_id":pin["source_id"],"version_id":pin["version_id"],"source_sha256":pin["sha256"],
            "byte_start":start,"byte_end":end,"span_sha256":digest(raw[start:end])}


def windows(raw, pin, side):
    parts = bounded_blocks(raw,blocks(raw))
    results, deferred = [],[]
    for i, first in enumerate(parts):
        if first.kind in {"unresolved_fence","oversize_fence"}:
            deferred.append({"evidence":pin_span(pin,raw,first.start,first.end),"reason":first.kind})
            continue
        if first.end-first.start > REGION_BYTES:
            deferred.append({"evidence":pin_span(pin,raw,first.start,first.end),
                             "reason":"unit_exceeds_region_budget"})
            continue
        context = [(a,b) for _,a,b,_ in first.headings if b <= first.start]
        sections = [t for level,_,_,t in first.headings if level <= 6]
        head_text = " ".join(raw[a:b].decode().strip() for a,b in context)
        for j in range(i,min(i+9,len(parts))):
            last = parts[j]
            if (last.headings != first.headings or last.kind in {"unresolved_fence","oversize_fence"}
                    or last.end-first.start > REGION_BYTES):
                break
            # Region evidence is one continuous slice. Heading/column spans
            # are separate pins and charged to the same budget.
            body = raw[first.start:last.end].decode()
            cost = tokens(body)+tokens(head_text)
            if cost > REGION_TOKENS:
                if i == j:
                    deferred.append({"evidence":pin_span(pin,raw,first.start,first.end),
                                     "reason":"unit_exceeds_region_budget"})
                break
            kinds = {row.kind for row in parts[i:j+1]}
            kind = "quotation" if kinds == {"quotation"} else (
                "technical_context" if kinds & {"fence","table"} else "prose")
            display = " ".join(body.split())
            cues = set()
            if ADVERSE.search(display) or LIMIT.search(display) or REQUIREMENT.search(display):
                cues.add("qualification")
            if CONFLICT.search(display):
                cues.add("conflict")
            if TIME.search(display):
                cues.add("time")
            if CHOICE.search(display):
                cues.add("decision")
            if kind == "technical_context":
                cues.add("technical")
            results.append({"text":display,"side":side,"heading":" / ".join(sections),
                            "presentation":kind,"role":lexical_role(display,kind),
                            "evidence":pin_span(pin,raw,first.start,last.end),
                            "context":[pin_span(pin,raw,a,b) for a,b in context],
                            "cost":cost,"cues":sorted(cues)})
    return results,deferred


def select(case, sources, variant="context", token_limit=TOKEN_LIMIT):
    if not 0 < token_limit <= TOKEN_LIMIT:
        raise ValueError("token limit outside the menu contract")
    inputs, deferred = [], []
    for side in ("before","after"):
        raw = sources[side]
        pin = case[side]
        if len(raw)>SOURCE_BYTES or digest(raw)!=pin["sha256"]:
            raise ValueError("source pin or length mismatch")
        raw.decode("utf-8",errors="strict")
        candidates, omitted = windows(raw,pin,side)
        inputs+=candidates
        deferred+=omitted
    query = words(case["question"])
    subject = words(case["subject"])
    old_query = incumbent_terms(case["question"])
    old_subject = incumbent_terms(case["subject"])
    contexts = {"qualification","decision"}
    if re.search(r"\b(?:table|commands?|recipes?|script|handoff|blocks?)\b",case["question"],re.I):
        contexts.add("technical")
    if re.search(r"\b(?:differ|agree|conflict|concurrent|reverse|contradict)\w*\b",case["question"],re.I):
        contexts.add("conflict")
    if TIME.search(case["question"]):
        contexts.add("time")
    vocab = [words(item["text"]) for item in inputs]
    frequencies = Counter(term for hits in vocab for term in hits & query)
    idf = {term:math.log1p(len(inputs)/(1+frequencies[term])) for term in query}
    ranked = []
    for item,hit_words in zip(inputs,vocab,strict=True):
        terms = hit_words & query
        heading = words(item["heading"]) & query
        cue_hits = set(item["cues"]) & contexts
        # Exact same frozen lexical score/role feature used when calling the
        # old proposer on the common admitted-region adapter.
        old_hits = incumbent_terms(item["text"])
        old_heading = old_query & incumbent_terms(item["heading"])
        score = 4*len(old_query & old_hits)+2*len(old_heading)+len(old_subject & old_hits)
        if item["role"] in {"adverse","requirement","contradiction"}:
            score += 3 if score else 1
        item["score"] = score
        old_focus = (old_query & old_hits) | old_heading
        item["facet"] = " ".join(sorted(old_focus,key=lambda t:(-len(t),t))[:3]) or (item["heading"][:80] or "documentary scope")
        base_score = math.fsum(idf[t] for t in terms)+0.45*math.fsum(idf[t] for t in heading)
        base_score += min(len(subject & hit_words),4)*0.5
        if item["presentation"] == "quotation":
            base_score*=0.8
        ranked.append((item,terms,cue_hits,base_score))
    chosen, charged, counters = [],Counter(),Counter()
    seen = {"before":set(),"after":set()}
    seen_cues = {"before":set(),"after":set()}
    intervals = {"before":[],"after":[]}
    available = set(range(len(ranked)))
    # First balance the sides. The second pass reallocates unused tokens.
    for limit in (token_limit//2,token_limit):
        while len(chosen) < REGION_LIMIT:
            best = None
            for idx in available:
                row,terms,cues,score = ranked[idx]
                side = row["side"]
                cost = row["cost"]
                if charged[side]+cost > limit or charged.total()+cost > token_limit or counters[side]>=REGION_LIMIT//2:
                    continue
                ref=row["evidence"]
                start,end=ref["byte_start"],ref["byte_end"]
                if any(start < hi and lo < end for lo,hi in intervals[side]):
                    continue
                marginal = math.fsum(idf[t] for t in terms-seen[side])
                cue_gain = (2.2*len(cues-seen_cues[side])+len(cues)) if score else 0
                if variant == "relevance":
                    cue_gain = marginal = 0
                benefit = ((score + 0.65*marginal + cue_gain + 0.1) /
                           (55+cost)**0.48)
                key=(benefit,score,-idx)
                if best is None or key>best[0]:
                    best=(key,idx)
            if best is None:
                break
            i=best[1]
            row,terms,cues,_=ranked[i]
            available.remove(i)
            side=row["side"]
            ref=row["evidence"]
            intervals[side].append((ref["byte_start"],ref["byte_end"]))
            charged[side]+=row["cost"]
            counters[side]+=1
            seen[side].update(terms)
            seen_cues[side].update(cues)
            chosen.append(row)
    return chosen,{"generated_regions":len(inputs),"deferred_structural_units":deferred,
                   "token_charge":charged.total(),"token_limit":token_limit,
                   "regions_by_side":dict(counters)}


def lexical_adapter(item):
    # Same ABI as WTNS-004. Context spans stay in the menu for inspection.
    return {key:item[key] for key in (
        "text","side","evidence","heading","presentation","role","score","facet"
    )}
