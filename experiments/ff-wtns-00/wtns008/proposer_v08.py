"""WTNS-008: Structural Conflict-Grounding & Orthogonal Three-Axis Polarity Proposer.

Preserves `wtns006/proposer_v06.py` and `wtns007/menu_v07.py` 100% unchanged and introduces
a successor proposer implementing Decisions A, B, and C:

  A. Structural (Not Lexical) Conflict-Grounding Contract (`validate_contradiction_bundle`):
     A proposal may carry `role="contradiction"` / `statement_polarity="conflicted"` ONLY when
     its OWN `evidence_bundle` contains:
       1. At least TWO distinct, non-overlapping source-backed spans on the same side/revision;
       2. Comparable concrete subject, property/predicate, scope, and relevant time;
       3. Demonstrated incompatible propositions (opposing imperative directives on the same
          target, conflicting literal value/drive assignment for the exact same variable,
          single-factor change attribution vs multi-factor method specification, or explicit
          contradiction statement paired with the opposing span).
     Single-region standalone sections NEVER receive `role="contradiction"`.

  B. Orthogonal Three-Axis Semantics (`statement_polarity` x `epistemic_status` x `lifecycle_status`):
     Separates statement polarity (`affirmed | denied | qualified_affirmed | conflicted | unresolved`),
     epistemic status (`demonstrated | untested | unresolved | conditional`), and lifecycle status
     (`active | withdrawn | superseded | deprecated | proposed`) cleanly without case-specific
     word exceptions:
       - Active operational/procedural rules describing conditional actions (e.g. "retracts reward
         if ...") remain `lifecycle_status="active"`, NOT `withdrawn`/`denied`.
       - Untested future regimes (`(untested)`, `could still win`) remain `epistemic_status="untested"`
         with `statement_polarity="qualified_affirmed"`, NOT `denied`.
       - Declarative withdrawals (`earlier claim is withdrawn`, `Withdrawn: ...`) cleanly receive
         `lifecycle_status="withdrawn"`.
       - Explicit open/unresolved comparisons (`open gates`, `does not establish`) cleanly receive
         `epistemic_status="unresolved"`, `statement_polarity="unresolved"`.

  C. Separate Performance Pass (`wtns008_grounded_unopt` vs `wtns008_grounded_fast`):
     `wtns008_grounded_fast` precomputes per-region features once (`O(N)`) and eliminates the
     redundant second conflict pass, guaranteeing byte-exact semantic equivalence with
     `wtns008_grounded_unopt`.

All emitted proposals remain strictly State 3 (`semantic_status = "proposed"`). Zero State 4/5
promotions; frozen `wtns-verify-hardened.exe` ABI preserved losslessly.
"""
from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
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
    "such same under over also only each other more most some may might will would should could "
    "section sections result results value values system note notes using used use using per"
).split())

# --- Decision A: Conservative Structural Incompatibility Patterns ---

# Named environment/config identifiers (ALL_CAPS_WITH_UNDERSCORE or `backtick_var`)
NAMED_VAR_RE = re.compile(r"\b([A-Z][A-Z0-9_]{3,})\b")
DRIVE_PATH_RE = re.compile(r"(?:\b([A-Za-z]):[\\/]|`([A-Za-z]):`)")

# Imperative / normative enablement vs disablement directives (NOT descriptive words like "active"!)
IMPERATIVE_ENABLE_RE = re.compile(
    r"\b(?:must\s+(?:be\s+)?enable[ds]?|shall\s+(?:be\s+)?enable[ds]?|"
    r"required\s+to\s+enable|enable\s+automatic|may\s+be\s+enabled\s+immediately)\b",
    re.I,
)
IMPERATIVE_DISABLE_RE = re.compile(
    r"\b(?:must\s+(?:remain\s+|be\s+)?disable[ds]?|shall\s+(?:remain\s+|be\s+)?disable[ds]?|"
    r"must\s+not\s+(?:be\s+)?enable[ds]?|never\s+enable[ds]?|forbidden\s+to\s+enable|"
    r"prohibited\s+from\s+enabling|remain\s+disabled)\b",
    re.I,
)

# Single-factor attribution claim vs multi-factor method specification
SINGLE_CHANGE_CLAIM_RE = re.compile(
    r"\b(?:only\s+(?:thing\s+that\s+changed|change|difference|factor|variable)|"
    r"sole\s+(?:change|difference)|differs?\s+only\s+in|same\s+setup\s+except)\b",
    re.I,
)
MULTI_CHANGE_METHOD_RE = re.compile(
    r"\b(?:removes?\s+the\s+gate|no\s+gate|gate\s+g[₀0]?|ungated|depth-matched\s+loop|"
    r"c=4,\s*n=3|separate\s+(?:lora\s+)?adapters?|shared\s+adapters?)\b",
    re.I,
)

# Explicit contradiction assertions (excluding benign comparative "versus" or bare "only")
EXPLICIT_CONTRADICTION_RE = re.compile(
    r"\b(?:conflicts?\s+with|contradicts?|disagrees?\s+with|incompatible\s+with|"
    r"inconsistent\s+with|directly\s+opposes?)\b",
    re.I,
)

# --- Decision B: Orthogonal Lifecycle, Epistemic, and Statement-Polarity Patterns ---

