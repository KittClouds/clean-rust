"""WTNS-007: Bounded Contextual Menu Admission Repairs (R1, R2, R3).

Repairs the three menu-admission mechanisms diagnosed in WTNS-006 Step 1 while keeping
the pair budgets unchanged (`REGION_LIMIT = 24`, `TOKEN_LIMIT = 2048`) and keeping the
frozen WTNS-006 proposer (`obligation_ranked_k8`) untouched:

  R1 (`decouple_headers`):
      Decouple repeated breadcrumb heading tokens from the per-region body token ceiling
      during candidate window generation, and charge each unique pinned context span
      at most once per side against the menu token budget (no phantom double-charging).
      Also allow intact table-plus-explanation blocks up to `TABLE_BODY_TOKENS` while
      strictly enforcing `REGION_BYTES` and full menu token accounting.

  R2 (`anti_occlusion`):
      Prevent small sub-windows from permanently occluding more valuable complete parent
      regions by supporting exact-budget interval subsumption (upgrading contained
      sub-windows `{S_1..S_m}` to a strictly containing parent window `W` on net marginal
      token delta) and gentler length normalization with structural completeness support.

  R3 (`cross_heading`):
      Bounded adjacent-section cross-heading consolidation: after clean single-heading
      selection, merge directly contiguous selected sibling sections (separated ONLY by
      a Markdown heading line and whitespace, zero skipped body blocks, shared root H1,
      at most 1 heading transition, `<= CROSS_HEADING_BYTES = 2048` bytes and
      `<= CROSS_HEADING_TOKENS = 540` body tokens) into a single intact cross-heading
      region without combinatorial candidate explosion or unrequested document expansion.
"""
from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
from hashlib import sha256
import math
import re
from typing import Any

REGION_LIMIT = 24
TOKEN_LIMIT = 2048
REGION_TOKENS = 360          # Single-section non-table body token cap (body only, headers decoupled!)
TABLE_BODY_TOKENS = 720      # Intact Markdown table + explanation body cap (strictly <= REGION_BYTES & charged in full!)
REGION_BYTES = 1800          # Unchanged single-section byte ceiling
CROSS_HEADING_BYTES = 2048   # Strictly bounded cross-heading byte ceiling (max 1 transition)
CROSS_HEADING_TOKENS = 540   # Strictly bounded cross-heading body token ceiling
SOURCE_BYTES = 2_000_000

TOKENIZER = re.compile(r"\w+|[^\w\s]", re.UNICODE)
WORD = re.compile(r"[^\W_]+", re.UNICODE)
HEADER = re.compile(r"^[ ]{0,3}(#{1,6})[ \t]+(.+?)\s*$")
FENCE = re.compile(r"^[ ]{0,3}(`{3,}|~{3,})(.*)$")
TABLE = re.compile(r"^\s*\|.+")
LIST = re.compile(r"^\s*(?:[-+*]|\d+\.)\s+")

ADVERSE = re.compile(
    r"\b(not|never|cannot|denied|rejected|withdrawn|withdraws|revoked|only|"
    r"outside|excluded|except|unless|ineligible|blocked|unresolved|insufficient|"
    r"prohibited|forbidden|caveat|floor|degrade\w*|slower|zero\s+learner)\b",
    re.I,
)
REQUIREMENT = re.compile(r"\b(requires?|must|prerequisites?|subject to|at least|at most|provided that)\b", re.I)
CONFLICT = re.compile(
    r"\b(conflicts?\s+with|contradicts?|disagrees?\s+with|inconsistent|incompatible|"
    r"only\s+thing\s+that\s+changed|only\s+difference|only\s+change|prints?\s+negative)\b",
    re.I,
)
TIME = re.compile(r"\b(?:as of|effective|before|after|previous|current|later|until|expiry|since|at the time|cutoff|horizon|24[- ]?hour)\b", re.I)
LIMIT = re.compile(
    r"\b(?:reported|qualification|out of scope|scope|pending|withdraw\w*|reject\w*|"
    r"denial|unchanged|no longer|still|missing|unverified|not yet|caveat|cost|overhead|allocation)\b",
    re.I,
)
CHOICE = re.compile(r"\b(?:decision|approved|adopted|changed|replaced|requires|policy|must|criterion|met|not met)\b", re.I)

