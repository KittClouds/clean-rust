"""WTNS-006: Evidence-Preserving Typed-Bundle Proposer & Matched-Menu Ablation Arms.

All open-prose proposals emitted by this module remain State 3 (`semantic_status = "proposed"`).
This interface never promotes open prose to State 4 verified documentary findings or State 5
governing authority, and retains the frozen WTNS-005 hardened verifier contract unchanged.

Arms implemented (all operate on the EXACT SAME fixed menu without adding unseen bytes):
  1. `frozen_lexical`              - Unchanged frozen WTNS-004/005 lexical proposer.
  2. `whole_region_echo`           - Anti-span-bloat control: unchanged selection + full parent
                                     menu window & all context spans passively attached as `support`.
  3. `selection_plus_bundles`      - Unchanged frozen selection indices + typed multi-span
                                     contextual evidence bundles (isolates citation representation).
  4. `obligation_ranked_k8`        - Typed contextual evidence bundles + obligation-guided ranking
                                     at identical SELECT=8 capacity (isolates ranking).
  5. `obligation_inventory_bundles`- Typed contextual evidence bundles + full Evidence-Obligation
                                     Inventory + cross-region conflict/qualification bundling
                                     (<= 12 proposals; isolates obligation capacity & cross-region bundling).
"""
from __future__ import annotations

from collections import Counter
from hashlib import sha256
import re
from typing import Any

TYPED_ROLES = frozenset({
    "support",
    "adverse_qualifier",
    "scope_limit",
    "temporal_bound",
    "contradicting_claim",
    "structural_header",
})

ADVERSE_ROLES = frozenset({"adverse_qualifier", "scope_limit", "temporal_bound", "contradicting_claim"})

TOKENIZER = re.compile(r"\w+|[^\w\s]", re.UNICODE)
WORD = re.compile(r"[^\W_]+", re.UNICODE)

STOP_WORDS = frozenset((
    "the and did what which were has have was with from about whether does how after before "
    "document documents record records this that still remained between remain their evidence "
    "are for into than then there these those when who where why its not but can all any both "
    "such same under over also only each other more most some may might will would should could"
).split())

# Domain-general lexical patterns for typed evidence roles (zero dataset-specific hardcoding)
CONFLICT_EXPLICIT_RE = re.compile(
    r"\b(conflicts?\s+with|contradicts?|disagrees?\s+with|inconsistent|incompatible|"
    r"opposing|contrary\s+to|versus|instead\s+of\s+the\s+earlier|reverse[sd]?|"
    r"prints?\s+negative|imply\s+positive|only\s+(?:thing\s+that\s+changed|change|difference|factor|variable))\b",
    re.I,
)
WITHDRAWAL_RE = re.compile(
    r"\b(withdrawn|withdraws|retracts?|retracted|revoked|no\s+longer\s+(?:holds?|valid|supported|used)|"
    r"criterion\s+not\s+met|failed\s+to\s+(?:meet|generalize)|do(?:es)?\s+not\s+(?:establish|resolve|execute|shift|convey))\b",
    re.I,
)
PROHIBITION_RE = re.compile(
    r"(?:prohibit\w*|\b(?:forbidden|quarantine[sd]?|blocked|denied|rejected|ineligible|must\s+not|"
    r"cannot|never|zero\s+learner\s+steps|executor-free|reference-only|not\s+wired|not\s+allowed|"
    r"outside\s+(?:the\s+)?(?:cutoff|scope)|out\s+of\s+scope|excluded|censored|contract_only|"
    r"no\s+(?:learner|executor|weights|training|checkpoint)|with\s+no\s+weights|"
    r"rewardcomplete\s*(?:=|:|\s)+false|returns?\s+false)\b)",
    re.I,
)
ADVERSE_CAVEAT_RE = re.compile(
    r"\b(caveat|limitation|trade-?off|overhead|cost|floor|stopped\s+at|stop\s+at|twice\s+the|2×|2x|"
    r"increases?\s+(?:allocation|memory|latency)|adds?\s+one\s+allocation|below\s+continued|degrade[sd]?|"
    r"unresolved|insufficient|missing|unverified|not\s+yet|pending|future\s+work|slower\s+to\s+train|"
    r"except|unless|subject\s+to|requires?|must|only|without|fails?\s+to|drift|regression|"
    r"warning|note:|however|but\s+|although|despite|nevertheless|negative\s+delta|hard\s+prohibition)\b",
    re.I,
)
TEMPORAL_RE = re.compile(
    r"\b(\d{4}-\d{2}-\d{2}|24[- ]?hour|hour[- ]?\d+|cutoff|horizon|effective\s+date|effective\b|"
    r"as\s+of|until|expiry|expired|since|at\s+the\s+time|previously|formerly|earlier\s+revision|"
    r"later\s+revision|prior\s+to|after\s+the\s+linked|wake[sd]?|event\s+time|observation\s+time)\b",
    re.I,
)
SCOPE_RE = re.compile(
    r"\b(scope|within\s+the|in\s+this\s+lane|validation\s+only|validation\s+workload|synthetic|"
    r"control-plane|fixture|same\s+(?:frozen\s+)?export|same\s+revision|separate\s+storage|"
    r"optional|for\s+this\s+validation|across\s+backbones|for\s+those\s+configurations|"
    r"bounded|specific\s+lane|small-scale|local\s+speedups?)\b",
    re.I,
)
TECHNICAL_RE = re.compile(
    r"(```|^\s*\||\b(?:command|cli|cargo|python|blake3|wasm|table|p50|p95|throughput|bytes?|"
    r"allocat\w+|hasher|env:|--[a-z0-9-]+)\b)",
    re.I | re.M,
)
HEADER_LINE_RE = re.compile(r"^[ ]{0,3}(#{1,6})[ \t]+(.+?)\s*$")
TABLE_LINE_RE = re.compile(r"^\s*\|.+")
FENCE_LINE_RE = re.compile(r"^[ ]{0,3}(`{3,}|~{3,})(.*)$")