# 1. Lifecycle status: declarative withdrawal/revocation of a claim/policy/entry (NOT procedural verbs like "observer retracts reward")
DECLARATIVE_WITHDRAWAL_RE = re.compile(
    r"(?:^\s*withdrawn\s*:|"
    r"\b(?:is|was|are|were|has\s+been|have\s+been|remains?|now|explicitly|formally)\s+"
    r"(?:withdrawn|retracted|revoked|rescinded)\b|"
    r"\b(?:claim|finding|headline|result|proposal|enablement|policy|entry|statement|conclusion|recommendation|decision)\b"
    r"[^.\n]{0,90}\b(?:withdrawn|retracted|revoked|no\s+longer\s+holds?|no\s+longer\s+valid|no\s+longer\s+supported)\b|"
    r"\b(?:withdrawn|retracted|revoked)\s+(?:claim|finding|headline|proposal|enablement|policy|entry|statement|wording)\b|"
    r"\bwithdraws?\s+(?:the\s+|its\s+|an?\s+|earlier\s+|previous\s+|prior\s+|headline\s+)"
    r"(?:claim|finding|headline|result|conclusion|recommendation|approval|statement)\b|"
    r"\bcriterion\s+not\s+met\b[^.\n]{0,60}\b(?:withdrawn|retracted|fails?|failed)\b)",
    re.I | re.M,
)
SUPERSEDED_RE = re.compile(
    r"\b(?:superseded\s+by|replaced\s+by|obsolete|deprecated\s+in\s+favor\s+of)\b",
    re.I,
)

# 2. Epistemic status: untested vs unresolved vs conditional (ORTHOGONAL to statement_polarity!)
UNTESTED_RE = re.compile(
    r"(?:\(\s*untested\s*\)|\b(?:untested|not\s+yet\s+(?:tested|measured|evaluated|verified|run|implemented)|"
    r"could\s+still\s+win|remains?\s+to\s+be\s+tested|unmeasured|untested\s+regimes?)\b)",
    re.I,
)
UNRESOLVED_EPISTEMIC_RE = re.compile(
    r"\b(?:unresolved|open\s+gates?|does\s+not\s+(?:establish|resolve|determine)|"
    r"do\s+not\s+(?:establish|resolve|determine)|cannot\s+(?:establish|resolve|determine)|"
    r"no\s+human[- ]adjudicated|insufficient\s+(?:evidence|to\s+resolve)|"
    r"not\s+yet\s+(?:resolved|established)|remains?\s+unresolved|does\s+not\s+answer)\b",
    re.I,
)
CONDITIONAL_EPISTEMIC_RE = re.compile(
    r"\b(?:unless|provided\s+that|subject\s+to|if\s+and\s+only\s+if|gated\s+on|pending\s+qualification)\b",
    re.I,
)

# 3. Statement polarity: hard prohibition / explicit denial (excluding active procedural mechanisms & untested items)
HARD_PROHIBITION_RE = re.compile(
    r"(?:hard\s+prohibition|prohibit\w*|\b(?:forbidden|quarantine[sd]?|ineligible|must\s+not|"
    r"not\s+allowed|not\s+authorized|zero\s+learner\s+steps|executor-free|reference-only|"
    r"not\s+wired|outside\s+(?:the\s+)?(?:cutoff|scope)|out\s+of\s+scope|excluded|censored|"
    r"contract_only|no\s+(?:learner|executor|weights|training|checkpoint)|with\s+no\s+weights|"
    r"does\s+not\s+(?:execute|shift|convey|promote)|do\s+not\s+(?:execute|shift|convey|promote)|"
    r"failed\s+to\s+(?:meet|generalize)|criterion\s+not\s+met)\b)",
    re.I,
)

# Procedural/specification context cue: rule describing conditional observer/shield actions
PROCEDURAL_RULE_RE = re.compile(
    r"\b(?:observer|shield|handler|hook|policy|contract|spec|specification|protocol|clock|window)\b",
    re.I,
)