STOP = frozenset((
    "what which did does was were and are the how this does that with when from who "
    "about both there these those their does state document documents record records "
    "stayed remain remains still after before recorded newly exist true which same "
    "under expected question say says later make whether had work have older current"
).split())


def digest(raw: bytes) -> str:
    return sha256(raw).hexdigest()


def tokens(text: str) -> int:
    return len(TOKENIZER.findall(text))


def words(text: str) -> set[str]:
    def root(w: str) -> str:
        return w[:-1] if len(w) > 4 and w.endswith("s") and not w.endswith("ss") else w
    return {root(w) for w in WORD.findall(text.casefold()) if len(w) >= 3 and w not in STOP}


@dataclass(frozen=True)
class Block:
    start: int
    end: int
    kind: str
    headings: tuple


def blocks(raw: bytes) -> list[Block]:
    headings: list[tuple[int, int, int, str]] = []
    pending: Block | None = None
    fence: tuple[int, str, int, tuple] | None = None
    output: list[Block] = []
    offset = 0
    for line in raw.splitlines(keepends=True):
        start, offset = offset, offset + len(line)
        literal = line.decode("utf-8").rstrip("\r\n")
        marker = FENCE.fullmatch(literal)
        if fence:
            a, code, width, path = fence
            if marker and marker[1][0] == code and len(marker[1]) >= width and not marker[2].strip():
                output.append(Block(a, offset, "fence", path))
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
                headings.append((level, start, offset, heading[2]))
            elif marker:
                fence = (start, marker[1][0], len(marker[1]), tuple(headings))
            continue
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
        pending = Block(pending.start if pending else start, offset, kind, tuple(headings))
    if fence:
        output.append(Block(fence[0], len(raw), "unresolved_fence", fence[3]))
    elif pending:
        output.append(pending)
    return output


def bounded_blocks(raw: bytes, original: list[Block], decouple_headers: bool) -> list[Block]:
    """Keep intact tables and prose blocks up to byte/token limits without splitting intact tables prematurely."""
    result: list[Block] = []
    for entry in original:
        a, b, path = entry.start, entry.end, entry.headings
        tok_cap = (TABLE_BODY_TOKENS if entry.kind == "table" else REGION_TOKENS) if decouple_headers else 320
        if entry.kind == "unresolved_fence" or (
            b - a <= REGION_BYTES and tokens(raw[a:b].decode("utf-8")) <= tok_cap
        ):
            result.append(entry)
            continue
        if entry.kind == "fence":
            result.append(Block(a, b, "oversize_fence", path))
            continue
        parts = raw[a:b].splitlines(keepends=True)
        if entry.kind == "table" and len(parts) >= 3 and re.fullmatch(rb"[\s|:\-]+", parts[1]):
            header_end = a + len(parts[0]) + len(parts[1])
            path = (*path, (7, a, header_end, "table column context"))
        start = end = a
        used = 0
        for line in parts:
            count = tokens(line.decode("utf-8"))
            if end > start and (end - start + len(line) > REGION_BYTES or used + count > tok_cap):
                result.append(Block(start, end, entry.kind, path))
                start, used = end, 0
            end += len(line)
            used += count
        if end > start:
            result.append(Block(start, end, entry.kind, path))
    return result


def pin_span(pin: dict, raw: bytes, start: int, end: int) -> dict:
    return {
        "source_id": pin["source_id"],
        "version_id": pin["version_id"],
        "source_sha256": pin["sha256"],
        "byte_start": start,
        "byte_end": end,
        "span_sha256": digest(raw[start:end]),
    }


def _heading_path_key(headings: tuple) -> tuple:
    return tuple((lvl, a, b) for lvl, a, b, _ in headings if lvl <= 6)


def _extract_cues(display: str, kind: str) -> list[str]:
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
    return sorted(cues)