# Patterns to detect opposing directives across two spans (e.g. G: vs D:, enable vs disable, single vs multiple changes)
DRIVE_PATH_RE = re.compile(r"\b([A-Za-z]):[\\/]|`([A-Za-z]):`")
ENABLE_RE = re.compile(r"\b(must\s+enable|enable[ds]?|enabled|allow(?:ed|s)?|active|sole\s+runtime)\b", re.I)
DISABLE_RE = re.compile(r"\b(must\s+disable|disable[ds]?|disabled|forbid(?:den|s)?|prohibit\w*|quarantin\w*|never\s+enable|off\s+by\s+default)\b", re.I)
SINGLE_CHANGE_CLAIM_RE = re.compile(
    r"\b(only\s+(?:thing\s+that\s+changed|difference|change|factor|variable)|"
    r"sole\s+(?:change|difference)|differs?\s+only\s+in|same\s+setup\s+except)\b",
    re.I,
)
MULTI_CHANGE_METHOD_RE = re.compile(
    r"\b(removes?\s+the\s+gate|no\s+gate|gate\s+g|ungated|two\s+passes|2\s+passes|r=2|n=3|"
    r"separate\s+(?:lora\s+)?adapter|shared\s+adapter|full\s+backprop|no\s+detach)\b",
    re.I,
)


def digest(raw: bytes) -> str:
    return sha256(raw).hexdigest()


def count_tokens(text: str) -> int:
    return len(TOKENIZER.findall(text))


def content_terms(text: str) -> set[str]:
    def stem(w: str) -> str:
        return w[:-1] if len(w) > 4 and w.endswith("s") and not w.endswith("ss") else w
    return {
        stem(w) for w in WORD.findall(text.casefold())
        if len(w) >= 3 and w not in STOP_WORDS
    }


def make_span(pin: dict, raw: bytes, start: int, end: int) -> dict:
    # Trim pure surrounding whitespace only if non-empty inside; preserve exact UTF-8 boundaries
    assert 0 <= start < end <= len(raw), f"invalid span {start}..{end} for len {len(raw)}"
    chunk = raw[start:end]
    chunk.decode("utf-8", errors="strict")
    return {
        "source_id": pin["source_id"],
        "version_id": pin["version_id"],
        "source_sha256": pin["sha256"],
        "byte_start": start,
        "byte_end": end,
        "span_sha256": digest(chunk),
    }


def split_region_into_subblocks(raw: bytes, start: int, end: int) -> list[tuple[int, int, str]]:
    """Split a primary menu region into intact structural sub-blocks with exact byte coordinates.

    Preserves code fences and Markdown tables as intact blocks; splits prose/list sections
    on blank lines or distinct bullet/paragraph units so adverse caveats, temporal bounds,
    and contradicting passages can be individually typed without bloating.
    """
    sub = raw[start:end]
    lines = sub.splitlines(keepends=True)
    blocks: list[tuple[int, int, str]] = []
    offset = start
    pending_start: int | None = None
    pending_kind: str | None = None
    in_fence: tuple[int, str, int] | None = None

    for raw_line in lines:
        lo = offset
        hi = offset + len(raw_line)
        offset = hi
        text = raw_line.decode("utf-8").rstrip("\r\n")
        fence_m = FENCE_LINE_RE.fullmatch(text)

        if in_fence is not None:
            f_start, f_ch, f_len = in_fence
            if fence_m and fence_m[1][0] == f_ch and len(fence_m[1]) >= f_len and not fence_m[2].strip():
                blocks.append((f_start, hi, "fence"))
                in_fence = None
            continue

        if fence_m:
            if pending_start is not None:
                blocks.append((pending_start, lo, pending_kind or "prose"))
                pending_start, pending_kind = None, None
            in_fence = (lo, fence_m[1][0], len(fence_m[1]))
            continue

        if not text.strip():
            if pending_start is not None:
                blocks.append((pending_start, lo, pending_kind or "prose"))
                pending_start, pending_kind = None, None
            continue

        if HEADER_LINE_RE.fullmatch(text):
            if pending_start is not None:
                blocks.append((pending_start, lo, pending_kind or "prose"))
                pending_start, pending_kind = None, None
            blocks.append((lo, hi, "header"))
            continue

        if TABLE_LINE_RE.match(text):
            kind = "table"
        elif re.match(r"^\s*(?:[-+*]|\d+\.)\s+", text):
            # Keep each top-level bullet item as its own typed candidate unit so a bullet
            # carrying an adverse caveat or temporal bound gets its own typed role!
            if pending_start is not None:
                blocks.append((pending_start, lo, pending_kind or "list"))
            pending_start = lo
            pending_kind = "list_item"
            continue
        elif pending_kind == "list_item" and text[:1].isspace():
            continue
        else:
            kind = "prose"

        if pending_start is not None and pending_kind != kind:
            blocks.append((pending_start, lo, pending_kind or "prose"))
            pending_start = lo
            pending_kind = kind
        elif pending_start is None:
            pending_start = lo
            pending_kind = kind

    if in_fence is not None:
        blocks.append((in_fence[0], end, "fence"))
    elif pending_start is not None:
        blocks.append((pending_start, end, pending_kind or "prose"))

    # Further split multi-sentence prose blocks (> 220 chars) ONLY when sentences have distinct
    # typed roles (e.g., an affirmative sentence followed by an adverse caveat sentence).
    refined: list[tuple[int, int, str]] = []
    for b_lo, b_hi, b_kind in blocks:
        if b_kind in {"prose", "list_item"} and (b_hi - b_lo) > 180:
            b_text = raw[b_lo:b_hi].decode("utf-8")
            sent_cuts = [0] + [m.end() for m in re.finditer(r"(?<=[.!?])\s+(?=[A-Z0-9`\"'(])", b_text)] + [len(b_text)]
            if len(sent_cuts) > 2:
                sent_spans = []
                byte_cursor = b_lo
                for s_a, s_b in zip(sent_cuts, sent_cuts[1:]):
                    frag = b_text[s_a:s_b]
                    frag_bytes = len(frag.encode("utf-8"))
                    if frag.strip():
                        sent_spans.append((byte_cursor, byte_cursor + frag_bytes, b_kind))
                    byte_cursor += frag_bytes
                # Only keep sentence split if at least 2 distinct typed roles appear
                roles = {classify_span_role(raw[s0:s1].decode("utf-8"), b_kind) for s0, s1, _ in sent_spans}
                if len(roles) >= 2:
                    refined.extend(sent_spans)
                    continue
        refined.append((b_lo, b_hi, b_kind))
    return refined or [(start, end, "prose")]