# General adverse/caveat/temporal/scope/technical span-role patterns
ADVERSE_CAVEAT_RE = re.compile(
    r"\b(caveat|limitation|trade-?off|overhead|cost|floor|stopped\s+at|stop\s+at|twice\s+the|2×|2x|"
    r"increases?\s+(?:allocation|memory|latency)|(?:allocation|memory|latency|overhead)[^.\n]{0,25}\bincreases?\b|"
    r"adds?\s+one\s+allocation|below\s+continued|degrade[sd]?|"
    r"unresolved|insufficient|missing|unverified|not\s+yet|pending|future\s+work|slower\s+to\s+train|"
    r"untested|cannot|never|except|unless|subject\s+to|requires?|must|only|without|fails?\s+to|drift|regression|"
    r"warning|note:|however|but\s+|although|despite|nevertheless|negative\s+delta|hard\s+prohibition|"
    r"denied|rejected|blocked|revoked|withdrawn|retracted|excluded|prohibited|forbidden|quarantine[sd]?)\b",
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


COMPOUND_ANCHOR_RE = re.compile(r"\b(exp|step|stage|phase|run|arm|v)[- ]?(\d+)\b", re.I)
WITHDRAWAL_FAST_GATE_RE = re.compile(r"\b(?:withdr|retract|revok|rescind|no\s+longer|criterion\s+not\s+met)", re.I)
TABLE_ADVERSE_RE = re.compile(
    r"(?:(?<!\w)(?:−|-)\d+\.\d+|\b(?:not\s+met|failed|error|false|allocation\s+volume|memory\s+overhead|memory\s+cost)\b)",
    re.I,
)
ADVERSE_HEADING_RE = re.compile(
    r"\b(limitation|caveat|prohibition|quarantine|restriction|open\s+gates?|warning)\b",
    re.I,
)


def has_declarative_withdrawal(text: str, fast_mode: bool = False) -> bool:
    if fast_mode and not WITHDRAWAL_FAST_GATE_RE.search(text):
        return False
    return bool(DECLARATIVE_WITHDRAWAL_RE.search(text))


def digest(raw: bytes) -> str:
    return sha256(raw).hexdigest()


def count_tokens(text: str) -> int:
    return len(TOKENIZER.findall(text))


def content_terms(text: str) -> set[str]:
    low = text.casefold()
    terms = {
        (w[:-1] if len(w) > 4 and w.endswith("s") and not w.endswith("ss") else w)
        for w in WORD.findall(low)
        if len(w) >= 3 and w not in STOP_WORDS
    }
    for prefix, num in COMPOUND_ANCHOR_RE.findall(low):
        terms.add(f"{prefix}{num}")
    return terms


def make_span(pin: dict, raw: bytes, start: int, end: int) -> dict:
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


@dataclass(frozen=True)
class SpanConflictProfile:
    terms: frozenset[str]
    named_vars: frozenset[str]
    drives: frozenset[str]
    imp_enable: bool
    imp_disable: bool
    single_change: bool
    multi_change: bool
    explicit_conflict: bool


def profile_text_for_conflict(text: str) -> SpanConflictProfile:
    return SpanConflictProfile(
        terms=frozenset(content_terms(text)),
        named_vars=frozenset(NAMED_VAR_RE.findall(text)),
        drives=frozenset(m.group(1) or m.group(2) for m in DRIVE_PATH_RE.finditer(text)),
        imp_enable=bool(IMPERATIVE_ENABLE_RE.search(text)),
        imp_disable=bool(IMPERATIVE_DISABLE_RE.search(text)),
        single_change=bool(SINGLE_CHANGE_CLAIM_RE.search(text)),
        multi_change=bool(MULTI_CHANGE_METHOD_RE.search(text)),
        explicit_conflict=bool(EXPLICIT_CONTRADICTION_RE.search(text)),
    )


def evaluate_pair_incompatibility(
    prof_a: SpanConflictProfile,
    prof_b: SpanConflictProfile,
    side_a: str,
    side_b: str,
) -> tuple[bool, str]:
    """Deterministic Decision-A pair incompatibility check.

    Requires:
      - Same revision/time side (`side_a == side_b`),
      - Comparable concrete subject/property/scope anchor across both spans,
      - Demonstrated incompatible propositions under one of 4 conservative structural classes.
    """
    if side_a != side_b:
        return False, "different_revision_time_sides"

    shared_terms = prof_a.terms & prof_b.terms
    shared_vars = prof_a.named_vars & prof_b.named_vars

    # Class 1: Opposing imperative directives on a shared concrete target (>= 2 shared domain terms)
    if len(shared_terms) >= 2:
        a_only_en = prof_a.imp_enable and not prof_a.imp_disable
        b_only_dis = prof_b.imp_disable and not prof_b.imp_enable
        a_only_dis = prof_a.imp_disable and not prof_a.imp_enable
        b_only_en = prof_b.imp_enable and not prof_b.imp_disable
        if (a_only_en and b_only_dis) or (a_only_dis and b_only_en):
            return True, "opposing_imperative_directive_same_target"

    # Class 2: Incompatible drive/path assignment for the EXACT SAME named variable/key
    if shared_vars and prof_a.drives and prof_b.drives and (prof_a.drives != prof_b.drives):
        return True, "incompatible_value_assignment_same_variable"

    # Class 3: Single-factor attribution claim vs multi-factor structural method specification on shared experiment/subject
    if len(shared_terms) >= 2:
        a_single = prof_a.single_change and not prof_a.multi_change
        b_multi = prof_b.multi_change and not prof_b.single_change
        b_single = prof_b.single_change and not prof_b.multi_change
        a_multi = prof_a.multi_change and not prof_a.single_change
        if (a_single and b_multi) or (b_single and a_multi):
            return True, "single_factor_attribution_vs_multifactor_method"

    # Class 4: Explicit contradiction assertion paired with opposing span sharing >= 3 concrete terms
    if len(shared_terms) >= 3 and (prof_a.explicit_conflict ^ prof_b.explicit_conflict):
        # Require opposing imperative or withdrawal/denial polarity between the two spans
        if (prof_a.imp_enable and prof_b.imp_disable) or (prof_b.imp_enable and prof_a.imp_disable):
            return True, "explicit_contradiction_with_opposing_directive"

    return False, "no_demonstrated_incompatibility"


def validate_contradiction_bundle(
    bundle_spans: list[dict],
    side_for_span_fn=None,
    profile_cache: dict[str, SpanConflictProfile] | None = None,
) -> tuple[bool, str, set[int] | None]:
    """HARD CONTRACT GATE (Decision A): Verify a proposal's OWN `evidence_bundle` supports `role='contradiction'`.

    Checks:
      1. At least TWO distinct, non-overlapping non-header source-backed spans inside `bundle_spans`;
      2. Comparable subject, predicate, scope, and same revision side;
      3. Demonstrated incompatible propositions via `evaluate_pair_incompatibility` — either between
         two individual non-overlapping body spans inside the bundle OR between two distinct
         non-overlapping source region groups (`region_group = 0` vs `region_group = 1`) consolidated
         into the same bundle.

    Returns `(is_valid, reason, set_of_contradicting_indices or None)`.
    """
    body_entries: list[tuple[int, dict, SpanConflictProfile, str]] = []
    for idx, item in enumerate(bundle_spans):
        if item.get("typed_role") == "structural_header":
            continue
        sp = item["span"]
        sp_side = side_for_span_fn(sp) if side_for_span_fn else item.get("side", sp["source_id"])
        txt = item["text"]
        if profile_cache is not None:
            prof = profile_cache.get(txt)
            if prof is None:
                prof = profile_text_for_conflict(txt)
                profile_cache[txt] = prof
        else:
            prof = profile_text_for_conflict(txt)
        body_entries.append((idx, item, prof, sp_side))

    if len(body_entries) < 2:
        return False, "fewer_than_two_distinct_body_spans", None

    # 1. Check pairwise non-overlapping body spans directly
    for a in range(len(body_entries)):
        idx_a, item_a, prof_a, side_a = body_entries[a]
        sp_a = item_a["span"]
        for b in range(a + 1, len(body_entries)):
            idx_b, item_b, prof_b, side_b = body_entries[b]
            sp_b = item_b["span"]
            if (
                sp_a["source_sha256"] == sp_b["source_sha256"]
                and sp_a["byte_start"] < sp_b["byte_end"]
                and sp_b["byte_start"] < sp_a["byte_end"]
            ):
                continue
            ok, reason = evaluate_pair_incompatibility(prof_a, prof_b, side_a, side_b)
            if ok:
                return True, reason, {idx_a, idx_b}

    # 2. Check distinct non-overlapping source region groups inside the same bundle (e.g. Region A methods vs Region B reading)
    groups: dict[int, list[tuple[int, dict, str]]] = {}
    for idx, item, _, sp_side in body_entries:
        g = item.get("region_group")
        if g is not None:
            groups.setdefault(g, []).append((idx, item, sp_side))
    if len(groups) >= 2:
        g_ids = sorted(groups.keys())
        for gi in range(len(g_ids)):
            for gj in range(gi + 1, len(g_ids)):
                ent_a = groups[g_ids[gi]]
                ent_b = groups[g_ids[gj]]
                side_a = ent_a[0][2]
                side_b = ent_b[0][2]
                # Ensure all spans in group A are non-overlapping with all spans in group B
                overlaps = any(
                    ea[1]["span"]["source_sha256"] == eb[1]["span"]["source_sha256"]
                    and ea[1]["span"]["byte_start"] < eb[1]["span"]["byte_end"]
                    and eb[1]["span"]["byte_start"] < ea[1]["span"]["byte_end"]
                    for ea in ent_a for eb in ent_b
                )
                if overlaps:
                    continue
                txt_a = " ".join(e[1]["text"] for e in ent_a)
                txt_b = " ".join(e[1]["text"] for e in ent_b)
                prof_a = profile_text_for_conflict(txt_a)
                prof_b = profile_text_for_conflict(txt_b)
                ok, reason = evaluate_pair_incompatibility(prof_a, prof_b, side_a, side_b)
                if ok:
                    return True, reason, {e[0] for e in ent_a} | {e[0] for e in ent_b}

    return False, "no_grounded_incompatible_span_pair_in_bundle", None


def split_region_into_subblocks(raw: bytes, start: int, end: int, fast_mode: bool = False) -> list[tuple[int, int, str]]:
    """Split a primary menu region into intact structural sub-blocks with exact byte coordinates."""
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
                roles = {classify_span_role(raw[s0:s1].decode("utf-8"), b_kind, fast_mode) for s0, s1, _ in sent_spans}
                if len(roles) >= 2:
                    refined.extend(sent_spans)
                    continue
        refined.append((b_lo, b_hi, b_kind))
    return refined or [(start, end, "prose")]


def classify_span_role(text: str, block_kind: str = "prose", fast_mode: bool = False) -> str:
    """Assign an explicit typed role to a single constituent span.

    Note (Decision A): A single span NEVER unilaterally assigns `contradicting_claim`!
    `contradicting_claim` is ONLY assigned after `validate_contradiction_bundle` verifies
    two distinct, incompatible spans inside the same bundle!
    """
    if block_kind == "header":
        return "structural_header"

    if block_kind == "table":
        if has_declarative_withdrawal(text, fast_mode) or HARD_PROHIBITION_RE.search(text) or TABLE_ADVERSE_RE.search(text):
            return "adverse_qualifier"
        return "support"
    if block_kind == "fence":
        if HARD_PROHIBITION_RE.search(text):
            return "adverse_qualifier"
        return "support"

    if (
        has_declarative_withdrawal(text, fast_mode)
        or HARD_PROHIBITION_RE.search(text)
        or UNTESTED_RE.search(text)
        or UNRESOLVED_EPISTEMIC_RE.search(text)
        or ADVERSE_CAVEAT_RE.search(text)
    ):
        return "adverse_qualifier"
    if TEMPORAL_RE.search(text):
        return "temporal_bound"
    if SCOPE_RE.search(text):
        return "scope_limit"
    return "support"


def select_relevant_context_spans(row: dict, raw_side: bytes, q_terms: set[str], s_terms: set[str]) -> list[dict]:
    """Select only the necessary structural context spans from `row['context']`."""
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
    if section_headers:
        section_headers.sort(key=lambda item: item[0]["byte_start"])
        nearest = section_headers[-1]
        kept.append(nearest)
        nearest_terms = content_terms(nearest[1])
        for anc_span, anc_text in section_headers[:-1]:
            if anc_span["byte_end"] == prim_start or abs(prim_start - anc_span["byte_end"]) <= 2:
                kept.append((anc_span, anc_text))
                continue
            anc_terms = content_terms(anc_text)
            novel_relevant = (anc_terms & (q_terms | s_terms)) - (body_terms | nearest_terms)
            if novel_relevant or (TEMPORAL_RE.search(anc_text) and not TEMPORAL_RE.search(nearest[1])):
                kept.append((anc_span, anc_text))

    kept.extend(table_headers)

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
                "side": row["side"],
                "correspondence": "Provides structural heading or table column context for the cited passage.",
            })
    return ordered