def generate_windows(
    raw: bytes,
    pin: dict,
    side: str,
    incumbent_mod: Any,
    decouple_headers: bool = True,
) -> tuple[list[dict], list[dict]]:
    """Generate clean single-heading candidate windows (fast, tight, zero cross-heading occlusion)."""
    parts = bounded_blocks(raw, blocks(raw), decouple_headers=decouple_headers)
    results: list[dict] = []
    deferred: list[dict] = []

    ctx_span_cache: dict[tuple[int, int], tuple[dict, int]] = {}

    def get_ctx(a: int, b: int) -> tuple[dict, int]:
        key = (a, b)
        if key not in ctx_span_cache:
            txt = raw[a:b].decode("utf-8").strip()
            ctx_span_cache[key] = (pin_span(pin, raw, a, b), tokens(txt))
        return ctx_span_cache[key]

    max_span_blocks = 10

    for i, first in enumerate(parts):
        if first.kind in {"unresolved_fence", "oversize_fence"}:
            deferred.append({"evidence": pin_span(pin, raw, first.start, first.end), "reason": first.kind})
            continue
        if first.end - first.start > REGION_BYTES:
            deferred.append({"evidence": pin_span(pin, raw, first.start, first.end), "reason": "unit_exceeds_region_budget"})
            continue

        first_hkey = _heading_path_key(first.headings)
        first_ctx_coords = [(a, b) for _, a, b, _ in first.headings if b <= first.start]
        first_head_tokens = sum(get_ctx(a, b)[1] for a, b in first_ctx_coords)
        sections = [t for lvl, _, _, t in first.headings if lvl <= 6]
        root_h1 = first_hkey[0] if first_hkey else None

        for j in range(i, min(i + max_span_blocks, len(parts))):
            last = parts[j]
            if last.kind in {"unresolved_fence", "oversize_fence"}:
                break
            if _heading_path_key(last.headings) != first_hkey:
                break
            if last.end - first.start > REGION_BYTES:
                break

            kinds = {row.kind for row in parts[i:j + 1]}
            body_bytes = raw[first.start:last.end]
            body = body_bytes.decode("utf-8")
            body_tok = tokens(body)

            if decouple_headers:
                tok_cap = TABLE_BODY_TOKENS if "table" in kinds else REGION_TOKENS
                # Repair 1: Check ONLY body_tok against the per-region body budget!
                if body_tok > tok_cap:
                    if i == j:
                        deferred.append({
                            "evidence": pin_span(pin, raw, first.start, first.end),
                            "reason": "unit_exceeds_region_budget",
                        })
                    break
            else:
                if body_tok + first_head_tokens > 320:
                    if i == j:
                        deferred.append({
                            "evidence": pin_span(pin, raw, first.start, first.end),
                            "reason": "unit_exceeds_region_budget",
                        })
                    break

            ctx_coords = list(first_ctx_coords)
            for lvl, a, b, _ in last.headings:
                if lvl == 7 and b <= first.start and (a, b) not in ctx_coords:
                    ctx_coords.append((a, b))
            ctx_spans = [get_ctx(a, b)[0] for a, b in ctx_coords]
            ctx_tok = sum(get_ctx(a, b)[1] for a, b in ctx_coords)

            kind = "quotation" if kinds == {"quotation"} else (
                "technical_context" if kinds & {"fence", "table"} else "prose"
            )
            display = " ".join(body.split())
            cues = _extract_cues(display, kind)

            results.append({
                "text": display,
                "side": side,
                "heading": " / ".join(sections),
                "presentation": kind,
                "role": incumbent_mod.lexical_role(display, kind),
                "evidence": pin_span(pin, raw, first.start, last.end),
                "context": ctx_spans,
                "body_tokens": body_tok,
                "header_tokens": ctx_tok,
                "cost": body_tok + ctx_tok,
                "cues": cues,
                "block_count": j - i + 1,
                "has_structured_block": bool(kinds & {"table", "list", "quotation"}),
                "cross_heading": False,
                "root_h1": root_h1,
            })
    return results, deferred