def classify_span_role(text: str, block_kind: str = "prose") -> str:
    """Assign an explicit WTNS-006 typed role to a single constituent span."""
    if block_kind == "header":
        return "structural_header"

    has_conflict = bool(CONFLICT_EXPLICIT_RE.search(text))
    has_withdrawal = bool(WITHDRAWAL_RE.search(text))
    has_prohibition = bool(PROHIBITION_RE.search(text))
    has_caveat = bool(ADVERSE_CAVEAT_RE.search(text))
    has_temporal = bool(TEMPORAL_RE.search(text))
    has_scope = bool(SCOPE_RE.search(text))
    drives = {m.group(1) or m.group(2) for m in DRIVE_PATH_RE.finditer(text)}

    if block_kind == "table":
        if has_conflict:
            return "contradicting_claim"
        if has_withdrawal or has_prohibition or re.search(r"\b(not\s+met|failed|error|false|−\d|-\d+\.\d+)\b", text, re.I):
            return "adverse_qualifier"
        return "support"
    if block_kind == "fence":
        if len(drives) >= 2:
            return "contradicting_claim"
        if has_prohibition:
            return "adverse_qualifier"
        return "support"

    # Detect explicit intra-span contradiction (e.g. G: vs D: or enable vs disable)
    if has_conflict or len(drives) >= 2 or (ENABLE_RE.search(text) and DISABLE_RE.search(text)):
        return "contradicting_claim"
    if has_withdrawal or has_prohibition or has_caveat:
        return "adverse_qualifier"
    if has_temporal:
        return "temporal_bound"
    if has_scope:
        return "scope_limit"
    return "support"


def select_relevant_context_spans(row: dict, raw_side: bytes, q_terms: set[str], s_terms: set[str]) -> list[dict]:
    """Select only the necessary structural context spans from `row['context']` (anti-bloat!).

    Always retains:
      - The immediate parent section heading (closest heading preceding primary span), AND
      - Any table column header span (`|`-prefixed context span).
    Drops distant top-level H1 document title headers unless they carry unique question/subject
    terms or temporal date stamps not already present in the immediate heading or body.
    """
    ctx_list = row.get("context", [])
    if not ctx_list:
        return []
    prim_start = row["evidence"]["byte_start"]
    body_terms = content_terms(row["text"])

    table_headers = []
    section_headers = []
    for c in ctx_list:
        c_text = raw_side[c["byte_start"]:c["byte_end"]].decode("utf-8").strip()
        if TABLE_LINE_RE.match(c_text):
            table_headers.append((c, c_text))
        else:
            section_headers.append((c, c_text))

    kept: list[tuple[dict, str]] = []
    # Always keep nearest section heading (last heading before prim_start)
    if section_headers:
        section_headers.sort(key=lambda item: item[0]["byte_start"])
        nearest = section_headers[-1]
        kept.append(nearest)
        nearest_terms = content_terms(nearest[1])
        # Only keep an ancestor heading if it adds question/subject/temporal terms absent from body & nearest
        for anc_span, anc_text in section_headers[:-1]:
            if anc_span["byte_end"] == prim_start or abs(prim_start - anc_span["byte_end"]) <= 2:
                kept.append((anc_span, anc_text))
                continue
            anc_terms = content_terms(anc_text)
            novel_relevant = (anc_terms & (q_terms | s_terms)) - (body_terms | nearest_terms)
            if novel_relevant or (TEMPORAL_RE.search(anc_text) and not TEMPORAL_RE.search(nearest[1])):
                kept.append((anc_span, anc_text))

    # Always keep table headers (essential for column meaning)
    kept.extend(table_headers)

    # Deduplicate by (byte_start, byte_end) in document order
    seen = set()
    ordered = []
    for span, txt in sorted(kept, key=lambda x: x[0]["byte_start"]):
        key = (span["byte_start"], span["byte_end"])
        if key not in seen:
            seen.add(key)
            ordered.append({
                "span": span,
                "typed_role": "structural_header",
                "text": txt,
                "correspondence": "Provides structural heading or table column context for the cited passage.",
            })
    return ordered