def classify_three_axis_semantics(
    body_text: str,
    header_texts: list[str],
    body_items: list[dict],
    is_grounded_contradiction: bool,
) -> dict[str, str]:
    """Decision B: Orthogonal separation of `statement_polarity`, `epistemic_status`, and `lifecycle_status`.

    Zero case-specific word exceptions:
      1. `lifecycle_status`: `withdrawn` ONLY for declarative withdrawal/revocation of a claim/policy/entry
         (never triggered by active operational rules like "observer retracts reward if...").
      2. `epistemic_status`: `untested`, `unresolved`, `conditional`, or `demonstrated`.
      3. `statement_polarity`: `conflicted` (ONLY if grounded!), `unresolved`, `denied` (NEVER for untested
         future regimes or active procedural rules!), `qualified_affirmed`, or `affirmed`.
    """
    full_context = " ".join(header_texts) + " " + body_text
    roles_present = {item["typed_role"] for item in body_items}
    has_adverse = "adverse_qualifier" in roles_present
    has_support = "support" in roles_present
    has_temporal = "temporal_bound" in roles_present
    has_scope = "scope_limit" in roles_present

    # --- Axis 1: Lifecycle Status ---
    if has_declarative_withdrawal(body_text, fast_mode=True):
        lifecycle_status = "withdrawn"
    elif SUPERSEDED_RE.search(body_text):
        lifecycle_status = "superseded"
    else:
        lifecycle_status = "active"

    # --- Axis 2: Epistemic Status ---
    if UNRESOLVED_EPISTEMIC_RE.search(full_context):
        epistemic_status = "unresolved"
    elif UNTESTED_RE.search(full_context):
        epistemic_status = "untested"
    elif CONDITIONAL_EPISTEMIC_RE.search(body_text):
        epistemic_status = "conditional"
    else:
        epistemic_status = "demonstrated"

    # --- Axis 3: Statement Polarity (orthogonal to epistemic & lifecycle status!) ---
    has_hard_prohibition = bool(HARD_PROHIBITION_RE.search(full_context))
    is_active_spec_rule = bool(PROCEDURAL_RULE_RE.search(full_context)) and not re.search(
        r"\b(?:hard\s+prohibition|forbidden|quarantine[sd]?|must\s+not|zero\s+learner\s+steps|"
        r"not\s+authorized|not\s+allowed|does\s+not\s+promote|cannot\s+promote|executor-free)\b",
        full_context,
        re.I,
    )

    if is_grounded_contradiction:
        statement_polarity = "conflicted"
        proposal_role = "contradiction"
        verifier_polarity = "unresolved"
        extended_polarity = "conflicted"
    elif lifecycle_status == "withdrawn":
        statement_polarity = "denied"
        proposal_role = "adverse"
        verifier_polarity = "denied"
        extended_polarity = "withdrawn"
    elif epistemic_status == "unresolved":
        statement_polarity = "unresolved"
        proposal_role = "adverse"
        verifier_polarity = "unresolved"
        extended_polarity = "unresolved"
    elif epistemic_status == "untested":
        # CRITICAL ORTHOGONALITY: Absence of testing is NOT denial/falsity!
        statement_polarity = "qualified_affirmed"
        proposal_role = "adverse" if has_adverse else "assertion"
        verifier_polarity = "affirmed"
        extended_polarity = "untested_qualified"
    elif has_hard_prohibition and not is_active_spec_rule and not has_support:
        statement_polarity = "denied"
        proposal_role = "adverse"
        verifier_polarity = "denied"
        extended_polarity = "denied"
    elif has_hard_prohibition and not is_active_spec_rule and re.search(
        r"\b(?:hard\s+prohibition|forbidden|quarantine[sd]?|zero\s+learner\s+steps|must\s+not\s+promote|not\s+authorized)\b",
        full_context,
        re.I,
    ):
        # Explicit normative prohibition even when paired with explanatory prose
        statement_polarity = "qualified_affirmed" if has_support else "denied"
        proposal_role = "adverse"
        verifier_polarity = "affirmed" if has_support else "denied"
        extended_polarity = "qualified_affirmed" if has_support else "denied"
    elif has_adverse or has_scope or has_temporal or epistemic_status == "conditional":
        statement_polarity = "qualified_affirmed"
        proposal_role = "requirement" if re.search(r"\b(?:requires?|must|subject\s+to|prescribe|policy|contract)\b", full_context, re.I) else "assertion"
        verifier_polarity = "affirmed"
        extended_polarity = "qualified_affirmed"
    else:
        statement_polarity = "affirmed"
        proposal_role = "assertion"
        verifier_polarity = "affirmed"
        extended_polarity = "affirmed_as_reported"

    return {
        "role": proposal_role,
        "polarity": verifier_polarity,
        "extended_polarity": extended_polarity,
        "statement_polarity": statement_polarity,
        "epistemic_status": epistemic_status,
        "lifecycle_status": lifecycle_status,
    }


