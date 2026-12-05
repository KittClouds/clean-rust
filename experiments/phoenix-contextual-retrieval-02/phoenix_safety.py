#!/usr/bin/env python3
"""Auditable tokenization, protected-ID detection, and alternate-query safety validation."""
from __future__ import annotations

import re

STOPWORDS = frozenset({
    "a", "an", "and", "are", "as", "at", "be", "been", "being", "but", "by", "can", "could",
    "did", "do", "does", "doing", "done", "for", "from", "had", "has", "have", "having", "he",
    "her", "here", "hers", "him", "his", "how", "i", "if", "in", "into", "is", "it", "its",
    "may", "me", "might", "more", "most", "must", "my", "no", "not", "of", "on", "or", "other",
    "our", "out", "over", "same", "shall", "she", "should", "so", "some", "such", "than", "that",
    "the", "their", "them", "then", "there", "these", "they", "this", "those", "through", "to",
    "too", "under", "up", "very", "was", "we", "were", "what", "when", "where", "which", "while",
    "who", "whom", "why", "will", "with", "would", "you", "your",
})

# Explicitly audited biomedical naming tokens for optional named-disease alias arm only
NAMED_DISEASE_TOKENS = frozenset({
    "covid", "19", "sars", "cov2", "cov", "2", "coronavirus", "2019", "ncov",
})

EXPLICIT_NEGATIONS = frozenset({"not", "never", "without", "no", "neither", "nor"})

# Directed or symmetric conflict pairs: if a appears in orig and b is newly introduced in alt
# while absent from orig (or a was dropped and replaced by b), reject.
POLARITY_ROLE_PAIRS = frozenset({
    ("allow", "forbid"), ("forbid", "allow"),
    ("allows", "forbids"), ("forbids", "allows"),
    ("prove", "disprove"), ("disprove", "prove"),
    ("proved", "disproved"), ("disproved", "proved"),
    ("holds", "lacks"), ("lacks", "holds"),
    ("hold", "lack"), ("lack", "hold"),
    ("current", "former"), ("former", "current"),
    ("active", "deprecated"), ("deprecated", "active"),
    ("active", "inactive"), ("inactive", "active"),
    ("increase", "decrease"), ("decrease", "increase"),
    ("increases", "decreases"), ("decreases", "increases"),
    ("rise", "fall"), ("fall", "rise"),
    ("accept", "reject"), ("reject", "accept"),
    ("approve", "block"), ("block", "approve"),
    ("approved", "blocked"), ("blocked", "approved"),
    ("true", "false"), ("false", "true"),
    ("start", "stop"), ("stop", "start"),
    ("begin", "end"), ("end", "begin"),
    ("old", "new"), ("new", "old"),
    ("always", "never"), ("never", "always"),
    ("supported", "unresolved"), ("unresolved", "supported"),
    ("replaced", "preserved"), ("preserved", "replaced"),
    ("must", "may"), ("may", "must"),
    ("transfer", "receive"), ("receive", "transfer"),
    ("transferred", "received"), ("received", "transferred"),
    ("supersede", "precede"), ("precede", "supersede"),
    ("superseded", "preceded"), ("preceded", "superseded"),
    ("depends", "supports"), ("supports", "depends"),
    ("depend", "support"), ("support", "depend"),
    ("latest", "initial"), ("initial", "latest"),
})


def qps_tokenize_plain(text: str) -> list[str]:
    """Exact QPS lowercase tokenization matching phoenix-lexical-qps/src/tokenize.rs."""
    out: list[str] = []
    buf: list[str] = []
    for ch in text:
        if ch.isalnum() or ch == "_":
            buf.append(ch.lower())
        elif buf:
            out.append("".join(buf))
            buf.clear()
    if buf:
        out.append("".join(buf))
    return out