def _compute_dedup_token_charge(rows: list[dict], raw: dict[str, bytes], decouple_headers: bool) -> tuple[int, dict[str, int]]:
    """Compute exact honest token charge for a set of menu rows.

    When `decouple_headers` (R1) is enabled, every unique pinned context span (heading or
    table header) on a side is charged AT MOST ONCE, instead of double-charging repeated
    breadcrumb headings on every region under the same section. Every primary region body
    is always charged in full.
    """
    if not decouple_headers:
        by_side = {"before": 0, "after": 0}
        for r in rows:
            by_side[r["side"]] += r["cost"]
        return by_side["before"] + by_side["after"], by_side

    by_side = {"before": 0, "after": 0}
    seen_ctx: dict[str, set[tuple[int, int]]] = {"before": set(), "after": set()}
    for r in rows:
        side = r["side"]
        by_side[side] += r["body_tokens"]
        for c in r.get("context", []):
            key = (c["byte_start"], c["byte_end"])
            if key not in seen_ctx[side]:
                seen_ctx[side].add(key)
                by_side[side] += tokens(raw[side][c["byte_start"]:c["byte_end"]].decode("utf-8").strip())
    return by_side["before"] + by_side["after"], by_side


def _gap_is_single_heading_transition(raw: bytes, gap_start: int, gap_end: int) -> tuple[bool, list[str]]:
    """Return True iff `raw[gap_start:gap_end]` contains ONLY whitespace and >= 1 Markdown heading line(s)
    (with ZERO skipped prose/table/list/fence lines) and at most 2 heading lines (e.g. H2 + H3)."""
    if gap_end < gap_start:
        return False, []
    gap_text = raw[gap_start:gap_end].decode("utf-8")
    headings_found: list[str] = []
    for line in gap_text.splitlines():
        s = line.strip()
        if not s:
            continue
        m = HEADER.fullmatch(line.rstrip("\r\n"))
        if not m:
            return False, []
        headings_found.append(m[2])
    if 1 <= len(headings_found) <= 2:
        return True, headings_found
    return False, []