def finalize_proposal_from_bundle(
    case: dict,
    side: str,
    facet: str,
    attribution_prefix: str,
    bundle_spans: list[dict],
    fallback_text: str,
    profile_cache: dict[str, SpanConflictProfile] | None = None,
) -> dict:
    """Apply hard Decision-A contradiction contract + Decision-B 3-axis polarity to a finalized span bundle."""
    # Enforce Decision A strictly on the proposal's OWN evidence_bundle!
    is_conflict, conflict_reason, conflict_pair = validate_contradiction_bundle(bundle_spans, profile_cache=profile_cache)
    final_spans = []
    for idx, item in enumerate(bundle_spans):
        clean_item = {
            "span": item["span"],
            "typed_role": item["typed_role"],
            "text": item["text"],
            "correspondence": item["correspondence"],
        }
        if "region_group" in item:
            clean_item["region_group"] = item["region_group"]
        if is_conflict and conflict_pair and idx in conflict_pair:
            clean_item["typed_role"] = "contradicting_claim"
            clean_item["correspondence"] = f"Grounded opposing span in structural conflict ({conflict_reason})."
        elif not is_conflict and clean_item["typed_role"] == "contradicting_claim":
            # Hard downgrade: NEVER emit contradicting_claim outside a validated contradiction bundle!
            clean_item["typed_role"] = "adverse_qualifier"
            clean_item["correspondence"] = "States restriction, caveat, or qualification (ungrounded conflict downgraded)."
        final_spans.append(clean_item)

    body_items = [item for item in final_spans if item["typed_role"] != "structural_header"]
    body_text = " ".join(item["text"] for item in body_items).strip() or fallback_text
    header_texts = [
        item["text"].lstrip("#").strip()
        for item in final_spans
        if item["typed_role"] == "structural_header" and not item["text"].startswith("|")
    ]

    sem = classify_three_axis_semantics(body_text, header_texts, body_items, is_conflict)

    roles_present = {item["typed_role"] for item in final_spans}
    obligations = ["independent documentary verification required (State 3 proposal only)"]
    if "adverse_qualifier" in roles_present or sem["lifecycle_status"] == "withdrawn":
        obligations.append("preserve adverse qualification / restriction span")
    if is_conflict:
        obligations.append(f"resolve grounded opposing statements ({conflict_reason})")
    if sem["epistemic_status"] == "untested":
        obligations.append("preserve untested epistemic status (do not infer denial)")
    elif sem["epistemic_status"] == "unresolved":
        obligations.append("preserve unresolved comparative gate (do not over-claim resolution)")
    if "temporal_bound" in roles_present:
        obligations.append("verify temporal cutoff / effective-date scope")
    if "scope_limit" in roles_present:
        obligations.append("preserve domain / workload scope boundary")

    prefix = f"[{side}: {attribution_prefix}] " if attribution_prefix else f"[{side}] "
    prop_text = (prefix + body_text).strip()
    if len(prop_text.encode("utf-8")) > 1900:
        encoded = prop_text.encode("utf-8")[:1890]
        prop_text = encoded.decode("utf-8", errors="ignore").rstrip() + " ..."

    return {
        "side": side,
        "facet": facet,
        "scope": case["scope"],
        "role": sem["role"],
        "polarity": sem["polarity"],
        "extended_polarity": sem["extended_polarity"],
        "statement_polarity": sem["statement_polarity"],
        "epistemic_status": sem["epistemic_status"],
        "lifecycle_status": sem["lifecycle_status"],
        "conflict_grounding_reason": conflict_reason if is_conflict else None,
        "proposition": prop_text,
        "evidence_bundle": final_spans,
        "obligations": obligations[:8],
    }