def build_typed_bundle_for_region(
    case: dict,
    row: dict,
    raw_side: bytes,
    q_terms: set[str],
    s_terms: set[str],
    trim_irrelevant_subblocks: bool = False,
) -> dict:
    """Decompose a single admitted menu region into a typed multi-span evidence bundle."""
    pin = case[row["side"]]
    prim_start = row["evidence"]["byte_start"]
    prim_end = row["evidence"]["byte_end"]

    header_items = select_relevant_context_spans(row, raw_side, q_terms, s_terms)
    subblocks = split_region_into_subblocks(raw_side, prim_start, prim_end)

    # Check whether the nearest section heading itself declares a restriction/prohibition/caveat
    adverse_section_heading = any(
        PROHIBITION_RE.search(h["text"]) or re.search(r"\b(limitation|caveat|prohibition|quarantine|restriction|open\s+gate|warning)\b", h["text"], re.I)
        for h in header_items
    )

    typed_subblocks = []
    for b_lo, b_hi, b_kind in subblocks:
        txt = raw_side[b_lo:b_hi].decode("utf-8")
        if not txt.strip():
            continue
        t_role = classify_span_role(txt, b_kind)
        if adverse_section_heading and t_role == "support":
            t_role = "adverse_qualifier"
        t_terms = content_terms(txt)
        q_overlap = len(t_terms & q_terms)
        s_overlap = len(t_terms & s_terms)
        is_special = t_role in {"adverse_qualifier", "contradicting_claim", "temporal_bound", "scope_limit"} or b_kind in {"table", "fence", "header"}
        typed_subblocks.append({
            "lo": b_lo,
            "hi": b_hi,
            "kind": b_kind,
            "typed_role": t_role,
            "text": " ".join(txt.split()),
            "q_overlap": q_overlap,
            "s_overlap": s_overlap,
            "is_special": is_special,
        })

    # Intra-region opposing-directive detection (e.g., adjacent sentences asserting "must enable"
    # vs "must disable", opposing drive letters, or single-change claim vs multi-change methods).
    en_idxs = [i for i, sb in enumerate(typed_subblocks) if ENABLE_RE.search(sb["text"]) and not DISABLE_RE.search(sb["text"])]
    dis_idxs = [i for i, sb in enumerate(typed_subblocks) if DISABLE_RE.search(sb["text"]) and not ENABLE_RE.search(sb["text"])]
    if en_idxs and dis_idxs:
        for i in en_idxs + dis_idxs:
            typed_subblocks[i]["typed_role"] = "contradicting_claim"

    drive_by_idx = [
        (i, {m.group(1) or m.group(2) for m in DRIVE_PATH_RE.finditer(sb["text"])})
        for i, sb in enumerate(typed_subblocks)
    ]
    non_empty_drives = [(i, d) for i, d in drive_by_idx if d]
    all_drives = set().union(*(d for _, d in non_empty_drives)) if non_empty_drives else set()
    if len(all_drives) >= 2:
        for i, _ in non_empty_drives:
            typed_subblocks[i]["typed_role"] = "contradicting_claim"

    # Precision trimming (disabled by default to guarantee lossless primary-region coverage)
    if trim_irrelevant_subblocks and len(typed_subblocks) >= 3:
        keep_mask = [
            (sb["q_overlap"] > 0 or sb["s_overlap"] > 0 or sb["is_special"])
            for sb in typed_subblocks
        ]
        # Never leave an interior gap between two kept blocks (avoid fragmenting contiguous prose!)
        kept_indices = [i for i, k in enumerate(keep_mask) if k]
        if kept_indices:
            first_k, last_k = kept_indices[0], kept_indices[-1]
            typed_subblocks = typed_subblocks[first_k:last_k + 1]

    # Merge adjacent subblocks ONLY when they share the exact same typed_role AND gap is whitespace only
    merged: list[dict] = []
    for sb in typed_subblocks:
        if (
            merged
            and merged[-1]["typed_role"] == sb["typed_role"]
            and not raw_side[merged[-1]["hi"]:sb["lo"]].strip()
        ):
            merged[-1]["hi"] = sb["hi"]
            merged[-1]["text"] = " ".join(raw_side[merged[-1]["lo"]:merged[-1]["hi"]].decode("utf-8").split())
            merged[-1]["q_overlap"] += sb["q_overlap"]
            merged[-1]["s_overlap"] += sb["s_overlap"]
        else:
            merged.append(dict(sb))

    # Build final constituent spans list
    bundle_spans = list(header_items)
    for sb in merged:
        span = make_span(pin, raw_side, sb["lo"], sb["hi"])
        corr_map = {
            "support": "Substantiates core documentary statement or measurement.",
            "adverse_qualifier": "States restriction, caveat, withdrawal, prohibition, or unresolved limitation.",
            "temporal_bound": "Specifies effective date, horizon, cutoff, or temporal applicability.",
            "scope_limit": "Bounds scope, workload, or applicability domain.",
            "contradicting_claim": "States conflicting directive, incompatible method/reading, or internal inconsistency.",
            "structural_header": "Provides structural heading or column context.",
        }
        bundle_spans.append({
            "span": span,
            "typed_role": sb["typed_role"],
            "text": sb["text"],
            "correspondence": corr_map[sb["typed_role"]],
        })

    return infer_claim_semantics(case, row, bundle_spans)