def _consolidate_cross_heading(
    chosen_rows: list[dict],
    case: dict,
    sources: dict[str, bytes],
    incumbent_mod: Any,
    token_limit: int,
    decouple_headers: bool,
) -> list[dict]:
    """Repair 3 (Bounded Cross-Heading Consolidation):

    Merge directly contiguous already-selected sibling sections `(A, B)` on the same side when:
      1. `raw[A.end : B.start]` contains ONLY whitespace + 1–2 Markdown heading line(s)
         (ZERO skipped prose blocks — zero unrequested document expansion!),
      2. Neither `A` nor `B` is unheaded frontmatter (`len(heading parts) >= 2` for `A`),
      3. `A` and `B` share the same root H1 heading (cannot bridge unrelated documents),
      4. Neither `A` nor `B` has already crossed a heading boundary (max 1 transition total),
      5. Both `A` and `B` carry genuine query/subject relevance (`score > 0`) AND share
         lexical/structural continuity (`shared (query|subject) terms >= 1` OR shared
         subsection parent H2 with `>= 2` shared content words),
      6. Merged span `[A.start : B.end]` obeys `<= CROSS_HEADING_BYTES` (2048 B) and
         `<= CROSS_HEADING_TOKENS` (540 body tokens),
      7. At most `MAX_CROSS_HEADING_PER_SIDE = 2` consolidations per side (prevents
         collapsing an entire document into coarse super-blocks),
      8. Total deduplicated menu token charge stays `<= token_limit`.
    Pairs are prioritized by continuity strength (not arbitrary left-to-right byte order).
    """
    MAX_CROSS_HEADING_PER_SIDE = 2
    old_query = incumbent_mod.terms(case["question"])
    old_subject = incumbent_mod.terms(case["subject"])
    q_words = words(case["question"])
    s_words = words(case["subject"])
    qs_words = q_words | s_words

    rows = list(chosen_rows)
    merges_by_side = {"before": 0, "after": 0}

    while True:
        best_candidate = None  # (priority_key, side, trial_rows)
        for side in ("before", "after"):
            if merges_by_side[side] >= MAX_CROSS_HEADING_PER_SIDE:
                continue
            raw = sources[side]
            pin = case[side]
            side_indices = [idx for idx, r in enumerate(rows) if r["side"] == side]
            side_indices.sort(key=lambda idx: rows[idx]["evidence"]["byte_start"])

            for k in range(len(side_indices) - 1):
                i_a, i_b = side_indices[k], side_indices[k + 1]
                ra, rb = rows[i_a], rows[i_b]
                if ra.get("cross_heading") or rb.get("cross_heading"):
                    continue
                # Never swallow unheaded document frontmatter into a real section
                a_secs = [p for p in ra["heading"].split(" / ") if p]
                b_secs = [p for p in rb["heading"].split(" / ") if p]
                if len(a_secs) < 2 or len(b_secs) < 2:
                    continue
                if ra.get("root_h1") and rb.get("root_h1") and ra["root_h1"] != rb["root_h1"]:
                    continue
                # Require genuine positive relevance on BOTH sections
                if ra.get("score", 0) <= 0 or rb.get("score", 0) <= 0:
                    continue

                a_lo, a_hi = ra["evidence"]["byte_start"], ra["evidence"]["byte_end"]
                b_lo, b_hi = rb["evidence"]["byte_start"], rb["evidence"]["byte_end"]
                if b_hi - a_lo > CROSS_HEADING_BYTES:
                    continue
                ok_gap, gap_heads = _gap_is_single_heading_transition(raw, a_hi, b_lo)
                if not ok_gap:
                    continue

                # Continuity gate: must share query/subject terms or share a parent H2 + content words
                wa = words(ra["text"] + " " + ra["heading"])
                wb = words(rb["text"] + " " + rb["heading"])
                shared_qs = (wa & wb) & qs_words
                shared_content = wa & wb
                same_h2_parent = len(a_secs) >= 2 and len(b_secs) >= 2 and a_secs[:2] == b_secs[:2]
                if len(shared_qs) < 2 and not (same_h2_parent and len(shared_content) >= 2):
                    continue
                # Require BOTH sections to actually hit at least 1 query/subject word so filler siblings
                # are never pulled into an adverse/relevant section.
                if not (wa & qs_words) or not (wb & qs_words):
                    continue

                merged_body = raw[a_lo:b_hi].decode("utf-8")
                merged_tok = tokens(merged_body)
                if merged_tok > CROSS_HEADING_TOKENS:
                    continue

                display = " ".join(merged_body.split())
                kinds = {ra["presentation"], rb["presentation"]}
                pres = "technical_context" if "technical_context" in kinds else (
                    "quotation" if kinds == {"quotation"} else "prose"
                )
                sec_parts = list(a_secs)
                for gh in gap_heads:
                    if gh not in sec_parts:
                        sec_parts.append(gh)
                merged_heading = " / ".join(sec_parts)

                merged_ctx = [c for c in ra.get("context", []) if c["byte_end"] <= a_lo]
                ctx_tok = sum(tokens(raw[c["byte_start"]:c["byte_end"]].decode("utf-8").strip()) for c in merged_ctx)

                old_hits = incumbent_mod.terms(display)
                old_heading = old_query & incumbent_mod.terms(merged_heading)
                lex_score = 4 * len(old_query & old_hits) + 2 * len(old_heading) + len(old_subject & old_hits)
                merged_role = incumbent_mod.lexical_role(display, pres)
                if merged_role in {"adverse", "requirement", "contradiction"}:
                    lex_score += 3 if lex_score else 1
                old_focus = (old_query & old_hits) | old_heading
                facet = " ".join(sorted(old_focus, key=lambda t: (-len(t), t))[:3]) or (
                    merged_heading[:80] or "documentary scope"
                )

                merged_row = {
                    "text": display,
                    "side": side,
                    "heading": merged_heading,
                    "presentation": pres,
                    "role": merged_role,
                    "score": lex_score,
                    "facet": facet,
                    "evidence": pin_span(pin, raw, a_lo, b_hi),
                    "context": merged_ctx,
                    "body_tokens": merged_tok,
                    "header_tokens": ctx_tok,
                    "cost": merged_tok + ctx_tok,
                    "cues": _extract_cues(display, pres),
                    "block_count": ra.get("block_count", 1) + rb.get("block_count", 1),
                    "has_structured_block": ra.get("has_structured_block", False) or rb.get("has_structured_block", False),
                    "cross_heading": True,
                    "root_h1": ra.get("root_h1"),
                }

                keep_pos = min(i_a, i_b)
                trial = [
                    merged_row if idx == keep_pos else r
                    for idx, r in enumerate(rows)
                    if idx != max(i_a, i_b)
                ]
                tot_tok, _ = _compute_dedup_token_charge(trial, sources, decouple_headers)
                if tot_tok <= token_limit:
                    # Prefer strongest shared query/subject continuity + highest combined relevance
                    priority = (len(shared_qs), int(same_h2_parent), ra["score"] + rb["score"], -a_lo)
                    if best_candidate is None or priority > best_candidate[0]:
                        best_candidate = (priority, side, trial)

        if best_candidate is None:
            break
        _, chosen_side, rows = best_candidate
        merges_by_side[chosen_side] += 1

    return rows