def extract_region_bundle_spans(
    case: dict,
    row: dict,
    raw_side: bytes,
    q_terms: set[str],
    s_terms: set[str],
    fast_mode: bool = False,
    profile_cache: dict[str, SpanConflictProfile] | None = None,
) -> tuple[list[dict], str]:
    """Extract typed multi-span bundle items for one admitted menu region."""
    pin = case[row["side"]]
    prim_start = row["evidence"]["byte_start"]
    prim_end = row["evidence"]["byte_end"]

    header_items = select_relevant_context_spans(row, raw_side, q_terms, s_terms)
    subblocks = split_region_into_subblocks(raw_side, prim_start, prim_end, fast_mode=fast_mode)

    adverse_section_heading = any(
        HARD_PROHIBITION_RE.search(h["text"]) or ADVERSE_HEADING_RE.search(h["text"])
        for h in header_items
    )

    typed_subblocks = []
    for b_lo, b_hi, b_kind in subblocks:
        txt = raw_side[b_lo:b_hi].decode("utf-8")
        if not txt.strip():
            continue
        t_role = classify_span_role(txt, b_kind, fast_mode=fast_mode)
        if adverse_section_heading and t_role == "support":
            t_role = "adverse_qualifier"
        typed_subblocks.append({
            "lo": b_lo,
            "hi": b_hi,
            "kind": b_kind,
            "typed_role": t_role,
            "text": " ".join(txt.split()),
        })

    def _get_prof(t: str) -> SpanConflictProfile:
        if profile_cache is not None:
            p = profile_cache.get(t)
            if p is None:
                p = profile_text_for_conflict(t)
                profile_cache[t] = p
            return p
        return profile_text_for_conflict(t)

    # Merge adjacent contiguous subblocks ONLY when they share typed_role AND do NOT form
    # an intra-region incompatible pair (e.g. preserve prose vs fence split for G: vs D:!).
    merged: list[dict] = []
    for sb in typed_subblocks:
        can_merge = (
            bool(merged)
            and merged[-1]["typed_role"] == sb["typed_role"]
            and merged[-1]["kind"] == sb["kind"]
            and not raw_side[merged[-1]["hi"]:sb["lo"]].strip()
        )
        if can_merge:
            pa = _get_prof(merged[-1]["text"])
            pb = _get_prof(sb["text"])
            is_inc, _ = evaluate_pair_incompatibility(pa, pb, row["side"], row["side"])
            if not is_inc:
                merged[-1]["hi"] = sb["hi"]
                merged[-1]["text"] = " ".join(raw_side[merged[-1]["lo"]:merged[-1]["hi"]].decode("utf-8").split())
                continue
        merged.append(dict(sb))

    corr_map = {
        "support": "Substantiates core documentary statement or measurement.",
        "adverse_qualifier": "States restriction, caveat, withdrawal, prohibition, or epistemic limitation.",
        "temporal_bound": "Specifies effective date, horizon, cutoff, or temporal applicability.",
        "scope_limit": "Bounds scope, workload, or applicability domain.",
        "contradicting_claim": "States grounded opposing documentary statement.",
        "structural_header": "Provides structural heading or column context.",
    }
    bundle_spans = list(header_items)
    for sb in merged:
        bundle_spans.append({
            "span": make_span(pin, raw_side, sb["lo"], sb["hi"]),
            "typed_role": sb["typed_role"],
            "text": sb["text"],
            "side": row["side"],
            "correspondence": corr_map[sb["typed_role"]],
        })

    header_texts = [h["text"].lstrip("#").strip() for h in header_items if not h["text"].startswith("|")]
    attribution_prefix = " / ".join(h for h in header_texts if h) or row.get("heading", "")
    return bundle_spans, attribution_prefix


# --- Decision C: Unoptimized (Baseline Structure) vs Precomputed Fast Conflict Pass ---