def qps_tokenize_with_protection(text: str) -> list[dict]:
    """Tokenize into QPS tokens while tagging protected exact identifiers/versions/numbers."""
    tokens: list[dict] = []
    n = len(text)
    i = 0
    while i < n:
        ch = text[i]
        if ch.isalnum() or ch in "_-.":
            j = i
            while j < n and (text[j].isalnum() or text[j] in "_-."):
                j += 1
            raw_span = text[i:j]
            ls = 0
            rs = len(raw_span)
            while ls < rs and raw_span[ls] in "-.":
                ls += 1
            while rs > ls and raw_span[rs - 1] in "-.":
                rs -= 1
            if rs > ls:
                span = raw_span[ls:rs]
                span_has_marker = any(c.isascii() and (c.isdigit() or c == "_") for c in span)
                k = 0
                m = len(span)
                while k < m:
                    if span[k].isalnum() or span[k] == "_":
                        k2 = k
                        while k2 < m and (span[k2].isalnum() or span[k2] == "_"):
                            k2 += 1
                        orig = span[k:k2]
                        lower = orig.lower()
                        has_digit_or_us = any(c.isascii() and (c.isdigit() or c == "_") for c in lower)
                        ascii_alpha = [c for c in orig if c.isascii() and c.isalpha()]
                        is_upper_prefix = (
                            span_has_marker
                            and len(ascii_alpha) > 0
                            and all(c.isupper() for c in ascii_alpha)
                        )
                        tokens.append({
                            "token": lower,
                            "orig": orig,
                            "protected": bool(has_digit_or_us or is_upper_prefix),
                        })
                        k = k2
                    else:
                        k += 1
            i = j
        else:
            i += 1
    return tokens


def has_digit_or_underscore(tok: str) -> bool:
    return any(c.isascii() and (c.isdigit() or c == "_") for c in tok)


def validate_alternate_query(
    orig_text: str,
    alt_text: str,
    allow_named_disease_aliases: bool = False,
) -> tuple[bool, str, str]:
    """
    Validate an alternate query against Phoenix safety invariants:
    1) Protected IDs, versions, and numbers preserved verbatim (with optional explicit disease alias set).
    2) Polarity, modality, negation, and antisymmetric role reversals forbidden.
    3) Bounded (1..128 tokens) and genuinely distinct from literal query.
    Returns (is_valid, reason, normalized_alt_text).
    """
    orig_tok_objs = qps_tokenize_with_protection(orig_text)[:128]
    orig_tokens = [t["token"] for t in orig_tok_objs]
    alt_tokens = qps_tokenize_plain(alt_text)

    if not alt_tokens:
        return False, "empty_alt", ""
    if len(alt_tokens) > 128:
        alt_tokens = alt_tokens[:128]

    if alt_tokens == orig_tokens:
        return False, "identical_to_orig", ""

    orig_set = set(orig_tokens)
    alt_set = set(alt_tokens)

    # Rule 1: Protected-ID / numeric / version integrity
    orig_prot = [t["token"] for t in orig_tok_objs if t["protected"]]
    orig_has_disease = any(tok in NAMED_DISEASE_TOKENS for tok in orig_tokens)
    for pt in orig_prot:
        if pt not in alt_set:
            if allow_named_disease_aliases and pt in NAMED_DISEASE_TOKENS and orig_has_disease:
                continue
            return False, f"dropped_protected_id:{pt}", ""

    for at in alt_tokens:
        if has_digit_or_underscore(at) and at not in orig_set:
            if allow_named_disease_aliases and at in NAMED_DISEASE_TOKENS and orig_has_disease:
                continue
            return False, f"introduced_id_or_number:{at}", ""

    # Rule 2: Polarity, modality, and role-reversal integrity
    for a, b in POLARITY_ROLE_PAIRS:
        if a in orig_set and b in alt_set and b not in orig_set:
            return False, f"polarity_role_flip:{a}->{b}", ""

    for neg in EXPLICIT_NEGATIONS:
        if neg in alt_set and neg not in orig_set:
            return False, f"introduced_negation:{neg}", ""

    if len(orig_tokens) <= 25:
        for neg in ("not", "never", "without", "no"):
            if neg in orig_set and neg not in alt_set:
                return False, f"dropped_short_query_negation:{neg}", ""

    return True, "ok", " ".join(alt_tokens)