def select_v07(
    case: dict,
    sources: dict[str, bytes],
    incumbent_mod: Any,
    token_limit: int = TOKEN_LIMIT,
    decouple_headers: bool = True,
    anti_occlusion: bool = True,
    cross_heading: bool = True,
) -> tuple[list[dict], dict]:
    """Select bounded contextual menu regions with configurable R1/R2/R3 repair toggles."""
    if not 0 < token_limit <= TOKEN_LIMIT:
        raise ValueError("token limit outside the menu contract")

    inputs: list[dict] = []
    deferred: list[dict] = []
    for side in ("before", "after"):
        raw = sources[side]
        pin = case[side]
        if len(raw) > SOURCE_BYTES or digest(raw) != pin["sha256"]:
            raise ValueError("source pin or length mismatch")
        raw.decode("utf-8", errors="strict")
        cands, omitted = generate_windows(
            raw, pin, side, incumbent_mod,
            decouple_headers=decouple_headers,
        )
        inputs.extend(cands)
        deferred.extend(omitted)

    query = words(case["question"])
    subject = words(case["subject"])
    old_query = incumbent_mod.terms(case["question"])
    old_subject = incumbent_mod.terms(case["subject"])

    contexts = {"qualification", "decision"}
    if re.search(r"\b(?:table|commands?|recipes?|script|handoff|blocks?|metrics?|deltas?|scores?)\b", case["question"], re.I):
        contexts.add("technical")
    if re.search(r"\b(?:differ|agree|conflict|concurrent|reverse|contradict|incompatible|isolate)\w*\b", case["question"], re.I):
        contexts.add("conflict")
    if TIME.search(case["question"]):
        contexts.add("time")

    vocab = [words(item["text"]) for item in inputs]
    frequencies = Counter(term for hits in vocab for term in hits & query)
    idf = {term: math.log1p(len(inputs) / (1 + frequencies[term])) for term in query}

    ranked = []
    for item, hit_words in zip(inputs, vocab, strict=True):
        q_terms_hit = hit_words & query
        h_terms_hit = words(item["heading"]) & query
        cue_hits = set(item["cues"]) & contexts

        # Preserve exact WTNS-004/005 lexical score & facet fields for downstream compatibility
        old_hits = incumbent_mod.terms(item["text"])
        old_heading = old_query & incumbent_mod.terms(item["heading"])
        lex_score = 4 * len(old_query & old_hits) + 2 * len(old_heading) + len(old_subject & old_hits)
        if item["role"] in {"adverse", "requirement", "contradiction"}:
            lex_score += 3 if lex_score else 1
        item["score"] = lex_score
        old_focus = (old_query & old_hits) | old_heading
        item["facet"] = " ".join(sorted(old_focus, key=lambda t: (-len(t), t))[:3]) or (
            item["heading"][:80] or "documentary scope"
        )

        base_score = math.fsum(idf[t] for t in q_terms_hit) + 0.45 * math.fsum(idf[t] for t in h_terms_hit)
        base_score += min(len(subject & hit_words), 4) * 0.5
        if item["presentation"] == "quotation":
            base_score *= 0.8
        # R2 structural completeness: modest bonus for cohesive multi-block sections
        if anti_occlusion and base_score > 0 and item["block_count"] >= 2:
            base_score += min(item["block_count"] - 1, 4) * 0.22
        ranked.append((item, q_terms_hit, cue_hits, base_score))

    chosen_indices: list[int] = []
    available = set(range(len(ranked)))

    ctx_tok_lookup: dict[tuple[str, int, int], int] = {}
    for item in inputs:
        s = item["side"]
        for c in item["context"]:
            k = (s, c["byte_start"], c["byte_end"])
            if k not in ctx_tok_lookup:
                ctx_tok_lookup[k] = tokens(sources[s][c["byte_start"]:c["byte_end"]].decode("utf-8").strip())

    def current_state():
        by_side_rows = {"before": [], "after": []}
        seen_terms = {"before": set(), "after": set()}
        seen_cues = {"before": set(), "after": set()}
        seen_ctx = {"before": set(), "after": set()}
        for ci in chosen_indices:
            r, t_hit, c_hit, _ = ranked[ci]
            s = r["side"]
            by_side_rows[s].append(ci)
            seen_terms[s].update(t_hit)
            seen_cues[s].update(c_hit)
            for c in r["context"]:
                seen_ctx[s].add((c["byte_start"], c["byte_end"]))
        total_tok, side_tok = _compute_dedup_token_charge(
            [ranked[ci][0] for ci in chosen_indices], sources, decouple_headers
        )
        return by_side_rows, seen_terms, seen_cues, seen_ctx, total_tok, side_tok

    # Two-pass side balancing (identical structure to WTNS-005): half budget per side first, then full budget
    for side_limit in (token_limit // 2, token_limit):
        while True:
            by_side_rows, seen_terms, seen_cues, seen_ctx, total_tok, side_tok = current_state()
            best = None

            for idx in available:
                row, t_hit, c_hit, b_score = ranked[idx]
                side = row["side"]
                ref = row["evidence"]
                start, end = ref["byte_start"], ref["byte_end"]

                overlapping = []
                partial_conflict = False
                for ci in by_side_rows[side]:
                    c_ref = ranked[ci][0]["evidence"]
                    c_lo, c_hi = c_ref["byte_start"], c_ref["byte_end"]
                    if start < c_hi and c_lo < end:
                        if anti_occlusion and start <= c_lo and c_hi <= end and (start < c_lo or c_hi < end):
                            overlapping.append(ci)
                        else:
                            partial_conflict = True
                            break
                if partial_conflict:
                    continue

                new_total_regions = len(chosen_indices) - len(overlapping) + 1
                new_side_regions = len(by_side_rows[side]) - len(overlapping) + 1
                if new_total_regions > REGION_LIMIT or new_side_regions > REGION_LIMIT // 2:
                    continue

                if decouple_headers:
                    if overlapping:
                        candidate_rows = [ranked[ci][0] for ci in chosen_indices if ci not in overlapping] + [row]
                        cand_total_tok, cand_side_tok = _compute_dedup_token_charge(candidate_rows, sources, True)
                        delta_cost = cand_total_tok - total_tok
                        new_side_tok = cand_side_tok[side]
                        new_total_tok = cand_total_tok
                    else:
                        new_ctx_tok = sum(
                            ctx_tok_lookup[(side, c["byte_start"], c["byte_end"])]
                            for c in row["context"]
                            if (c["byte_start"], c["byte_end"]) not in seen_ctx[side]
                        )
                        delta_cost = row["body_tokens"] + new_ctx_tok
                        new_side_tok = side_tok[side] + delta_cost
                        new_total_tok = total_tok + delta_cost
                else:
                    removed_tok = sum(ranked[ci][0]["cost"] for ci in overlapping)
                    delta_cost = row["cost"] - removed_tok
                    new_side_tok = side_tok[side] + delta_cost
                    new_total_tok = total_tok + delta_cost

                if new_side_tok > side_limit or new_total_tok > token_limit:
                    continue

                if overlapping:
                    replaced_cues = set().union(*(ranked[ci][2] for ci in overlapping))
                    replaced_best_score = max(ranked[ci][3] for ci in overlapping)
                    replaced_has_struct = any(ranked[ci][0]["has_structured_block"] for ci in overlapping)
                    novel_t = t_hit - seen_terms[side]
                    novel_c = c_hit - seen_cues[side]
                    adds_struct = row["has_structured_block"] and not replaced_has_struct
                    merge_bonus = 1.8 * max(0, len(overlapping) - 1)
                    score_delta = max(0.0, b_score - replaced_best_score)
                    if not novel_t and not novel_c and len(overlapping) < 2 and not adds_struct and score_delta < 0.4:
                        continue
                    marginal = math.fsum(idf[t] for t in novel_t)
                    cue_gain = (2.2 * len(novel_c) + 0.8 * len(c_hit - replaced_cues)) if b_score else 0.0
                    struct_gain = 1.1 if adds_struct else 0.0
                    eff_cost = max(1, delta_cost)
                    denom = (120 + eff_cost) ** 0.35
                    benefit = (score_delta + 0.9 * marginal + cue_gain + merge_bonus + struct_gain + 0.25) / denom
                else:
                    marginal = math.fsum(idf[t] for t in t_hit - seen_terms[side])
                    cue_gain = (2.2 * len(c_hit - seen_cues[side]) + len(c_hit)) if b_score else 0.0
                    eff_cost = max(1, delta_cost) if decouple_headers else row["cost"]
                    denom = ((120 + eff_cost) ** 0.35) if anti_occlusion else ((55 + eff_cost) ** 0.48)
                    benefit = (b_score + 0.65 * marginal + cue_gain + 0.1) / denom

                key = (benefit, b_score, -idx)
                if best is None or key > best[0]:
                    best = (key, idx, overlapping)

            if best is None:
                break
            _, chosen_idx, replaced = best
            for ci in replaced:
                chosen_indices.remove(ci)
            available.remove(chosen_idx)
            chosen_indices.append(chosen_idx)

    chosen_rows = [dict(ranked[ci][0]) for ci in chosen_indices]

    # Repair 3: Bounded adjacent-section cross-heading consolidation (zero unrequested expansion!)
    if cross_heading:
        chosen_rows = _consolidate_cross_heading(
            chosen_rows, case, sources, incumbent_mod, token_limit, decouple_headers
        )

    # Finalize rows with accurate per-row deduplicated contextual overhead accounting
    final_rows: list[dict] = []
    seen_ctx_final: dict[str, set[tuple[int, int]]] = {"before": set(), "after": set()}
    for r in chosen_rows:
        row = dict(r)
        side = row["side"]
        if decouple_headers:
            charged_ctx = 0
            for c in row["context"]:
                k = (c["byte_start"], c["byte_end"])
                if k not in seen_ctx_final[side]:
                    seen_ctx_final[side].add(k)
                    charged_ctx += tokens(sources[side][k[0]:k[1]].decode("utf-8").strip())
            row["contextual_overhead"] = charged_ctx
            row["cost"] = row["body_tokens"] + charged_ctx
        else:
            row["contextual_overhead"] = row["header_tokens"]
        # Strip internal helper key before returning
        row.pop("root_h1", None)
        row.pop("has_structured_block", None)
        final_rows.append(row)

    total_tok, side_tok = _compute_dedup_token_charge(final_rows, sources, decouple_headers)
    assert total_tok <= token_limit, f"token_limit violated: {total_tok} > {token_limit}"
    assert len(final_rows) <= REGION_LIMIT

    trace = {
        "generated_regions": len(inputs),
        "deferred_structural_units": deferred,
        "token_charge": total_tok,
        "token_limit": token_limit,
        "regions_by_side": dict(Counter(r["side"] for r in final_rows)),
        "tokens_by_side": side_tok,
        "repairs": {
            "decouple_headers": decouple_headers,
            "anti_occlusion": anti_occlusion,
            "cross_heading": cross_heading,
        },
    }
    return final_rows, trace