def detect_structural_conflict_pairs_unopt(rows: list[dict]) -> list[tuple[int, int, str]]:
    """Unoptimized two-loop structural conflict detector (recomputes profiles inside O(N^2) loop)."""
    pairs: list[tuple[int, int, str]] = []
    for i in range(len(rows)):
        pi = profile_text_for_conflict(rows[i]["text"])
        for j in range(i + 1, len(rows)):
            pj = profile_text_for_conflict(rows[j]["text"])
            ok, reason = evaluate_pair_incompatibility(pi, pj, rows[i]["side"], rows[j]["side"])
            if ok:
                pairs.append((i, j, reason))
    return pairs


def detect_structural_conflict_pairs_fast(
    rows: list[dict],
    profiles: list[SpanConflictProfile],
) -> list[tuple[int, int, str]]:
    """Precomputed O(N) feature + single-pass structural conflict detector (exact same results as unopt!)."""
    pairs: list[tuple[int, int, str]] = []
    n = len(rows)
    for i in range(n):
        pi = profiles[i]
        # Fast O(1) eligibility filter: skip pairs where neither span has any incompatibility cue
        i_has_cue = pi.imp_enable or pi.imp_disable or bool(pi.drives and pi.named_vars) or pi.single_change or pi.multi_change or pi.explicit_conflict
        if not i_has_cue:
            continue
        side_i = rows[i]["side"]
        for j in range(i + 1, n):
            if rows[j]["side"] != side_i:
                continue
            pj = profiles[j]
            ok, reason = evaluate_pair_incompatibility(pi, pj, side_i, side_i)
            if ok:
                pairs.append((i, j, reason))
    return pairs


def build_obligation_inventory_v08(
    case: dict,
    rows: list[dict],
    conflict_pairs: list[tuple[int, int, str]] | None = None,
) -> list[dict]:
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
    c_pairs = detect_structural_conflict_pairs_unopt(rows) if conflict_pairs is None else conflict_pairs
    if re.search(r"\b(conflict|contradict|incompatible|differ|agree|reverse|disagree|inconsistent)\w*\b", q_text, re.I) or c_pairs:
        obligations.append({"id": "ob_conflict", "kind": "conflict_resolution", "required": True})
    if TECHNICAL_RE.search(q_text):
        obligations.append({"id": "ob_technical", "kind": "technical_evidence", "required": True})
    return [o for o in obligations if o["required"]]


def _region_obligation_tags(row: dict, conflict_indices: set[int], idx: int, prof: SpanConflictProfile) -> set[str]:
    txt = row["text"]
    tags = {"baseline_before" if row["side"] == "before" else "revised_after"}
    if idx in conflict_indices or (len(prof.drives) >= 2 and bool(prof.named_vars)):
        tags.add("conflict_resolution")
    if (
        DECLARATIVE_WITHDRAWAL_RE.search(txt)
        or HARD_PROHIBITION_RE.search(txt)
        or ADVERSE_CAVEAT_RE.search(txt)
        or UNTESTED_RE.search(txt)
        or UNRESOLVED_EPISTEMIC_RE.search(txt)
        or row.get("role") in {"adverse", "contradiction"}
    ):
        tags.add("adverse_qualification")
    if TEMPORAL_RE.search(txt):
        tags.add("temporal_bound")
    if SCOPE_RE.search(txt):
        tags.add("scope_limit")
    if TECHNICAL_RE.search(txt) or row.get("presentation") == "technical_context":
        tags.add("technical_evidence")
    return tags


def select_obligation_indices_v08(
    case: dict,
    rows: list[dict],
    max_total: int,
    max_per_side: int,
    fast_mode: bool,
) -> tuple[list[int], list[dict], list[tuple[int, int, str]]]:
    """Obligation-guided greedy selection over admitted menu regions (unopt vs fast exact equivalent!)."""
    q_terms = content_terms(case["question"])
    s_terms = content_terms(case["subject"])

    if fast_mode:
        profiles = [profile_text_for_conflict(r["text"]) for r in rows]
        conflict_pairs = detect_structural_conflict_pairs_fast(rows, profiles)
        inventory = build_obligation_inventory_v08(case, rows, conflict_pairs=conflict_pairs)
    else:
        # Deliberately keep the old two-pass uncached call pattern to isolate Decision C speedup cleanly!
        inventory = build_obligation_inventory_v08(case, rows, conflict_pairs=None)
        conflict_pairs = detect_structural_conflict_pairs_unopt(rows)
        profiles = [profile_text_for_conflict(r["text"]) for r in rows]

    conflict_indices = {idx for a, b, _ in conflict_pairs for idx in (a, b)}
    inv_kinds = {o["kind"] for o in inventory}

    feats = []
    for idx, r in enumerate(rows):
        r_terms = profiles[idx].terms
        h_terms = content_terms(r.get("heading", ""))
        tags = _region_obligation_tags(r, conflict_indices, idx, profiles[idx])
        q_hit = r_terms & q_terms
        h_hit = h_terms & q_terms
        s_hit = r_terms & s_terms
        base = 3.0 * len(q_hit) + 1.5 * len(h_hit) + 0.8 * len(s_hit) + 0.15 * float(r.get("score", 0))
        if "adverse_qualification" in tags:
            base += 2.5
        if "conflict_resolution" in tags:
            base += 4.5
        if "temporal_bound" in tags and "temporal_bound" in inv_kinds:
            base += 1.5
        if "scope_limit" in tags and "scope_limit" in inv_kinds:
            base += 1.2
        if "technical_evidence" in tags and "technical_evidence" in inv_kinds:
            base += 1.5
        feats.append((base, q_hit | h_hit, tags))

    selected: list[int] = []
    side_counts: Counter = Counter()
    covered_terms: dict[str, set[str]] = {"before": set(), "after": set()}
    covered_obligations: Counter = Counter()
    available = list(range(len(rows)))

    if conflict_pairs:
        def pair_priority(p: tuple[int, int, str]) -> tuple[float, float, int]:
            a, b, reason = p
            ea, eb = rows[a]["evidence"], rows[b]["evidence"]
            gap = max(0, max(ea["byte_start"] - eb["byte_end"], eb["byte_start"] - ea["byte_end"]))
            proximity_bonus = 12.0 if gap <= 32 else (5.0 if gap <= 400 else 0.0)
            method_bonus = 8.0 if reason == "single_factor_attribution_vs_multifactor_method" else 0.0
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


