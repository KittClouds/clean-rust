"""AE-02 Deterministic Lawful Encoding & Collision-Free Episode-Local Lexical Identity.

Strictly obeys INFORMATION-AUTHORITY-CONTRACT.md:
- Operational paths NEVER read `evaluator_only` (`hidden_mapping`, `expected_world_states`, etc.).
- Supports `lexical_mode="hash64"` (AE-01 C0 comparator) vs `lexical_mode="episode_local"`
  (deterministic local lexical slots V0..V7 & C0..C5 derived purely from observable prompts
  and public container/nonce lists — ZERO intra-episode verb collisions, ZERO hidden leakage).
"""

from __future__ import annotations

import hashlib
import re
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import torch

MAX_CONTAINERS = 6
MAX_LOCAL_VERBS = 8
MAX_SUPPORT_STEPS = 8
MAX_PROMPT_TOKENS = 48
N_SYM_CLASSES = 7     # 0=Empty, 1..6=alpha..omega
N_OBS_STATES = 8      # 0=Unknown(-1), 1=Empty(0), 2..7=alpha..omega
N_REL_CLASSES = 3     # 0=ENTAILED, 1=CONTRADICTED, 2=UNKNOWN
NONCE_HASH_BUCKETS = 64

AUTHORITY_TO_ID = {
    "LAWFUL_OBSERVED": 0,
    "NOISY_OBS": 1,
    "WITHHELD": 2,
    "CONFLICT": 3,
    "SHAM": 4,
}
REL_LABEL_TO_ID = {"ENTAILED": 0, "CONTRADICTED": 1, "UNKNOWN": 2}
QUERY_KIND_TO_ID = {"EXECUTION": 0, "RELATIONAL": 1}

_TOKEN_RE = re.compile(r"[A-Za-z0-9_]+|[^\w\s]")


def _stable_hash_bucket(text: str, modulo: int, domain: str = "ae02") -> int:
    digest = hashlib.blake2b(f"{domain}:{text}".encode("utf-8"), digest_size=8).digest()
    return int.from_bytes(digest, "little") % modulo


class AE02Vocabulary:
    """Shared static structural vocabulary + episode-local verb/container slot tokens."""

    PAD = 0
    UNK = 1
    BOS = 2
    EOS = 3
    SEP = 4
    NEG_TOK = 5

    _STATIC_WORDS: Tuple[str, ...] = (
        "<pad>", "<unk>", "<bos>", "<eos>", "<sep>", "<neg>",
        "empty", "unknown", "alpha", "beta", "gamma", "delta", "sigma", "omega",
        "if", "unless", "holds", "before", "after", "first", "then", "do", "not",
        "and", "or", "into", "from", "to", "with", "on", "in", "at", "the", "a",
        "is", "are", "of", "does", "hold", "otherwise", "never", "refrain", "ensure",
        "let", "be", "crate", "vessel", "box", "vault", "failing", "that",
        ",", ".", ":", ";", "(", ")",
        # Condition/clause keywords
        "primary", "main", "spare", "other", "upper", "lower", "inner", "outer", "left", "right", "aux",
        # Episode-local collision-free slots (strictly assigned by observable order, never by meaning)
        "<v0>", "<v1>", "<v2>", "<v3>", "<v4>", "<v5>", "<v6>", "<v7>",
        "<c0>", "<c1>", "<c2>", "<c3>", "<c4>", "<c5>",
    )

    def __init__(self) -> None:
        self.tok2id: Dict[str, int] = {t: i for i, t in enumerate(self._STATIC_WORDS)}
        self.nonce_hash_base = len(self._STATIC_WORDS)
        self.vocab_size = self.nonce_hash_base + NONCE_HASH_BUCKETS

    def tokenize(self, text: str) -> List[str]:
        return _TOKEN_RE.findall(text or "")

    def build_episode_lexical_maps(self, episode: Mapping[str, Any]) -> Tuple[Dict[str, int], Dict[str, List[int]]]:
        """Deterministically assign episode-local lexical handles `<v0>..<v7>` from observable metadata ONLY.
        Uses sorted alphabetical order (or observable list order) — strictly independent of `evaluator_only`!
        """
        verb_map: Dict[str, int] = {}
        for idx, v in enumerate(sorted(set(str(x).lower() for x in episode.get("nonce_verbs") or []))):
            if idx < MAX_LOCAL_VERBS:
                verb_map[v] = idx

        surf_handles: Dict[str, List[int]] = {}
        for cm in episode.get("containers_meta") or []:
            s = str(cm["surface"]).lower()
            surf_handles.setdefault(s, []).append(int(cm["handle"]))
        return verb_map, surf_handles

    def encode_prompt_text(
        self,
        text: str,
        *,
        lexical_mode: str,
        verb_map: Mapping[str, int],
        surf_handles: Mapping[str, List[int]],
        max_len: int = MAX_PROMPT_TOKENS,
    ) -> Tuple[List[int], List[int]]:
        toks = self.tokenize(text)
        ids = [self.BOS]
        for tok in toks:
            if len(ids) >= max_len - 1:
                break
            low = tok.lower()
            if lexical_mode == "episode_local":
                if low in verb_map:
                    ids.append(self.tok2id[f"<v{verb_map[low]}>"])
                    continue
                if low in surf_handles:
                    h0 = surf_handles[low][0]
                    ids.append(self.tok2id[f"<c{min(h0, MAX_CONTAINERS - 1)}>"])
                    continue
            if low in self.tok2id:
                ids.append(self.tok2id[low])
            else:
                ids.append(self.nonce_hash_base + _stable_hash_bucket(low, NONCE_HASH_BUCKETS, domain="ae01"))
        ids.append(self.EOS)
        mask = [1] * len(ids)
        if len(ids) < max_len:
            pad = max_len - len(ids)
            ids.extend([self.PAD] * pad)
            mask.extend([0] * pad)
        return ids[:max_len], mask[:max_len]