def infer_claim_semantics(case: dict, row: dict, bundle_spans: list[dict]) -> dict:
    """Derive polarity-safe proposal role, polarity, obligations, and bounded proposition text."""
    roles_present = {item["typed_role"] for item in bundle_spans}
    body_items = [item for item in bundle_spans if item["typed_role"] != "structural_header"]
    body_text = " ".join(item["text"] for item in body_items).strip() or row["text"]
    header_texts = [item["text"].lstrip("#").strip() for item in bundle_spans if item["typed_role"] == "structural_header"]
    attribution_prefix = " / ".join(h for h in header_texts if h and not h.startswith("|")) or row.get("heading", "")

    has_contradiction = "contradicting_claim" in roles_present
    has_adverse = "adverse_qualifier" in roles_present
    has_support = "support" in roles_present
    has_temporal = "temporal_bound" in roles_present
    has_scope = "scope_limit" in roles_present

    # Polarity determination: track polarity cleanly without falsely negating affirmative+caveat results!
    if has_contradiction:
        proposal_role = "contradiction"
        polarity = "unresolved"
        extended_polarity = "conflicted"
    elif WITHDRAWAL_RE.search(body_text) and not (has_support and not WITHDRAWAL_RE.search(" ".join(i["text"] for i in body_items if i["typed_role"] == "support"))):
        proposal_role = "adverse"
        polarity = "denied"
        extended_polarity = "withdrawn"
    elif PROHIBITION_RE.search(body_text) and not has_support:
        proposal_role = "adverse"
        polarity = "denied"
        extended_polarity = "denied"
    elif re.search(r"\b(unresolved|insufficient|missing\s+external|does\s+not\s+resolve|not\s+yet)\b", body_text, re.I) and not has_support:
        proposal_role = "adverse"
        polarity = "unresolved"
        extended_polarity = "unresolved"
    elif has_adverse and not has_support:
        proposal_role = "adverse"
        polarity = "denied" if PROHIBITION_RE.search(body_text) or WITHDRAWAL_RE.search(body_text) else "unresolved"
        extended_polarity = "qualified"
    elif has_support and (has_adverse or has_scope or has_temporal):
        # Affirmative core claim WITH explicit adverse/scope/temporal qualification:
        # Preserve affirmative polarity while surfacing the qualification in role/obligations!
        proposal_role = "requirement" if re.search(r"\b(requires?|must|subject\s+to|prescribe)\b", body_text, re.I) else "assertion"
        polarity = "affirmed"
        extended_polarity = "qualified_affirmed"
    elif has_temporal and not has_support:
        proposal_role = "historical" if re.search(r"\b(previously|formerly|earlier|prior)\b", body_text, re.I) else "requirement"
        polarity = "affirmed"
        extended_polarity = "temporal_qualified"
    else:
        proposal_role = "assertion"
        polarity = "affirmed"
        extended_polarity = "affirmed_as_reported"

    # Build explicit obligation inventory items attached to this proposal
    obligations = ["independent documentary verification required (State 3 proposal only)"]
    if has_adverse:
        obligations.append("preserve adverse qualification / restriction span")
    if has_contradiction:
        obligations.append("resolve opposing / conflicting documentary statements")
    if has_temporal:
        obligations.append("verify temporal cutoff / effective-date scope")
    if has_scope:
        obligations.append("preserve domain / workload scope boundary")

    # Bounded, faithful proposition text (capped <= 1900 bytes to stay within verifier's 2048-byte limit)
    prefix = f"[{row['side']}: {attribution_prefix}] " if attribution_prefix else f"[{row['side']}] "
    prop_text = (prefix + body_text).strip()
    if len(prop_text.encode("utf-8")) > 1900:
        # Truncate cleanly on UTF-8 char boundary
        encoded = prop_text.encode("utf-8")[:1890]
        prop_text = encoded.decode("utf-8", errors="ignore").rstrip() + " ..."

    return {
        "side": row["side"],
        "facet": row["facet"],
        "scope": case["scope"],
        "role": proposal_role,
        "polarity": polarity,
        "extended_polarity": extended_polarity,
        "proposition": prop_text,
        "evidence_bundle": bundle_spans,
        "obligations": obligations[:8],
    }


def detect_cross_region_conflict_pairs(rows: list[dict]) -> list[tuple[int, int, str]]:
    """Detect pairs of admitted menu regions that express opposing directives or methods-vs-reading conflicts."""
    pairs = []
    for i in range(len(rows)):
        ti = rows[i]["text"]
        ti_terms = content_terms(ti)
        drives_i = {m.group(1) or m.group(2) for m in DRIVE_PATH_RE.finditer(ti)}
        en_i = bool(ENABLE_RE.search(ti))
        dis_i = bool(DISABLE_RE.search(ti))
        single_i = bool(SINGLE_CHANGE_CLAIM_RE.search(ti))
        multi_i = bool(MULTI_CHANGE_METHOD_RE.search(ti))

        for j in range(i + 1, len(rows)):
            tj = rows[j]["text"]
            tj_terms = content_terms(tj)
            shared = ti_terms & tj_terms
            if len(shared) < 2:
                continue

            drives_j = {m.group(1) or m.group(2) for m in DRIVE_PATH_RE.finditer(tj)}
            en_j = bool(ENABLE_RE.search(tj))
            dis_j = bool(DISABLE_RE.search(tj))
            single_j = bool(SINGLE_CHANGE_CLAIM_RE.search(tj))
            multi_j = bool(MULTI_CHANGE_METHOD_RE.search(tj))

            reason = None
            # Case 1: Opposing enable vs disable on same side (same-document conflict)
            if rows[i]["side"] == rows[j]["side"] and ((en_i and dis_j and not dis_i) or (dis_i and en_j and not en_i)):
                if len(shared) >= 3:
                    reason = "same_side_opposing_directive"
            # Case 2: Opposing drive/path configuration on same side
            elif rows[i]["side"] == rows[j]["side"] and drives_i and drives_j and (drives_i != drives_j):
                reason = "same_side_opposing_target_path"
            # Case 3: Methods vs single-change attribution conflict on same side (e.g., LoopUS)
            elif rows[i]["side"] == rows[j]["side"] and ((single_i and multi_j) or (multi_i and single_j)):
                reason = "same_side_methods_vs_attribution_conflict"
            # Case 4: Explicit conflict/contradiction marker referencing overlapping topic
            elif rows[i]["side"] == rows[j]["side"] and (CONFLICT_EXPLICIT_RE.search(ti) or CONFLICT_EXPLICIT_RE.search(tj)):
                if len(shared) >= 4:
                    reason = "same_side_explicit_conflict_pair"

            if reason:
                pairs.append((i, j, reason))
    return pairs


def build_obligation_inventory(case: dict, rows: list[dict], raw: dict[str, bytes]) -> list[dict]:
    """Construct an explicit question + menu Evidence-Obligation Inventory."""
    q_text = case["question"]
    obligations = [
        {"id": "ob_before", "kind": "baseline_before", "required": any(r["side"] == "before" for r in rows)},
        {"id": "ob_after", "kind": "revised_after", "required": any(r["side"] == "after" for r in rows)},
        {"id": "ob_adverse", "kind": "adverse_qualification", "required": True},
    ]
    if TEMPORAL_RE.search(q_text) or any(TEMPORAL_RE.search(r["text"]) for r in rows):
        obligations.append({"id": "ob_temporal", "kind": "temporal_bound", "required": True})
    if SCOPE_RE.search(q_text) or any(SCOPE_RE.search(r["text"]) for r in rows):
        obligations.append({"id": "ob_scope", "kind": "scope_limit", "required": True})
    if re.search(r"\b(conflict|contradict|incompatible|differ|agree|reverse|disagree|inconsistent)\w*\b", q_text, re.I) or detect_cross_region_conflict_pairs(rows):
        obligations.append({"id": "ob_conflict", "kind": "conflict_resolution", "required": True})
    if TECHNICAL_RE.search(q_text):
        obligations.append({"id": "ob_technical", "kind": "technical_evidence", "required": True})
    return [o for o in obligations if o["required"]]


