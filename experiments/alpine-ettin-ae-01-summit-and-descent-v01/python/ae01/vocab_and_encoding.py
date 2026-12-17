"""Deterministic lawful tokenizer, vocabulary, and D0..D4 episode encoding for AE-01.

Implements strict information-boundary enforcement:
- Operational input encoders (`encode_support_event`, `encode_query_item`, `encode_episode`)
  NEVER read `evaluator_only`.
- Unseen nonce verbs and entity surfaces map to bounded open hashed buckets (`hash_id % 64`)
  so they never collapse into `UNK=1` and never leak ground-truth primitive op tokens.
- Diagnostic modes `D1_ROLE_SPANS .. D4_KNOWN_MEANINGS` activate strictly when explicitly
  requested via `mode`.
"""

from __future__ import annotations

import hashlib
import json
import re
from pathlib import Path
from typing import Any, Dict, Iterable, List, Mapping, Optional, Sequence, Tuple

import torch

MAX_CONTAINERS = 6
N_SYM_CLASSES = 7   # 0 = EMPTY, 1..6 = alpha..omega
N_OBS_STATES = 8    # 0 = UNKNOWN (-1), 1 = EMPTY (0), 2..7 = alpha..omega (1..6)
N_REL_CLASSES = 3   # 0 = ENTAILED, 1 = CONTRADICTED, 2 = UNKNOWN
NONCE_HASH_BUCKETS = 64
EVENT_ID_BUCKETS = 64
MAX_PROMPT_TOKENS = 48
MAX_AST_TOKENS = 32

DIAGNOSTIC_MODES = (
    "D0_RAW",
    "D1_ROLE_SPANS",
    "D2_BOUND_HANDLES",
    "D3_TYPED_AST",
    "D4_KNOWN_MEANINGS",
)

AUTHORITY_TO_ID: Dict[str, int] = {
    "LAWFUL_OBSERVED": 0,
    "NOISY_OBS": 1,
    "WITHHELD": 2,
    "CONFLICT": 3,
    "SHAM": 4,
}

REL_LABEL_TO_ID: Dict[str, int] = {
    "ENTAILED": 0,
    "CONTRADICTED": 1,
    "UNKNOWN": 2,
}

QUERY_KIND_TO_ID: Dict[str, int] = {
    "EXECUTION": 0,
    "RELATIONAL": 1,
}

ROLE_TAG_TO_ID: Dict[str, int] = {
    "none": 0,
    "primary": 1,
    "main": 2,
    "spare": 3,
    "upper": 4,
    "lower": 5,
    "inner": 6,
    "outer": 7,
    "other": 8,
    "left": 9,
    "right": 10,
    "aux": 11,
}

_TOKEN_RE = re.compile(r"[A-Za-z0-9_]+|[^\w\s]")


def assert_non_confirm_path(path: str | Path) -> Path:
    """Block accidental reads of `confirm_custody` in development/calibration code."""
    p = Path(path)
    norm = str(p).replace("\\", "/").lower()
    if "confirm_custody" in norm:
        raise PermissionError(
            f"Custody guard blocked read of confirm_custody path during dev/training: {path}"
        )
    return p


def _stable_hash_bucket(text: str, modulo: int, domain: str = "ae01") -> int:
    digest = hashlib.blake2b(f"{domain}:{text}".encode("utf-8"), digest_size=8).digest()
    return int.from_bytes(digest, "little") % modulo