def extract_observable_clause_structure(
    event_or_query: Mapping[str, Any],
    *,
    containers_meta: Sequence[Mapping[str, Any]],
    verb_map: Mapping[str, int],
) -> Dict[str, Any]:
    """Parse observable instruction surface structure into role-aligned slots WITHOUT touching evaluator_only.

    NOTE: Uses ONLY the lawful prompt text (tokens & container surface mentions) so operational models
    never inspect `evaluator_only`, and explicitly supports both structured AST hint verification and pure text parse!
    """
    text = str(event_or_query.get("prompt_text", ""))
    toks = _TOKEN_RE.findall(text)
    surf_to_handles: Dict[str, List[int]] = {}
    for cm in containers_meta:
        surf_to_handles.setdefault(str(cm["surface"]).lower(), []).append(int(cm["handle"]))

    # Extract clauses deterministically from observable surface string
    # Format examples: "Bask Moss into Lark.", "First Clop Lark into Moss; then bask Opal with Gale.",
    # "If Gale is empty, dint Lark into Moss; otherwise furl Gale with North."
    lower_text = text.lower()
    verbs_found: List[int] = []
    args_found: List[int] = []
    negated = ("do not " in lower_text) or ("never " in lower_text) or ("refrain " in lower_text)

    # Split multi-clause on "; then " or " then " if present for clause 0 / clause 1
    clauses_raw = [c.strip() for c in lower_text.replace("first ", "").split("; then ") if c.strip()]
    parsed_clauses = []
    for cl_txt in clauses_raw[:2]:
        cl_toks = _TOKEN_RE.findall(cl_txt)
        cl_v = -1
        cl_args: List[int] = []
        # Skip conditional "if ... ," clause prefix for action args extraction if semicolon/comma exists
        act_part = cl_txt
        if ("if " in cl_txt or "unless " in cl_txt) and "," in cl_txt:
            act_part = cl_txt.split(",", 1)[1]
        if "; otherwise " in act_part:
            act_part = act_part.split("; otherwise ", 1)[0]
        act_toks = _TOKEN_RE.findall(act_part)
        for t in act_toks:
            if t in verb_map and cl_v == -1:
                cl_v = verb_map[t]
            elif t in surf_to_handles:
                cl_args.append(surf_to_handles[t][0])
        if cl_v >= 0:
            parsed_clauses.append((cl_v, cl_args, "do not " in act_part or "never " in act_part))

    if parsed_clauses:
        v0, a0, neg0 = parsed_clauses[0]
        verbs_found = [c[0] for c in parsed_clauses]
        args_found = list(a0)
    else:
        for t in toks:
            tl = t.lower()
            if tl in verb_map:
                verbs_found.append(verb_map[tl])
            elif tl in surf_to_handles:
                args_found.append(surf_to_handles[tl][0])

    # Build padded fixed arity arg slot array up to 4 formal args: a[0..3] in 0..5, padded -1
    pad_args = [-1] * 4
    arg_mask = [0] * 4
    for i, a in enumerate(args_found[:4]):
        pad_args[i] = int(a)
        arg_mask[i] = 1

    # Also extract 2nd clause if present for compositional L1/L2 execution
    v1 = parsed_clauses[1][0] if len(parsed_clauses) > 1 else -1
    pad_args_1 = [-1] * 4
    if len(parsed_clauses) > 1:
        for i, a in enumerate(parsed_clauses[1][1][:4]):
            pad_args_1[i] = int(a)

    return {
        "primary_verb_idx": int(verbs_found[0]) if verbs_found else -1,
        "secondary_verb_idx": int(v1),
        "primary_args": pad_args,
        "secondary_args": pad_args_1,
        "n_clauses": len(parsed_clauses),
        "negated": int(negated),
    }