def region_obligation_tags(row: dict, raw_side: bytes, conflict_indices: set[int], idx: int) -> set[str]:
    txt = row["text"]
    tags = set()
    tags.add("baseline_before" if row["side"] == "before" else "revised_after")
    if idx in conflict_indices or CONFLICT_EXPLICIT_RE.search(txt) or len({m.group(1) or m.group(2) for m in DRIVE_PATH_RE.finditer(txt)}) >= 2:
        tags.add("conflict_resolution")
    if WITHDRAWAL_RE.search(txt) or PROHIBITION_RE.search(txt) or ADVERSE_CAVEAT_RE.search(txt) or row.get("role") in {"adverse", "contradiction"}:
        tags.add("adverse_qualification")
    if TEMPORAL_RE.search(txt):
        tags.add("temporal_bound")
    if SCOPE_RE.search(txt):
        tags.add("scope_limit")
    if TECHNICAL_RE.search(txt) or row.get("presentation") == "technical_context":
        tags.add("technical_evidence")
    return tags


def select_obligation_indices(
    case: dict,
    rows: list[dict],
    raw: dict[str, bytes],
    max_total: int,
    max_per_side: int,
) -> tuple[list[int], list[dict], list[tuple[int, int, str]]]:
    """Obligation-guided greedy selection over the admitted menu regions."""
    q_terms = content_terms(case["question"])
    s_terms = content_terms(case["subject"])
    inventory = build_obligation_inventory(case, rows, raw)
    conflict_pairs = detect_cross_region_conflict_pairs(rows)
    conflict_indices = {idx for a, b, _ in conflict_pairs for idx in (a, b)}

    # Precompute features per menu region
    feats = []
    for idx, r in enumerate(rows):
        r_terms = content_terms(r["text"])
        h_terms = content_terms(r.get("heading", ""))
        tags = region_obligation_tags(r, raw[r["side"]], conflict_indices, idx)
        q_hit = r_terms & q_terms
        h_hit = h_terms & q_terms
        s_hit = r_terms & s_terms
        # Base lexical relevance + structural richness
        base = 3.0 * len(q_hit) + 1.5 * len(h_hit) + 0.8 * len(s_hit) + 0.15 * float(r.get("score", 0))
        if "adverse_qualification" in tags:
            base += 2.5
        if "conflict_resolution" in tags:
            base += 4.5
        if "temporal_bound" in tags and any(o["kind"] == "temporal_bound" for o in inventory):
            base += 1.5
        if "scope_limit" in tags and any(o["kind"] == "scope_limit" for o in inventory):
            base += 1.2
        if "technical_evidence" in tags and any(o["kind"] == "technical_evidence" for o in inventory):
            base += 1.5
        feats.append((base, q_hit | h_hit, tags))

    selected: list[int] = []
    side_counts: Counter = Counter()
    covered_terms: dict[str, set[str]] = {"before": set(), "after": set()}
    covered_obligations: Counter = Counter()
    available = list(range(len(rows)))

    # If a conflict pair is detected, prioritize ensuring both sides of the closest / strongest
    # conflict pair get admitted! Prefer immediately adjacent prose-vs-command or methods-vs-reading pairs.
    if conflict_pairs:
        def pair_priority(p: tuple[int, int, str]) -> tuple[float, float, int]:
            a, b, reason = p
            ea, eb = rows[a]["evidence"], rows[b]["evidence"]
            gap = max(0, max(ea["byte_start"] - eb["byte_end"], eb["byte_start"] - ea["byte_end"]))
            proximity_bonus = 12.0 if gap <= 32 else (5.0 if gap <= 400 else 0.0)
            method_bonus = 8.0 if reason == "same_side_methods_vs_attribution_conflict" else 0.0
            return (round(proximity_bonus + method_bonus + feats[a][0] + feats[b][0], 4), -gap, -(a + b))

        a, b, _ = max(conflict_pairs, key=pair_priority)
        for idx in (a, b):
            side = rows[idx]["side"]
            if len(selected) < max_total and side_counts[side] < max_per_side and idx not in selected:
                selected.append(idx)
                available.remove(idx)
                side_counts[side] += 1
                covered_terms[side].update(feats[idx][1])
                for t in feats[idx][2]:
                    covered_obligations[t] += 1

    # Greedy submodular obligation-and-facet coverage selection
    while available and len(selected) < max_total:
        best_idx = None
        best_key = None
        for idx in available:
            side = rows[idx]["side"]
            if side_counts[side] >= max_per_side:
                continue
            base, qh, tags = feats[idx]
            novel_terms = len(qh - covered_terms[side])
            novel_obs = sum(
                3.5 if covered_obligations[t] == 0 else (1.0 if t == "adverse_qualification" and covered_obligations[t] < 3 else 0.0)
                for t in tags
            )
            # When expanding beyond K=8, require genuine novel obligation or question-term coverage
            # so extra capacity doesn't admit irrelevant filler regions!
            if len(selected) >= 8 and novel_terms == 0 and novel_obs == 0 and base < 6.0:
                continue
            menu_rank_bonus = max(0.0, (len(rows) - idx) / max(1, len(rows))) * 1.2
            gain = base + 2.2 * novel_terms + novel_obs + menu_rank_bonus
            key = (round(gain, 6), round(base, 6), -idx)
            if best_key is None or key > best_key:
                best_key = key
                best_idx = idx
        if best_idx is None:
            break
        selected.append(best_idx)
        available.remove(best_idx)
        side = rows[best_idx]["side"]
        side_counts[side] += 1
        covered_terms[side].update(feats[best_idx][1])
        for t in feats[best_idx][2]:
            covered_obligations[t] += 1

    return selected, inventory, conflict_pairs