def stable_payload_sha256(payload: Mapping[str, Any]) -> str:
    """Compute canonical SHA-256 hex digest of a lawful payload dictionary."""
    encoded = json.dumps(payload, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return hashlib.sha256(encoded.encode("utf-8")).hexdigest()


class AE01Vocabulary:
    """Deterministic vocabulary with special, world/control, AST, and open-hashed nonce buckets."""

    PAD = 0
    UNK = 1
    BOS = 2
    EOS = 3
    SEP = 4
    EVT_BOUND = 5

    _BASE_WORDS: Tuple[str, ...] = (
        "<pad>",
        "<unk>",
        "<bos>",
        "<eos>",
        "<sep>",
        "<evt>",
        # World alphabet & states
        "empty",
        "unknown",
        "alpha",
        "beta",
        "gamma",
        "delta",
        "sigma",
        "omega",
        # Condition & temporal control words
        "if",
        "unless",
        "holds",
        "before",
        "after",
        "first",
        "then",
        "do",
        "not",
        "and",
        "or",
        "into",
        "from",
        "to",
        "with",
        "on",
        "in",
        "at",
        "the",
        "a",
        "is",
        "are",
        "of",
        "does",
        "hold",
        "container",
        "slot",
        "state",
        "query",
        "execution",
        "relational",
        "entailed",
        "contradicted",
        # Role tags & canonical handle markers
        "primary",
        "main",
        "spare",
        "other",
        "upper",
        "lower",
        "inner",
        "outer",
        "left",
        "right",
        "aux",
        "crate",
        "vessel",
        "box",
        "token",
        "never",
        "otherwise",
        "prior",
        "failing",
        "that",
        "let",
        "be",
        "swapped",
        "refrain",
        "ensure",
        "h0",
        "h1",
        "h2",
        "h3",
        "h4",
        "h5",
        # Punctuation
        ",",
        ".",
        ":",
        ";",
        "(",
        ")",
        # D3 AST structural keywords (never emitted under D0_RAW)
        "ast_always",
        "ast_if_empty",
        "ast_unless_empty",
        "ast_if_holds",
        "ast_negated",
        "ast_affirmed",
        # D4 diagnostic-only known primitive op tokens (never emitted unless D4_KNOWN_MEANINGS)
        "d4_copy",
        "d4_move",
        "d4_swap",
        "d4_clear",
    )

    _D4_CANONICAL_OPS: Dict[str, str] = {
        "COPY": "d4_copy",
        "MOVE": "d4_move",
        "SWAP": "d4_swap",
        "CLEAR": "d4_clear",
    }

    def __init__(self, n_nonce_buckets: int = NONCE_HASH_BUCKETS) -> None:
        self.n_nonce_buckets = int(n_nonce_buckets)
        self.token_to_id: Dict[str, int] = {tok: idx for idx, tok in enumerate(self._BASE_WORDS)}
        self.nonce_hash_base = len(self._BASE_WORDS)
        self.event_marker_base = self.nonce_hash_base + self.n_nonce_buckets
        self.vocab_size = self.event_marker_base + EVENT_ID_BUCKETS

    def tokenize_with_offsets(self, text: str) -> List[Tuple[str, int, int]]:
        """Tokenize text deterministically while preserving character `[start, end]` offsets."""
        return [(m.group(0), m.start(), m.end()) for m in _TOKEN_RE.finditer(text or "")]

    def token_id(
        self,
        raw_token: str,
        *,
        mode: str = "D0_RAW",
        known_meanings: Optional[Mapping[str, str]] = None,
    ) -> int:
        """Map a surface token to a deterministic ID, hashing unseen nonce tokens cleanly."""
        low = raw_token.lower()
        if mode == "D4_KNOWN_MEANINGS" and known_meanings is not None:
            mapped_op = known_meanings.get(raw_token) or known_meanings.get(low)
            if mapped_op is not None:
                op_tok = self._D4_CANONICAL_OPS.get(mapped_op.upper())
                if op_tok is not None:
                    return self.token_to_id[op_tok]

        # Prevent D3/D4 internal keywords from leaking through raw surface text
        if low.startswith("ast_") or low.startswith("d4_"):
            return self.nonce_hash_base + _stable_hash_bucket(low, self.n_nonce_buckets, domain="nonce")

        if low in self.token_to_id:
            return self.token_to_id[low]

        # Open hashed bucket for unseen nonce verbs / entity surfaces (never UNK collapse!)
        return self.nonce_hash_base + _stable_hash_bucket(low, self.n_nonce_buckets, domain="nonce")

    def event_marker_id(self, event_id: str) -> int:
        return self.event_marker_base + _stable_hash_bucket(event_id, EVENT_ID_BUCKETS, domain="evid")

    def encode_text(
        self,
        text: str,
        *,
        max_len: int = MAX_PROMPT_TOKENS,
        mode: str = "D0_RAW",
        d1_spans: Optional[Sequence[Sequence[int]]] = None,
        known_meanings: Optional[Mapping[str, str]] = None,
        event_id: Optional[str] = None,
    ) -> Tuple[List[int], List[int], List[int]]:
        """Encode prompt text into `(token_ids, attn_mask, d1_span_tags)` padded to `max_len`."""
        if mode not in DIAGNOSTIC_MODES:
            raise ValueError(f"Unsupported diagnostic mode {mode!r}; expected one of {DIAGNOSTIC_MODES}")

        toks = self.tokenize_with_offsets(text)
        ids: List[int] = [self.BOS]
        span_tags: List[int] = [0]

        if event_id is not None:
            ids.append(self.EVT_BOUND)
            span_tags.append(0)
            ids.append(self.event_marker_id(event_id))
            span_tags.append(0)

        use_d1 = mode in ("D1_ROLE_SPANS", "D2_BOUND_HANDLES", "D3_TYPED_AST", "D4_KNOWN_MEANINGS")
        spans = list(d1_spans) if (use_d1 and d1_spans is not None) else []

        for tok, start, end in toks:
            if len(ids) >= max_len - 1:
                break
            ids.append(self.token_id(tok, mode=mode, known_meanings=known_meanings))
            tag = 0
            if spans:
                for sp_idx, sp in enumerate(spans):
                    if len(sp) >= 2 and start < int(sp[1]) and end > int(sp[0]):
                        tag = min(sp_idx + 1, 7)
                        break
            span_tags.append(tag)

        ids.append(self.EOS)
        span_tags.append(0)
        mask = [1] * len(ids)

        pad_len = max_len - len(ids)
        if pad_len > 0:
            ids.extend([self.PAD] * pad_len)
            mask.extend([0] * pad_len)
            span_tags.extend([0] * pad_len)

        return ids[:max_len], mask[:max_len], span_tags[:max_len]

    def encode_d3_ast(
        self,
        ast_obj: Any,
        *,
        max_len: int = MAX_AST_TOKENS,
        mode: str = "D0_RAW",
        known_meanings: Optional[Mapping[str, str]] = None,
    ) -> Tuple[List[int], List[int]]:
        """Encode `parsed_hint_d3_ast` strictly under D3/D4 diagnostic modes (zeroed otherwise)."""
        if mode not in ("D3_TYPED_AST", "D4_KNOWN_MEANINGS") or not ast_obj:
            return [self.PAD] * max_len, [0] * max_len

        ids: List[int] = [self.BOS]
        clauses = ast_obj.get("clauses", []) if isinstance(ast_obj, Mapping) else []
        for clause in clauses:
            if len(ids) >= max_len - 2:
                break
            if isinstance(clause, (list, tuple)) and len(clause) == 2:
                cond, call = clause[0], clause[1]
            elif isinstance(clause, Mapping):
                cond, call = clause.get("condition", {}), clause.get("action", {})
            else:
                continue

            # Condition encoding
            if isinstance(cond, str):
                cond_kind = cond
                cond_handle = None
                cond_sym = None
            elif isinstance(cond, Mapping):
                cond_kind = str(cond.get("kind", cond.get("type", "Always")))
                cond_handle = cond.get("handle")
                cond_sym = cond.get("sym")
            else:
                cond_kind, cond_handle, cond_sym = "Always", None, None

            cond_tok = {
                "Always": "ast_always",
                "IfEmpty": "ast_if_empty",
                "UnlessEmpty": "ast_unless_empty",
                "IfHolds": "ast_if_holds",
            }.get(cond_kind, "ast_always")
            ids.append(self.token_to_id[cond_tok])
            if cond_handle is not None and 0 <= int(cond_handle) < MAX_CONTAINERS:
                ids.append(self.token_to_id[f"h{int(cond_handle)}"])
            if cond_sym is not None and 0 <= int(cond_sym) < N_SYM_CLASSES:
                sym_names = ("empty", "alpha", "beta", "gamma", "delta", "sigma", "omega")
                ids.append(self.token_to_id[sym_names[int(cond_sym)]])

            # ActionCall encoding (keeps nonce verb hashed unless D4_KNOWN_MEANINGS)
            if isinstance(call, Mapping):
                verb = str(call.get("verb", ""))
                args = call.get("args", []) or []
                neg = bool(call.get("negated", False))
                ids.append(self.token_to_id["ast_negated" if neg else "ast_affirmed"])
                if verb:
                    ids.append(self.token_id(verb, mode=mode, known_meanings=known_meanings))
                for arg in args:
                    if len(ids) >= max_len - 2:
                        break
                    if 0 <= int(arg) < MAX_CONTAINERS:
                        ids.append(self.token_to_id[f"h{int(arg)}"])
            ids.append(self.SEP)

        ids.append(self.EOS)
        mask = [1] * len(ids)
        pad_len = max_len - len(ids)
        if pad_len > 0:
            ids.extend([self.PAD] * pad_len)
            mask.extend([0] * pad_len)
        return ids[:max_len], mask[:max_len]


def _encode_obs_vector(obs: Optional[Sequence[int]], n_containers: int) -> Tuple[List[int], List[int]]:
    """Map `i8` obs in `-1..6` to `0..7` (`0=UNKNOWN, 1=EMPTY, 2..7=alpha..omega`) + valid mask."""
    vals = [0] * MAX_CONTAINERS
    mask = [0] * MAX_CONTAINERS
    n_c = max(0, min(MAX_CONTAINERS, int(n_containers)))
    for i in range(n_c):
        mask[i] = 1
        if obs is not None and i < len(obs):
            v = int(obs[i])
            if -1 <= v <= 6:
                vals[i] = v + 1
            else:
                vals[i] = 0
    return vals, mask


def _encode_containers_meta(
    containers_meta: Optional[Sequence[Mapping[str, Any]]],
    n_containers: int,
    vocab: AE01Vocabulary,
) -> Tuple[List[int], List[int]]:
    """Encode container `role_tag` IDs and surface hash IDs (no hidden truth)."""
    role_ids = [0] * MAX_CONTAINERS
    surf_ids = [vocab.PAD] * MAX_CONTAINERS
    if not containers_meta:
        return role_ids, surf_ids
    for idx, meta in enumerate(containers_meta):
        h = int(meta.get("handle", idx))
        if 0 <= h < min(MAX_CONTAINERS, n_containers):
            role = str(meta.get("role_tag", "none")).lower()
            role_ids[h] = ROLE_TAG_TO_ID.get(role, 0)
            surf = str(meta.get("surface", ""))
            if surf:
                surf_ids[h] = vocab.token_id(surf, mode="D0_RAW")
    return role_ids, surf_ids


def encode_support_event(
    event: Mapping[str, Any],
    *,
    n_containers: int,
    vocab: Optional[AE01Vocabulary] = None,
    mode: str = "D0_RAW",
    deliver_due_feedback: bool = False,
    known_meanings: Optional[Mapping[str, str]] = None,
    max_prompt_tokens: int = MAX_PROMPT_TOKENS,
    max_ast_tokens: int = MAX_AST_TOKENS,
) -> Dict[str, Any]:
    """Encode one lawful `SupportEvent` strictly without accessing any evaluator_only fields."""
    if vocab is None:
        vocab = AE01Vocabulary()
    if mode not in DIAGNOSTIC_MODES:
        raise ValueError(f"Unsupported diagnostic mode {mode!r}")

    event_id = str(event.get("event_id", "ev_unknown"))
    seq_idx = int(event.get("seq_idx", 0))
    authority = str(event.get("source_authority", "LAWFUL_OBSERVED"))
    authority_id = AUTHORITY_TO_ID.get(authority, AUTHORITY_TO_ID["WITHHELD"])
    feedback_delay = int(event.get("feedback_delay", 0))
    prompt_text = str(event.get("prompt_text", ""))

    d1_spans = event.get("parsed_hint_d1_spans") if mode != "D0_RAW" else None
    tok_ids, tok_mask, d1_tags = vocab.encode_text(
        prompt_text,
        max_len=max_prompt_tokens,
        mode=mode,
        d1_spans=d1_spans,
        known_meanings=known_meanings if mode == "D4_KNOWN_MEANINGS" else None,
        event_id=event_id,
    )

    init_obs_vals, container_mask = _encode_obs_vector(event.get("initial_obs"), n_containers)

    raw_final = event.get("final_obs")
    lawful_obs_source = authority in ("LAWFUL_OBSERVED", "NOISY_OBS")
    is_due = (feedback_delay == 0) or deliver_due_feedback
    if lawful_obs_source and is_due and raw_final is not None:
        final_obs_vals, _ = _encode_obs_vector(raw_final, n_containers)
        final_obs_avail = 1
    else:
        final_obs_vals = [0] * MAX_CONTAINERS
        final_obs_avail = 0

    d2_handles = [0] * MAX_CONTAINERS
    d2_handles_avail = 0
    if mode in ("D2_BOUND_HANDLES", "D3_TYPED_AST", "D4_KNOWN_MEANINGS"):
        raw_h = event.get("parsed_hint_d2_handles") or []
        for idx, h in enumerate(raw_h[:MAX_CONTAINERS]):
            hv = int(h)
            if 0 <= hv < MAX_CONTAINERS:
                d2_handles[idx] = hv + 1  # 1-indexed so 0 denotes unbound
                d2_handles_avail = 1

    ast_ids, ast_mask = vocab.encode_d3_ast(
        event.get("parsed_hint_d3_ast"),
        max_len=max_ast_tokens,
        mode=mode,
        known_meanings=known_meanings if mode == "D4_KNOWN_MEANINGS" else None,
    )

    # Canonical lawful payload hash for Clock-I replay/conflict deduplication
    lawful_payload = {
        "seq_idx": seq_idx,
        "source_authority": authority,
        "prompt_text": prompt_text,
        "initial_obs": list(event.get("initial_obs") or []),
        "final_obs": list(raw_final) if (lawful_obs_source and is_due and raw_final is not None) else None,
        "feedback_delay": feedback_delay,
    }
    payload_hash = stable_payload_sha256(lawful_payload)

    return {
        "event_id": event_id,
        "payload_hash": payload_hash,
        "seq_idx": seq_idx,
        "authority": authority,
        "authority_id": authority_id,
        "feedback_delay": feedback_delay,
        "token_ids": tok_ids,
        "token_mask": tok_mask,
        "d1_span_tags": d1_tags,
        "d2_handles": d2_handles,
        "d2_handles_avail": d2_handles_avail,
        "ast_ids": ast_ids,
        "ast_mask": ast_mask,
        "initial_obs": init_obs_vals,
        "final_obs": final_obs_vals,
        "final_obs_avail": final_obs_avail,
        "container_mask": container_mask,
    }


def encode_query_item(
    query: Mapping[str, Any],
    *,
    n_containers: int,
    vocab: Optional[AE01Vocabulary] = None,
    mode: str = "D0_RAW",
    known_meanings: Optional[Mapping[str, str]] = None,
    max_prompt_tokens: int = MAX_PROMPT_TOKENS,
    max_ast_tokens: int = MAX_AST_TOKENS,
) -> Dict[str, Any]:
    """Encode a `QueryItem` (`EXECUTION` or `RELATIONAL`) without reading evaluator_only."""
    if vocab is None:
        vocab = AE01Vocabulary()
    if mode not in DIAGNOSTIC_MODES:
        raise ValueError(f"Unsupported diagnostic mode {mode!r}")

    prompt_text = str(query.get("prompt_text", ""))
    query_kind = str(query.get("query_kind", "EXECUTION")).upper()
    query_kind_id = QUERY_KIND_TO_ID.get(query_kind, 0)

    d1_spans = query.get("parsed_hint_d1_spans") if mode != "D0_RAW" else None
    tok_ids, tok_mask, d1_tags = vocab.encode_text(
        prompt_text,
        max_len=max_prompt_tokens,
        mode=mode,
        d1_spans=d1_spans,
        known_meanings=known_meanings if mode == "D4_KNOWN_MEANINGS" else None,
        event_id=None,
    )

    init_obs_vals, container_mask = _encode_obs_vector(query.get("initial_obs"), n_containers)

    t_rel = query.get("target_relation")
    if isinstance(t_rel, Mapping):
        rel_handle = max(0, min(MAX_CONTAINERS - 1, int(t_rel.get("handle", 0))))
        rel_sym = max(0, min(N_SYM_CLASSES - 1, int(t_rel.get("sym", 0))))
        has_rel = 1
    else:
        rel_handle, rel_sym, has_rel = 0, 0, 0

    d2_handles = [0] * MAX_CONTAINERS
    if mode in ("D2_BOUND_HANDLES", "D3_TYPED_AST", "D4_KNOWN_MEANINGS"):
        raw_h = query.get("parsed_hint_d2_handles") or []
        for idx, h in enumerate(raw_h[:MAX_CONTAINERS]):
            hv = int(h)
            if 0 <= hv < MAX_CONTAINERS:
                d2_handles[idx] = hv + 1

    ast_ids, ast_mask = vocab.encode_d3_ast(
        query.get("parsed_hint_d3_ast"),
        max_len=max_ast_tokens,
        mode=mode,
        known_meanings=known_meanings if mode == "D4_KNOWN_MEANINGS" else None,
    )

    return {
        "query_id": str(query.get("query_id", "q0")),
        "query_kind": query_kind,
        "query_kind_id": query_kind_id,
        "token_ids": tok_ids,
        "token_mask": tok_mask,
        "d1_span_tags": d1_tags,
        "d2_handles": d2_handles,
        "ast_ids": ast_ids,
        "ast_mask": ast_mask,
        "initial_obs": init_obs_vals,
        "container_mask": container_mask,
        "target_rel_handle": rel_handle,
        "target_rel_sym": rel_sym,
        "has_target_rel": has_rel,
    }


def encode_episode(
    episode: Mapping[str, Any],
    *,
    vocab: Optional[AE01Vocabulary] = None,
    mode: str = "D0_RAW",
    deliver_due_feedback: bool = True,
    diagnostic_known_meanings: Optional[Mapping[str, str]] = None,
) -> Dict[str, Any]:
    """Encode an episode's lawful inputs (`support_events` + `query` + `containers_meta`).

    Never reads `evaluator_only`. `diagnostic_known_meanings` is only honored when
    `mode == "D4_KNOWN_MEANINGS"` and must come from the diagnostic harness, never
    silently from `evaluator_only`.
    """
    if vocab is None:
        vocab = AE01Vocabulary()
    n_containers = int(episode.get("n_containers", MAX_CONTAINERS))
    role_ids, surf_ids = _encode_containers_meta(episode.get("containers_meta"), n_containers, vocab)

    km = diagnostic_known_meanings if mode == "D4_KNOWN_MEANINGS" else None
    support = [
        encode_support_event(
            ev,
            n_containers=n_containers,
            vocab=vocab,
            mode=mode,
            deliver_due_feedback=deliver_due_feedback,
            known_meanings=km,
        )
        for ev in (episode.get("support_events") or [])
    ]
    query = encode_query_item(
        episode.get("query") or {},
        n_containers=n_containers,
        vocab=vocab,
        mode=mode,
        known_meanings=km,
    )
    return {
        "episode_id": str(episode.get("episode_id", "ep_0")),
        "n_containers": n_containers,
        "role_ids": role_ids,
        "surface_ids": surf_ids,
        "support_events": support,
        "query": query,
    }


def extract_eval_targets(episode: Mapping[str, Any]) -> Dict[str, Any]:
    """Extract evaluation ground-truth targets for loss/metrics (separate from operational input encoding)."""
    ev_only = episode.get("evaluator_only") or {}
    expected_worlds = ev_only.get("expected_world_states") or []
    n_containers = int(episode.get("n_containers", MAX_CONTAINERS))

    # Primary world target (all 0..6, padded to MAX_CONTAINERS)
    primary_world = [0] * MAX_CONTAINERS
    has_world_target = 0
    if expected_worlds:
        w0 = expected_worlds[0]
        for i in range(min(n_containers, MAX_CONTAINERS, len(w0))):
            primary_world[i] = int(w0[i])
        has_world_target = 1

    rel_label_str = ev_only.get("expected_relational_label")
    if rel_label_str in REL_LABEL_TO_ID:
        rel_label = REL_LABEL_TO_ID[rel_label_str]
        has_rel_target = 1
    else:
        rel_label = REL_LABEL_TO_ID["UNKNOWN"]
        has_rel_target = 0

    is_identifiable = bool(ev_only.get("is_identifiable", len(expected_worlds) == 1))
    is_ambiguous = bool(ev_only.get("is_ambiguous_reference", False)) or (not is_identifiable)
    abstain_target = 1.0 if is_ambiguous else 0.0

    return {
        "primary_world": primary_world,
        "expected_world_states": [list(w) for w in expected_worlds],
        "has_world_target": has_world_target,
        "rel_label": rel_label,
        "has_rel_target": has_rel_target,
        "is_identifiable": is_identifiable,
        "is_ambiguous": is_ambiguous,
        "abstain_target": abstain_target,
    }


def collate_episode_batch(
    episodes: Sequence[Mapping[str, Any]],
    *,
    vocab: Optional[AE01Vocabulary] = None,
    mode: str = "D0_RAW",
    deliver_due_feedback: bool = True,
    diagnostic_known_meanings: Optional[Mapping[str, str]] = None,
    include_targets: bool = True,
    device: Optional[torch.device | str] = None,
) -> Dict[str, Any]:
    """Collate raw episode dicts into batch-first `[B, ...]` tensors ready for GPU/CPU."""
    if vocab is None:
        vocab = AE01Vocabulary()
    B = len(episodes)
    if B == 0:
        raise ValueError("Cannot collate empty episode batch")

    encoded = [
        encode_episode(
            ep,
            vocab=vocab,
            mode=mode,
            deliver_due_feedback=deliver_due_feedback,
            diagnostic_known_meanings=diagnostic_known_meanings,
        )
        for ep in episodes
    ]

    S_max = max(1, max(len(e["support_events"]) for e in encoded))
    T_p = MAX_PROMPT_TOKENS
    T_a = MAX_AST_TOKENS
    C = MAX_CONTAINERS

    sup_tokens = torch.zeros((B, S_max, T_p), dtype=torch.long)
    sup_mask = torch.zeros((B, S_max, T_p), dtype=torch.long)
    sup_d1 = torch.zeros((B, S_max, T_p), dtype=torch.long)
    sup_d2 = torch.zeros((B, S_max, C), dtype=torch.long)
    sup_ast = torch.zeros((B, S_max, T_a), dtype=torch.long)
    sup_ast_mask = torch.zeros((B, S_max, T_a), dtype=torch.long)
    sup_init_obs = torch.zeros((B, S_max, C), dtype=torch.long)
    sup_final_obs = torch.zeros((B, S_max, C), dtype=torch.long)
    sup_final_avail = torch.zeros((B, S_max), dtype=torch.float32)
    sup_valid = torch.zeros((B, S_max), dtype=torch.bool)
    sup_auth = torch.full((B, S_max), AUTHORITY_TO_ID["WITHHELD"], dtype=torch.long)
    sup_delay = torch.zeros((B, S_max), dtype=torch.long)

    q_tokens = torch.zeros((B, T_p), dtype=torch.long)
    q_mask = torch.zeros((B, T_p), dtype=torch.long)
    q_d1 = torch.zeros((B, T_p), dtype=torch.long)
    q_d2 = torch.zeros((B, C), dtype=torch.long)
    q_ast = torch.zeros((B, T_a), dtype=torch.long)
    q_ast_mask = torch.zeros((B, T_a), dtype=torch.long)
    q_init_obs = torch.zeros((B, C), dtype=torch.long)
    q_c_mask = torch.zeros((B, C), dtype=torch.float32)
    q_kind = torch.zeros((B,), dtype=torch.long)
    q_rel_handle = torch.zeros((B,), dtype=torch.long)
    q_rel_sym = torch.zeros((B,), dtype=torch.long)
    q_has_rel = torch.zeros((B,), dtype=torch.float32)

    role_ids = torch.zeros((B, C), dtype=torch.long)
    surface_ids = torch.zeros((B, C), dtype=torch.long)
    n_containers = torch.zeros((B,), dtype=torch.long)

    sup_event_ids: List[List[str]] = []
    sup_payload_hashes: List[List[str]] = []
    sup_authorities: List[List[str]] = []
    episode_ids: List[str] = []

    for b, enc in enumerate(encoded):
        episode_ids.append(enc["episode_id"])
        n_containers[b] = enc["n_containers"]
        role_ids[b] = torch.tensor(enc["role_ids"], dtype=torch.long)
        surface_ids[b] = torch.tensor(enc["surface_ids"], dtype=torch.long)

        ev_ids_b: List[str] = []
        hashes_b: List[str] = []
        auths_b: List[str] = []
        for s, ev in enumerate(enc["support_events"]):
            sup_tokens[b, s] = torch.tensor(ev["token_ids"], dtype=torch.long)
            sup_mask[b, s] = torch.tensor(ev["token_mask"], dtype=torch.long)
            sup_d1[b, s] = torch.tensor(ev["d1_span_tags"], dtype=torch.long)
            sup_d2[b, s] = torch.tensor(ev["d2_handles"], dtype=torch.long)
            sup_ast[b, s] = torch.tensor(ev["ast_ids"], dtype=torch.long)
            sup_ast_mask[b, s] = torch.tensor(ev["ast_mask"], dtype=torch.long)
            sup_init_obs[b, s] = torch.tensor(ev["initial_obs"], dtype=torch.long)
            sup_final_obs[b, s] = torch.tensor(ev["final_obs"], dtype=torch.long)
            sup_final_avail[b, s] = float(ev["final_obs_avail"])
            sup_valid[b, s] = True
            sup_auth[b, s] = ev["authority_id"]
            sup_delay[b, s] = ev["feedback_delay"]
            ev_ids_b.append(ev["event_id"])
            hashes_b.append(ev["payload_hash"])
            auths_b.append(ev["authority"])
        sup_event_ids.append(ev_ids_b)
        sup_payload_hashes.append(hashes_b)
        sup_authorities.append(auths_b)

        q = enc["query"]
        q_tokens[b] = torch.tensor(q["token_ids"], dtype=torch.long)
        q_mask[b] = torch.tensor(q["token_mask"], dtype=torch.long)
        q_d1[b] = torch.tensor(q["d1_span_tags"], dtype=torch.long)
        q_d2[b] = torch.tensor(q["d2_handles"], dtype=torch.long)
        q_ast[b] = torch.tensor(q["ast_ids"], dtype=torch.long)
        q_ast_mask[b] = torch.tensor(q["ast_mask"], dtype=torch.long)
        q_init_obs[b] = torch.tensor(q["initial_obs"], dtype=torch.long)
        q_c_mask[b] = torch.tensor(q["container_mask"], dtype=torch.float32)
        q_kind[b] = q["query_kind_id"]
        q_rel_handle[b] = q["target_rel_handle"]
        q_rel_sym[b] = q["target_rel_sym"]
        q_has_rel[b] = float(q["has_target_rel"])

    batch: Dict[str, Any] = {
        "episode_ids": episode_ids,
        "n_containers": n_containers,
        "role_ids": role_ids,
        "surface_ids": surface_ids,
        "support_tokens": sup_tokens,
        "support_mask": sup_mask,
        "support_d1_spans": sup_d1,
        "support_d2_handles": sup_d2,
        "support_ast_tokens": sup_ast,
        "support_ast_mask": sup_ast_mask,
        "support_initial_obs": sup_init_obs,
        "support_final_obs": sup_final_obs,
        "support_final_avail": sup_final_avail,
        "support_valid": sup_valid,
        "support_authority_id": sup_auth,
        "support_delay": sup_delay,
        "support_event_ids": sup_event_ids,
        "support_payload_hashes": sup_payload_hashes,
        "support_authorities": sup_authorities,
        "query_tokens": q_tokens,
        "query_mask": q_mask,
        "query_d1_spans": q_d1,
        "query_d2_handles": q_d2,
        "query_ast_tokens": q_ast,
        "query_ast_mask": q_ast_mask,
        "query_initial_obs": q_init_obs,
        "query_container_mask": q_c_mask,
        "query_kind": q_kind,
        "query_rel_handle": q_rel_handle,
        "query_rel_sym": q_rel_sym,
        "query_has_rel": q_has_rel,
    }

    if include_targets:
        targets = [extract_eval_targets(ep) for ep in episodes]
        batch["target_world"] = torch.tensor([t["primary_world"] for t in targets], dtype=torch.long)
        batch["target_has_world"] = torch.tensor([t["has_world_target"] for t in targets], dtype=torch.float32)
        batch["target_rel"] = torch.tensor([t["rel_label"] for t in targets], dtype=torch.long)
        batch["target_has_rel"] = torch.tensor([t["has_rel_target"] for t in targets], dtype=torch.float32)
        batch["target_abstain"] = torch.tensor([t["abstain_target"] for t in targets], dtype=torch.float32)
        batch["target_identifiable"] = torch.tensor([t["is_identifiable"] for t in targets], dtype=torch.bool)
        batch["target_expected_worlds"] = [t["expected_world_states"] for t in targets]

    if device is not None:
        dev = torch.device(device)
        for k, v in list(batch.items()):
            if isinstance(v, torch.Tensor):
                batch[k] = v.to(dev)

    return batch