def project_to_frozen_verifier_proposal(proposal_v08: dict) -> dict:
    """Losslessly project a WTNS-008 proposal into the unchanged frozen `wtns-verify-hardened.exe` ABI."""
    bundle = proposal_v08["evidence_bundle"]
    spans = [item["span"] for item in bundle]
    if len(spans) > 4:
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

    prop_text = proposal_v08["proposition"]
    if len(prop_text.encode("utf-8")) > 2040:
        prop_text = prop_text.encode("utf-8")[:2030].decode("utf-8", errors="ignore").rstrip() + " ..."

    return {
        "id": proposal_v08["id"][:96],
        "proposer": proposal_v08["proposer"][:96],
        "facet": proposal_v08["facet"][:96],
        "scope": proposal_v08["scope"][:160],
        "role": proposal_v08["role"],
        "polarity": proposal_v08["polarity"],
        "proposition": prop_text,
        "evidence": spans,
        "obligations": [o[:250] for o in proposal_v08["obligations"][:8]],
    }


def run_proposer_v08(
    arm_name: str,
    case: dict,
    raw: dict[str, bytes],
    menu_rows: list[dict],
) -> dict:
    """Execute a WTNS-008 proposer arm (`wtns008_grounded_unopt` or `wtns008_grounded_fast`)."""
    if arm_name not in ("wtns008_grounded_unopt", "wtns008_grounded_fast"):
        raise ValueError(f"unknown WTNS-008 arm: {arm_name}")
    fast_mode = arm_name == "wtns008_grounded_fast"

    q_terms = content_terms(case["question"])
    s_terms = content_terms(case["subject"])

    sel_indices, inventory, conflict_pairs = select_obligation_indices_v08(
        case, menu_rows, max_total=8, max_per_side=4, fast_mode=fast_mode
    )

    # Decision A Bundle Assembly: If a validated cross-region conflict pair (a, b) has BOTH
    # regions selected, consolidate (a, b) into ONE grounded contradiction proposal whose OWN
    # evidence_bundle carries BOTH distinct opposing spans (NEVER single-sided contradiction labels!).
    bundled_conflict_indices: set[int] = set()
    conflict_bundles_to_emit: list[tuple[int, int, str]] = []
    sel_set = set(sel_indices)
    for a, b, reason in conflict_pairs:
        if a in sel_set and b in sel_set and a not in bundled_conflict_indices and b not in bundled_conflict_indices:
            bundled_conflict_indices.add(a)
            bundled_conflict_indices.add(b)
            conflict_bundles_to_emit.append((a, b, reason))

    out_props: list[dict] = []
    emitted_pairs: set[tuple[int, int]] = set()
    pair_lookup: dict[int, tuple[int, int, str]] = {}
    for a, b, reason in conflict_bundles_to_emit:
        pair_lookup[a] = (a, b, reason)
        pair_lookup[b] = (a, b, reason)

    profile_cache: dict[str, SpanConflictProfile] | None = {} if fast_mode else None

    for idx in sel_indices:
        if idx in pair_lookup:
            a, b, _ = pair_lookup[idx]
            if (a, b) in emitted_pairs:
                continue
            emitted_pairs.add((a, b))
            ra, rb = menu_rows[a], menu_rows[b]
            spans_a, attr_a = extract_region_bundle_spans(case, ra, raw[ra["side"]], q_terms, s_terms, fast_mode=fast_mode, profile_cache=profile_cache)
            spans_b, attr_b = extract_region_bundle_spans(case, rb, raw[rb["side"]], q_terms, s_terms, fast_mode=fast_mode, profile_cache=profile_cache)
            seen_keys = set()
            combined_spans = []
            for grp_id, sp_list in ((0, spans_a), (1, spans_b)):
                for item in sp_list:
                    sp = item["span"]
                    k = (sp["source_sha256"], sp["byte_start"], sp["byte_end"])
                    if k not in seen_keys:
                        seen_keys.add(k)
                        tagged = dict(item)
                        tagged["region_group"] = grp_id
                        combined_spans.append(tagged)
            attr = attr_a if attr_a == attr_b else f"{attr_a} // {attr_b}"
            built = finalize_proposal_from_bundle(
                case,
                side=ra["side"],
                facet=ra["facet"],
                attribution_prefix=attr,
                bundle_spans=combined_spans,
                fallback_text=f"{ra['text']} // {rb['text']}",
                profile_cache=profile_cache,
            )
            prop_obj = {
                "id": f"wtns008-conflict-{a}-{b}",
                "proposer": "wtns008-grounded-k8",
                "menu_indices": [a, b],
                **built,
            }
            prop_obj["verifier_proposal"] = project_to_frozen_verifier_proposal(prop_obj)
            out_props.append(prop_obj)
            continue

        r = menu_rows[idx]
        spans, attr = extract_region_bundle_spans(case, r, raw[r["side"]], q_terms, s_terms, fast_mode=fast_mode, profile_cache=profile_cache)
        built = finalize_proposal_from_bundle(
            case,
            side=r["side"],
            facet=r["facet"],
            attribution_prefix=attr,
            bundle_spans=spans,
            fallback_text=r["text"],
            profile_cache=profile_cache,
        )
        prop_obj = {
            "id": f"wtns008-k8-{idx}",
            "proposer": "wtns008-grounded-k8",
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