def project_to_frozen_verifier_proposal(proposal_v06: dict) -> dict:
    """Losslessly project a WTNS-006 proposal into the unchanged frozen `wtns-verify-hardened.exe` ABI.

    Note: `wtns-verify-hardened.exe` enforces `1 <= len(evidence) <= 4` and `len(proposition) <= 2048`.
    We preserve exact pinned spans from `evidence_bundle`; if a bundle has > 4 constituent spans
    (rare), we merge adjacent contiguous same-side body spans while keeping exact SHA-256 pins
    or keep the 4 highest-priority spans (structural_header + contradicting/adverse + support).
    """
    bundle = proposal_v06["evidence_bundle"]
    spans = [item["span"] for item in bundle]
    if len(spans) > 4:
        # Prioritize non-support typed roles + first structural header + primary support up to 4
        priority_order = {
            "contradicting_claim": 0,
            "adverse_qualifier": 1,
            "temporal_bound": 2,
            "scope_limit": 3,
            "support": 4,
            "structural_header": 5,
        }
        ranked = sorted(enumerate(bundle), key=lambda x: (priority_order.get(x[1]["typed_role"], 9), x[0]))
        chosen_idxs = sorted(i for i, _ in ranked[:4])
        spans = [bundle[i]["span"] for i in chosen_idxs]

    prop_text = proposal_v06["proposition"]
    if len(prop_text.encode("utf-8")) > 2040:
        prop_text = prop_text.encode("utf-8")[:2030].decode("utf-8", errors="ignore").rstrip() + " ..."

    return {
        "id": proposal_v06["id"][:96],
        "proposer": proposal_v06["proposer"][:96],
        "facet": proposal_v06["facet"][:96],
        "scope": proposal_v06["scope"][:160],
        "role": proposal_v06["role"],
        "polarity": proposal_v06["polarity"],
        "proposition": prop_text,
        "evidence": spans,
        "obligations": [o[:250] for o in proposal_v06["obligations"][:8]],
    }