def _encode_obs(obs: Optional[Sequence[int]], n_c: int) -> Tuple[List[int], List[int]]:
    vals = [0] * MAX_CONTAINERS
    mask = [0] * MAX_CONTAINERS
    nc = min(MAX_CONTAINERS, int(n_c))
    for i in range(nc):
        mask[i] = 1
        if obs is not None and i < len(obs):
            v = int(obs[i])
            vals[i] = (v + 1) if -1 <= v <= 6 else 0
    return vals, mask


def collate_ae02_batch(
    episodes: Sequence[Mapping[str, Any]],
    *,
    vocab: Optional[AE02Vocabulary] = None,
    lexical_mode: str = "episode_local",
    include_targets: bool = True,
    device: Optional[torch.device | str] = None,
) -> Dict[str, Any]:
    """Collate episodes cleanly for all AE-02 semantic memory organs & functional-coord models."""
    if vocab is None:
        vocab = AE02Vocabulary()
    B = len(episodes)
    S_max = max([len(e.get("support_events") or []) for e in episodes] + [1])

    sup_tokens = torch.zeros((B, S_max, MAX_PROMPT_TOKENS), dtype=torch.long)
    sup_mask = torch.zeros((B, S_max, MAX_PROMPT_TOKENS), dtype=torch.long)
    sup_init_obs = torch.zeros((B, S_max, MAX_CONTAINERS), dtype=torch.long)
    sup_fin_obs = torch.zeros((B, S_max, MAX_CONTAINERS), dtype=torch.long)
    sup_fin_avail = torch.zeros((B, S_max), dtype=torch.float32)
    sup_auth_id = torch.zeros((B, S_max), dtype=torch.long)
    sup_valid = torch.zeros((B, S_max), dtype=torch.bool)
    sup_verb_idx = torch.full((B, S_max), -1, dtype=torch.long)
    sup_args = torch.full((B, S_max, 4), -1, dtype=torch.long)

    q_tokens = torch.zeros((B, MAX_PROMPT_TOKENS), dtype=torch.long)
    q_mask = torch.zeros((B, MAX_PROMPT_TOKENS), dtype=torch.long)
    q_init_obs = torch.zeros((B, MAX_CONTAINERS), dtype=torch.long)
    q_c_mask = torch.zeros((B, MAX_CONTAINERS), dtype=torch.float32)
    q_kind = torch.zeros((B,), dtype=torch.long)
    q_verb_idx = torch.full((B,), -1, dtype=torch.long)
    q_verb2_idx = torch.full((B,), -1, dtype=torch.long)
    q_args = torch.full((B, 4), -1, dtype=torch.long)
    q_args2 = torch.full((B, 4), -1, dtype=torch.long)
    q_n_clauses = torch.ones((B,), dtype=torch.long)
    q_rel_h = torch.zeros((B,), dtype=torch.long)
    q_rel_s = torch.zeros((B,), dtype=torch.long)
    q_has_rel_target = torch.zeros((B,), dtype=torch.float32)
    n_containers_t = torch.zeros((B,), dtype=torch.long)

    # Targets
    t_world = torch.zeros((B, MAX_CONTAINERS), dtype=torch.long)
    t_has_world = torch.zeros((B,), dtype=torch.float32)
    t_rel = torch.zeros((B,), dtype=torch.long)
    t_has_rel = torch.zeros((B,), dtype=torch.float32)
    t_abstain = torch.zeros((B,), dtype=torch.float32)
    t_identifiable = torch.zeros((B,), dtype=torch.float32)
    t_exp_worlds: List[List[List[int]]] = []
    # Source-map functional coordinates (derived ONLY from ground truth if include_targets=True for supervised training!)
    t_source_coords = torch.full((B, MAX_CONTAINERS), -1, dtype=torch.long)
    t_has_source_coords = torch.zeros((B,), dtype=torch.float32)

    for b, ep in enumerate(episodes):
        nc = int(ep["n_containers"])
        n_containers_t[b] = nc
        cmeta = ep.get("containers_meta") or []
        v_map, s_map = vocab.build_episode_lexical_maps(ep)

        for s_i, ev in enumerate(ep.get("support_events") or []):
            sup_valid[b, s_i] = True
            t_ids, t_m = vocab.encode_prompt_text(ev["prompt_text"], lexical_mode=lexical_mode, verb_map=v_map, surf_handles=s_map)
            sup_tokens[b, s_i] = torch.tensor(t_ids, dtype=torch.long)
            sup_mask[b, s_i] = torch.tensor(t_m, dtype=torch.long)
            iv, _ = _encode_obs(ev.get("initial_obs"), nc)
            sup_init_obs[b, s_i] = torch.tensor(iv, dtype=torch.long)
            auth_s = str(ev.get("source_authority", "LAWFUL_OBSERVED"))
            sup_auth_id[b, s_i] = AUTHORITY_TO_ID.get(auth_s, 2)
            fin_raw = ev.get("final_obs")
            if auth_s in ("LAWFUL_OBSERVED", "NOISY_OBS") and fin_raw is not None:
                fv, _ = _encode_obs(fin_raw, nc)
                sup_fin_obs[b, s_i] = torch.tensor(fv, dtype=torch.long)
                sup_fin_avail[b, s_i] = 1.0
            parsed_s = extract_observable_clause_structure(ev, containers_meta=cmeta, verb_map=v_map)
            sup_verb_idx[b, s_i] = parsed_s["primary_verb_idx"]
            sup_args[b, s_i] = torch.tensor(parsed_s["primary_args"], dtype=torch.long)

        q = ep["query"]
        qt, qm = vocab.encode_prompt_text(q["prompt_text"], lexical_mode=lexical_mode, verb_map=v_map, surf_handles=s_map)
        q_tokens[b] = torch.tensor(qt, dtype=torch.long)
        q_mask[b] = torch.tensor(qm, dtype=torch.long)
        qiv, qcm = _encode_obs(q.get("initial_obs"), nc)
        q_init_obs[b] = torch.tensor(qiv, dtype=torch.long)
        q_c_mask[b] = torch.tensor(qcm, dtype=torch.float32)
        qk_str = str(q.get("query_kind", "EXECUTION"))
        q_kind[b] = QUERY_KIND_TO_ID.get(qk_str, 0)
        parsed_q = extract_observable_clause_structure(q, containers_meta=cmeta, verb_map=v_map)
        q_verb_idx[b] = parsed_q["primary_verb_idx"]
        q_verb2_idx[b] = parsed_q["secondary_verb_idx"]
        q_args[b] = torch.tensor(parsed_q["primary_args"], dtype=torch.long)
        q_args2[b] = torch.tensor(parsed_q["secondary_args"], dtype=torch.long)
        q_n_clauses[b] = max(1, parsed_q["n_clauses"])
        tr = q.get("target_relation")
        if tr is not None:
            q_rel_h[b] = int(tr["handle"])
            q_rel_s[b] = int(tr["sym"])
            q_has_rel_target[b] = 1.0

        if include_targets:
            ev_only = ep["evaluator_only"]
            exps = ev_only.get("expected_world_states") or []
            t_exp_worlds.append([list(w[:nc]) for w in exps])
            if exps:
                t_has_world[b] = 1.0
                for ci in range(min(nc, MAX_CONTAINERS)):
                    t_world[b, ci] = int(exps[0][ci])
                # Compute oracle world-level source coordinate labels for unconditional identifiable cases
                # (ONLY for supervised loss when training models, never exposed to model inputs!)
                q_in_raw = q.get("initial_obs") or []
                if len(exps) == 1 and -1 not in q_in_raw and len(q_in_raw) == nc:
                    out0 = exps[0]
                    # Map output symbol back to unique matching input slot or Empty (0) if distinct
                    coords_ok = True
                    coords_b = []
                    for oj in out0:
                        if oj == 0:
                            coords_b.append(0)
                        else:
                            matches = [k + 1 for k, xi in enumerate(q_in_raw) if xi == oj]
                            if len(matches) == 1:
                                coords_b.append(matches[0])
                            else:
                                coords_ok = False
                                break
                    if coords_ok:
                        for ci, cv in enumerate(coords_b[:MAX_CONTAINERS]):
                            t_source_coords[b, ci] = cv
                        t_has_source_coords[b] = 1.0
            rel_lbl = ev_only.get("expected_relational_label")
            if rel_lbl is not None and rel_lbl in REL_LABEL_TO_ID:
                t_rel[b] = REL_LABEL_TO_ID[rel_lbl]
                t_has_rel[b] = 1.0
            ident = bool(ev_only.get("is_identifiable", True))
            t_identifiable[b] = 1.0 if ident else 0.0
            t_abstain[b] = 0.0 if ident else 1.0

    dev = torch.device(device) if device is not None else torch.device("cpu")
    out: Dict[str, Any] = {
        "support_tokens": sup_tokens.to(dev),
        "support_mask": sup_mask.to(dev),
        "support_initial_obs": sup_init_obs.to(dev),
        "support_final_obs": sup_fin_obs.to(dev),
        "support_final_avail": sup_fin_avail.to(dev),
        "support_authority_id": sup_auth_id.to(dev),
        "support_valid": sup_valid.to(dev),
        "support_verb_idx": sup_verb_idx.to(dev),
        "support_args": sup_args.to(dev),
        "query_tokens": q_tokens.to(dev),
        "query_mask": q_mask.to(dev),
        "query_initial_obs": q_init_obs.to(dev),
        "query_container_mask": q_c_mask.to(dev),
        "query_kind": q_kind.to(dev),
        "query_verb_idx": q_verb_idx.to(dev),
        "query_verb2_idx": q_verb2_idx.to(dev),
        "query_args": q_args.to(dev),
        "query_args2": q_args2.to(dev),
        "query_n_clauses": q_n_clauses.to(dev),
        "query_rel_handle": q_rel_h.to(dev),
        "query_rel_sym": q_rel_s.to(dev),
        "query_has_rel": q_has_rel_target.to(dev),
        "n_containers": n_containers_t.to(dev),
    }
    if include_targets:
        out.update({
            "target_world": t_world.to(dev),
            "target_has_world": t_has_world.to(dev),
            "target_rel": t_rel.to(dev),
            "target_has_rel": t_has_rel.to(dev),
            "target_abstain": t_abstain.to(dev),
            "target_identifiable": t_identifiable.to(dev),
            "target_expected_worlds": t_exp_worlds,
            "target_source_coords": t_source_coords.to(dev),
            "target_has_source_coords": t_has_source_coords.to(dev),
        })
    return out