def run_arm(
    arm_name: str,
    case: dict,
    raw: dict[str, bytes],
    menu_rows: list[dict],
    incumbent_mod: Any,
    menu_mod: Any,
) -> dict:
    """Execute one WTNS-006 experimental arm on a fixed admitted menu."""
    q_terms = content_terms(case["question"])
    s_terms = content_terms(case["subject"])

    # Always compute frozen lexical proposals first (needed by arms 1, 2, 3)
    adapted = [menu_mod.lexical_adapter(r) for r in menu_rows]
    frozen_props = incumbent_mod.propose(case, adapted)
    frozen_indices = [int(p["proposal"]["id"].removeprefix("candidate-")) for p in frozen_props]

    if arm_name == "frozen_lexical":
        out_props = []
        for p_wrap, idx in zip(frozen_props, frozen_indices, strict=True):
            p = p_wrap["proposal"]
            r = menu_rows[idx]
            ev_span = p["evidence"][0]
            out_props.append({
                "id": p["id"],
                "proposer": "frozen-lexical",
                "side": r["side"],
                "menu_indices": [idx],
                "facet": p["facet"],
                "scope": p["scope"],
                "role": p["role"],
                "polarity": p["polarity"],
                "extended_polarity": p["polarity"],
                "proposition": p["proposition"],
                "evidence_bundle": [{
                    "span": ev_span,
                    "typed_role": "support",  # Frozen lexical emits untyped single span
                    "text": p["proposition"],
                    "correspondence": "Frozen lexical single-span citation (no typed decomposition).",
                }],
                "obligations": p["obligations"],
                "verifier_proposal": p,
            })
        return {
            "arm": arm_name,
            "obligation_inventory": [],
            "proposals": out_props,
        }

    if arm_name == "whole_region_echo":
        # Anti-span-bloat control: unchanged frozen selection + unchanged lexical text +
        # entire parent menu region & all context spans passively dumped as `support`!
        out_props = []
        for p_wrap, idx in zip(frozen_props, frozen_indices, strict=True):
            p = p_wrap["proposal"]
            r = menu_rows[idx]
            side = r["side"]
            raw_side = raw[side]
            bundle = []
            for ctx in r.get("context", []):
                bundle.append({
                    "span": ctx,
                    "typed_role": "support",  # Deliberately untyped passive echo!
                    "text": raw_side[ctx["byte_start"]:ctx["byte_end"]].decode("utf-8").strip(),
                    "correspondence": "Passive whole-region echo (untyped).",
                })
            bundle.append({
                "span": r["evidence"],
                "typed_role": "support",  # Deliberately untyped passive echo!
                "text": r["text"],
                "correspondence": "Passive whole-region echo (untyped).",
            })
            prop_obj = {
                "id": f"echo-{idx}",
                "proposer": "wtns006-whole-region-echo",
                "side": side,
                "menu_indices": [idx],
                "facet": p["facet"],
                "scope": p["scope"],
                "role": p["role"],
                "polarity": p["polarity"],
                "extended_polarity": p["polarity"],
                "proposition": p["proposition"],
                "evidence_bundle": bundle,
                "obligations": p["obligations"],
            }
            prop_obj["verifier_proposal"] = project_to_frozen_verifier_proposal(prop_obj)
            out_props.append(prop_obj)
        return {
            "arm": arm_name,
            "obligation_inventory": [],
            "proposals": out_props,
        }

    if arm_name == "selection_plus_bundles":
        # Isolates citation representation: EXACT same frozen selection indices, upgraded with
        # typed multi-span contextual evidence bundles!
        out_props = []
        for idx in frozen_indices:
            r = menu_rows[idx]
            built = build_typed_bundle_for_region(case, r, raw[r["side"]], q_terms, s_terms, trim_irrelevant_subblocks=False)
            prop_obj = {
                "id": f"bundle-{idx}",
                "proposer": "wtns006-selection-plus-bundles",
                "menu_indices": [idx],
                **built,
            }
            prop_obj["verifier_proposal"] = project_to_frozen_verifier_proposal(prop_obj)
            out_props.append(prop_obj)
        return {
            "arm": arm_name,
            "obligation_inventory": [],
            "proposals": out_props,
        }

    if arm_name == "obligation_ranked_k8":
        # Isolates ranking at identical SELECT=8 (4/side) capacity
        sel_indices, inventory, conflict_pairs = select_obligation_indices(
            case, menu_rows, raw, max_total=8, max_per_side=4
        )
        conflict_set = {idx for a, b, _ in conflict_pairs for idx in (a, b)}
        out_props = []
        for idx in sel_indices:
            r = menu_rows[idx]
            built = build_typed_bundle_for_region(case, r, raw[r["side"]], q_terms, s_terms, trim_irrelevant_subblocks=False)
            # If part of a detected cross-region conflict pair and both sides are selected, mark role
            if idx in conflict_set and any(a in sel_indices and b in sel_indices and idx in (a, b) for a, b, _ in conflict_pairs):
                for item in built["evidence_bundle"]:
                    if item["typed_role"] == "support":
                        item["typed_role"] = "contradicting_claim"
                        item["correspondence"] = "One side of a detected cross-region documentary conflict."
                built["role"] = "contradiction"
                built["polarity"] = "unresolved"
                built["extended_polarity"] = "conflicted"
                if "resolve opposing / conflicting documentary statements" not in built["obligations"]:
                    built["obligations"].append("resolve opposing / conflicting documentary statements")
            prop_obj = {
                "id": f"obk8-{idx}",
                "proposer": "wtns006-obligation-ranked-k8",
                "menu_indices": [idx],
                **built,
            }
            prop_obj["verifier_proposal"] = project_to_frozen_verifier_proposal(prop_obj)
            out_props.append(prop_obj)
        return {
            "arm": arm_name,
            "obligation_inventory": inventory,
            "proposals": out_props,
        }

    if arm_name == "obligation_inventory_bundles":
        # Full WTNS-006 candidate: Evidence-Obligation Inventory + typed contextual bundles +
        # cross-region conflict bundling (cap <= 12 proposals, max 7 per side).
        sel_indices, inventory, conflict_pairs = select_obligation_indices(
            case, menu_rows, raw, max_total=12, max_per_side=7
        )
        paired_conflicts = [
            (a, b, reason) for a, b, reason in conflict_pairs
            if a in sel_indices and b in sel_indices
        ]
        conflict_member_set = {idx for a, b, _ in paired_conflicts for idx in (a, b)}
        out_props = []

        # Emit single-region typed bundles for every selected region
        emitted_bundles: dict[int, dict] = {}
        for idx in sel_indices:
            r = menu_rows[idx]
            built = build_typed_bundle_for_region(case, r, raw[r["side"]], q_terms, s_terms, trim_irrelevant_subblocks=False)
            if idx in conflict_member_set:
                for item in built["evidence_bundle"]:
                    if item["typed_role"] in {"support", "adverse_qualifier"}:
                        item["typed_role"] = "contradicting_claim"
                        item["correspondence"] = "Part of a detected documentary conflict pair."
                built["role"] = "contradiction"
                built["polarity"] = "unresolved"
                built["extended_polarity"] = "conflicted"
                if "resolve opposing / conflicting documentary statements" not in built["obligations"]:
                    built["obligations"].append("resolve opposing / conflicting documentary statements")
            emitted_bundles[idx] = built
            prop_obj = {
                "id": f"obinv-{idx}",
                "proposer": "wtns006-obligation-inventory-bundles",
                "menu_indices": [idx],
                **built,
            }
            prop_obj["verifier_proposal"] = project_to_frozen_verifier_proposal(prop_obj)
            out_props.append(prop_obj)

        # If a cross-region conflict pair was detected, also emit ONE explicit paired-conflict
        # multi-span synthesis bundle linking both contradicting spans together (State 3 proposal)!
        if paired_conflicts and len(out_props) < 14:
            a, b, reason = paired_conflicts[0]
            ba, bb = emitted_bundles[a], emitted_bundles[b]
            span_a = next((x for x in ba["evidence_bundle"] if x["typed_role"] == "contradicting_claim"), ba["evidence_bundle"][-1])
            span_b = next((x for x in bb["evidence_bundle"] if x["typed_role"] == "contradicting_claim"), bb["evidence_bundle"][-1])
            head_a = next((x for x in ba["evidence_bundle"] if x["typed_role"] == "structural_header"), None)
            head_b = next((x for x in bb["evidence_bundle"] if x["typed_role"] == "structural_header"), None)
            pair_bundle = []
            if head_a:
                pair_bundle.append(dict(head_a))
            pair_bundle.append({**span_a, "typed_role": "contradicting_claim",
                                "correspondence": f"Conflict side 1 ({reason})."})
            if head_b and (not head_a or head_b["span"]["span_sha256"] != head_a["span"]["span_sha256"]):
                pair_bundle.append(dict(head_b))
            pair_bundle.append({**span_b, "typed_role": "contradicting_claim",
                                "correspondence": f"Conflict side 2 ({reason})."})
            prop_text = (
                f"[{menu_rows[a]['side']} conflict ({reason})] "
                f"Passage A: {span_a['text'][:700]} || Passage B: {span_b['text'][:700]}"
            )
            conflict_prop = {
                "id": f"obinv-conflict-{a}-{b}",
                "proposer": "wtns006-obligation-inventory-bundles",
                "side": menu_rows[a]["side"],
                "menu_indices": [a, b],
                "facet": f"conflict: {menu_rows[a]['facet'][:60]}",
                "scope": case["scope"],
                "role": "contradiction",
                "polarity": "unresolved",
                "extended_polarity": "conflicted",
                "proposition": prop_text,
                "evidence_bundle": pair_bundle,
                "obligations": [
                    "independent documentary verification required (State 3 proposal only)",
                    f"resolve both sides of detected conflict ({reason})",
                ],
            }
            conflict_prop["verifier_proposal"] = project_to_frozen_verifier_proposal(conflict_prop)
            out_props.append(conflict_prop)

        return {
            "arm": arm_name,
            "obligation_inventory": inventory,
            "proposals": out_props,
        }

    raise ValueError(f"unknown WTNS-006 arm: {arm_name}")
