"""Unified typed tensor ABI for CLAUDIA-GF (Stage 2 repaired teaching environment B1-B4).

Design principles inherited from Claudia (data.py / core.py) & hardened:
- Per-batch random orthonormal entity-id vectors (D_ID=64, MAX_ENT=64): entity names/indices carry zero semantics.
- Strictly epistemic-separated tokens:
  * FACT with explicit polarity (PRESENT_POS, PRESENT_NEG)
  * SLOT with explicit completeness declaration (DECLARED_COMPLETE)
  * GATE (direct edge condition or 1..3-hop upstream REACHABLE/CONTAINS dependency)
  * POLICY (action cost + permission)
  * GOAL (optional goal atom)
- Zero target leakage: serialized model inputs contain ONLY public fields (tok, c_type, c_role, c_ent, q, n_ent).
- Exact entity-relabelling equivariance, token permutation invariance, candidate permutation equivariance, and batch/padding invariance.
"""
from __future__ import annotations

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

D_ID = 64
MAX_ENT = 64

STATUS = ["SATISFIED", "VIOLATED", "UNKNOWN", "NOT_APPLICABLE"]
STATUS_INDEX = {s: i for i, s in enumerate(STATUS)}
S_SAT, S_VIO, S_UNK, S_NA = 0, 1, 2, 3

FQ_STATUS = {"SATISFIED": 0, "VIOLATED": 1, "UNKNOWN": 2}
FQ_NAMES = ["SATISFIED", "VIOLATED", "UNKNOWN"]

LEGALITY_NAMES = ["CERTAIN_LEGAL", "CERTAIN_ILLEGAL", "UNRESOLVED"]
LEGALITY_INDEX = {s: i for i, s in enumerate(LEGALITY_NAMES)}

KINDS = ["FACT", "SLOT", "GATE", "POLICY", "GOAL"]
KIND_INDEX = {k: i for i, k in enumerate(KINDS)}

POLARITIES = ["NONE", "PRESENT_POS", "PRESENT_NEG", "DECLARED_COMPLETE"]
POLARITY_INDEX = {p: i for i, p in enumerate(POLARITIES)}
POL_NONE, POL_POS, POL_NEG, POL_SLOT = 0, 1, 2, 3

PREDS = [
    "STATE",
    "AT_LOC",
    "AT",
    "CONNECTED",
    "BLOCKED",
    "HOLDS",
    "CONTAINS",
    "REACHABLE",
    "CONTAINS_TRANS",
]
PRED_INDEX = {p: i for i, p in enumerate(PREDS)}

SLOT_SPECS = [
    "STATE",
    "AT_LOC",
    "PAIR_AT",
    "PAIR_CONNECTED",
    "PAIR_BLOCKED",
    "PAIR_HOLDS",
    "PAIR_CONTAINS",
    "OUT_AT",
    "OUT_CONNECTED",
    "OUT_BLOCKED",
    "OUT_HOLDS",
    "OUT_CONTAINS",
]
SLOT_LABEL_OFFSET = len(PREDS)
SLOT_LABEL = {s: SLOT_LABEL_OFFSET + i for i, s in enumerate(SLOT_SPECS)}
SLOT_LABEL_INV = {v: k for k, v in SLOT_LABEL.items()}

GATE_SPECS = ["GATE_EDGE", "GATE_UPSTREAM_REACH", "GATE_UPSTREAM_CONTAINS"]
GATE_LABEL_OFFSET = SLOT_LABEL_OFFSET + len(SLOT_SPECS)
GATE_LABEL = {g: GATE_LABEL_OFFSET + i for i, g in enumerate(GATE_SPECS)}
GATE_LABEL_INV = {v: k for k, v in GATE_LABEL.items()}

ACTION_TYPES = [
    "MOVE",
    "ROUTE",
    "TAKE",
    "TAKE_DEEP",
    "DROP",
    "TRANSFER",
    "OPEN",
    "CLOSE",
    "ACTIVATE",
    "DEACTIVATE",
    "INSPECT",
]
ACTION_INDEX = {a: i for i, a in enumerate(ACTION_TYPES)}
POLICY_LABEL_OFFSET = GATE_LABEL_OFFSET + len(GATE_SPECS)
POLICY_LABEL = {a: POLICY_LABEL_OFFSET + i for i, a in enumerate(ACTION_TYPES)}
POLICY_LABEL_INV = {v: k for k, v in POLICY_LABEL.items()}

N_LABELS = POLICY_LABEL_OFFSET + len(ACTION_TYPES)  # 9 + 12 + 3 + 11 = 35

ROLES = ["agent", "src", "dst", "at", "obj", "target", "source", "from", "to"]
ROLE_INDEX = {r: i for i, r in enumerate(ROLES)}

ACTION_ROLES = {
    "MOVE": ("agent", "src", "dst"),
    "ROUTE": ("agent", "src", "dst"),
    "TAKE": ("agent", "source", "obj", "at"),
    "TAKE_DEEP": ("agent", "source", "obj", "at"),
    "DROP": ("agent", "target", "obj", "at"),
    "TRANSFER": ("from", "to", "obj", "at"),
    "OPEN": ("agent", "target", "at"),
    "CLOSE": ("agent", "target", "at"),
    "ACTIVATE": ("agent", "target", "at"),
    "DEACTIVATE": ("agent", "target", "at"),
    "INSPECT": ("agent", "target"),
}

STATE_ATTRS = {
    "openness": ("open", "closed"),
    "activation": ("active", "inactive"),
}

AUX = {
    None: 0,
    ("openness", "open"): 1,
    ("openness", "closed"): 2,
    ("activation", "active"): 3,
    ("activation", "inactive"): 4,
    "slot-openness": 5,
    "slot-activation": 6,
}
AUX_INV = {v: k for k, v in AUX.items()}
N_AUX = len(AUX)

TOK_DIM = 9  # [kind, label, aux, polarity, ptr0, ptr1, ptr2, num0, num1]

# Clause templates for candidate actions
TEMPLATES = {
    "ACTIVATE:positive:AT:0": ("AT", "agent", "at"),
    "ACTIVATE:positive:AT:1": ("AT", "target", "at"),
    "ACTIVATE:positive:STATE:0": ("STATE", "target", "activation", "inactive"),
    "CLOSE:positive:AT:0": ("AT", "agent", "at"),
    "CLOSE:positive:AT:1": ("AT", "target", "at"),
    "CLOSE:positive:STATE:0": ("STATE", "target", "openness", "open"),
    "DEACTIVATE:positive:AT:0": ("AT", "agent", "at"),
    "DEACTIVATE:positive:AT:1": ("AT", "target", "at"),
    "DEACTIVATE:positive:STATE:0": ("STATE", "target", "activation", "active"),
    "DROP:positive:AT:0": ("AT", "agent", "at"),
    "DROP:positive:AT:1": ("AT", "target", "at"),
    "DROP:positive:HOLDS:0": ("HOLDS", "agent", "obj"),
    "DROP:positive:STATE:0": ("STATE", "target", "openness", "open"),
    "INSPECT:positive:AT_LOC:0": ("AT_LOC", "agent"),
    "INSPECT:positive:AT_LOC:1": ("AT_LOC", "target"),
    "MOVE:positive:AT:0": ("AT", "agent", "src"),
    "MOVE:positive:CONNECTED:0": ("CONNECTED", "src", "dst"),
    "MOVE:negative:BLOCKED:0": ("BLOCKED", "src", "dst"),
    "MOVE:positive:STATE:0": ("GATE", "src", "dst"),
    "OPEN:positive:AT:0": ("AT", "agent", "at"),
    "OPEN:positive:AT:1": ("AT", "target", "at"),
    "OPEN:positive:STATE:0": ("STATE", "target", "openness", "closed"),
    "ROUTE:positive:AT:0": ("AT", "agent", "src"),
    "ROUTE:positive:REACHABLE:0": ("REACHABLE", "src", "dst"),
    "TAKE:positive:AT:0": ("AT", "agent", "at"),
    "TAKE:positive:AT:1": ("AT", "source", "at"),
    "TAKE:positive:CONTAINS:0": ("CONTAINS", "source", "obj"),
    "TAKE:positive:STATE:0": ("STATE", "source", "openness", "open"),
    "TAKE_DEEP:positive:AT:0": ("AT", "agent", "at"),
    "TAKE_DEEP:positive:CONTAINS_TRANS:0": ("CONTAINS_TRANS", "source", "obj"),
    "TAKE_DEEP:positive:STATE:0": ("STATE", "source", "openness", "open"),
    "TRANSFER:positive:AT:0": ("AT", "from", "at"),
    "TRANSFER:positive:AT:1": ("AT", "to", "at"),
    "TRANSFER:positive:HOLDS:0": ("HOLDS", "from", "obj"),
}
CLAUSE_IDS = sorted(TEMPLATES)
CLAUSE_INDEX = {c: i for i, c in enumerate(CLAUSE_IDS)}
N_CLAUSE = len(CLAUSE_IDS)
CLAUSE_TYPE = np.array([ACTION_INDEX[c.split(":")[0]] for c in CLAUSE_IDS], dtype=np.int64)

# Disaggregated metadata vocabularies (for evaluation only, NEVER fed to model forward)
MODULES = ["B1_COMPLETENESS", "B2_ROLE_BINDING", "B3_DEPTH", "B4_REVISION"]
MODULE_INDEX = {m: i for i, m in enumerate(MODULES)}

B1_CELLS = [
    "NONE",
    "COMPLETE_PRESENT",
    "COMPLETE_ABSENT",
    "INCOMPLETE_PRESENT",
    "INCOMPLETE_ABSENT",
    "COMPLETE_NEGATED",
    "INCOMPLETE_NEGATED",
    "COMPLETE_CONFLICTING",
    "INCOMPLETE_CONFLICTING",
]
B1_CELL_INDEX = {c: i for i, c in enumerate(B1_CELLS)}

B2_SWAP_TYPES = [
    "NONE",
    "original",
    "in_domain",
    "undeclared_slot",
    "repeated_entity",
    "multi_rel_same_pair",
]
B2_SWAP_INDEX = {s: i for i, s in enumerate(B2_SWAP_TYPES)}

B4_EDIT_TYPES = ["NONE", "changed", "unaffected"]
B4_EDIT_INDEX = {e: i for i, e in enumerate(B4_EDIT_TYPES)}

B4_EDIT_CATEGORIES = ["NONE", "edit_fact", "edit_slot", "edit_gate", "edit_permission"]
B4_CAT_INDEX = {c: i for i, c in enumerate(B4_EDIT_CATEGORIES)}


def eidx(e) -> int:
    if isinstance(e, (int, np.integer)):
        return int(e)
    return int(str(e)[1:])


def encode_slot_tuple(slot):
    """Encode a canonical slot tuple into (slot_label, aux_key, ptrs)."""
    sk = slot[0]
    if sk == "STATE":
        return SLOT_LABEL["STATE"], f"slot-{slot[2]}", [eidx(slot[1])]
    if sk == "AT_LOC":
        return SLOT_LABEL["AT_LOC"], None, [eidx(slot[1])]
    if sk == "PAIR":
        pred, u, v = slot[1], slot[2], slot[3]
        return SLOT_LABEL[f"PAIR_{pred}"], None, [eidx(u), eidx(v)]
    if sk == "OUT":
        pred, u = slot[1], slot[2]
        return SLOT_LABEL[f"OUT_{pred}"], None, [eidx(u)]
    raise ValueError(f"Unknown slot spec: {slot}")


def decode_slot_tuple(label: int, aux_id: int, p0: int, p1: int):
    """Decode token slot fields back into canonical slot tuple."""
    spec = SLOT_LABEL_INV[int(label)]
    if spec == "STATE":
        aux = AUX_INV[int(aux_id)]
        attr = aux.split("-", 1)[1]
        return ("STATE", int(p0), attr)
    if spec == "AT_LOC":
        return ("AT_LOC", int(p0))
    if spec.startswith("PAIR_"):
        pred = spec[5:]
        return ("PAIR", pred, int(p0), int(p1))
    if spec.startswith("OUT_"):
        pred = spec[4:]
        return ("OUT", pred, int(p0))
    raise ValueError(f"Unknown slot label: {label}")


def tokenize_root(rec: dict) -> dict:
    """Convert one root record {'inp': ..., 'tgt': ..., 'meta': ...} to tensorizable numpy arrays.

    Zero target leakage: tok, c_type, c_role, c_ent, q, n_ent depend ONLY on rec['inp'].
    """
    inp = rec["inp"]
    tgt = rec["tgt"]
    meta = rec.get("meta", {})
    n_ent = int(inp["n_ent"])
    assert 1 <= n_ent <= MAX_ENT, f"n_ent={n_ent} out of range [1, {MAX_ENT}]"

    toks = []

    def add_tok(kind, label, aux, polarity, ptrs=(), num=(0.0, 0.0)):
        p = [int(x) for x in ptrs] + [-1] * (3 - len(ptrs))
        for x in p:
            assert -1 <= x < n_ent, f"pointer {x} out of range for n_ent={n_ent}"
        toks.append((
            KIND_INDEX[kind],
            int(label),
            AUX[aux],
            POLARITY_INDEX[polarity],
            p[0],
            p[1],
            p[2],
            float(num[0]),
            float(num[1]),
        ))

    for f in inp["observed_relations"]:
        pred = f["predicate"]
        args = f["args"]
        pol = f["polarity"]
        assert pol in ("PRESENT_POS", "PRESENT_NEG")
        if pred == "STATE":
            add_tok("FACT", PRED_INDEX["STATE"], (args[1], args[2]), pol, [eidx(args[0])])
        elif pred == "AT_LOC":
            add_tok("FACT", PRED_INDEX["AT_LOC"], None, pol, [eidx(args[0])])
        else:
            add_tok("FACT", PRED_INDEX[pred], None, pol, [eidx(args[0]), eidx(args[1])])

    for sl in inp["complete_slots"]:
        sl_label, sl_aux, sl_ptrs = encode_slot_tuple(sl)
        add_tok("SLOT", sl_label, sl_aux, "DECLARED_COMPLETE", sl_ptrs)

    for g in inp["gates"]:
        gk = g["kind"]
        ptrs = [eidx(x) for x in g["ptrs"]]
        aux_key = (g["cond_attr"], g["cond_val"])
        add_tok("GATE", GATE_LABEL[gk], aux_key, "NONE", ptrs)

    goal = inp.get("goal")
    if goal:
        pred = goal["predicate"]
        args = goal["args"]
        if pred == "STATE":
            add_tok("GOAL", PRED_INDEX["STATE"], (args[1], args[2]), "NONE", [eidx(args[0])])
        elif pred == "AT_LOC":
            add_tok("GOAL", PRED_INDEX["AT_LOC"], None, "NONE", [eidx(args[0])])
        else:
            add_tok("GOAL", PRED_INDEX[pred], None, "NONE", [eidx(args[0]), eidx(args[1])])

    pol_map = inp["policy"]
    for ty in ACTION_TYPES:
        cost = float(pol_map["action_costs"].get(ty, 1.0)) / 3.0
        perm = 1.0 if pol_map["permissions"].get(ty, True) else 0.0
        add_tok("POLICY", POLICY_LABEL[ty], None, "NONE", (), (cost, perm))

    tok = np.array(toks, dtype=np.float32) if toks else np.zeros((0, TOK_DIM), dtype=np.float32)

    # Public actions & queries (strictly from inp)
    actions = inp["actions"]
    fqs = inp["fact_queries"]
    C = len(actions)
    Q = len(fqs)

    c_type = np.zeros(C, dtype=np.int16)
    c_role = np.full((C, 4), -1, dtype=np.int16)
    c_ent = np.full((C, 4), -1, dtype=np.int16)
    for k, a in enumerate(actions):
        c_type[k] = ACTION_INDEX[a["type"]]
        role_order = sorted(a["args"].items(), key=lambda kv: ROLE_INDEX[kv[0]])
        assert len(role_order) <= 4
        for j, (rname, ent) in enumerate(role_order):
            ei = eidx(ent)
            assert 0 <= ei < n_ent
            c_role[k, j] = ROLE_INDEX[rname]
            c_ent[k, j] = ei

    q = np.full((Q, 5), -1, dtype=np.int16)
    for k, fq in enumerate(fqs):
        pred = fq["predicate"]
        args = fq["args"]
        if pred == "STATE":
            q[k] = (PRED_INDEX["STATE"], AUX[(args[1], args[2])], eidx(args[0]), -1, -1)
        elif pred == "AT_LOC":
            q[k] = (PRED_INDEX["AT_LOC"], 0, eidx(args[0]), -1, -1)
        else:
            q[k] = (PRED_INDEX[pred], 0, eidx(args[0]), eidx(args[1]), -1)

    # Targets & evaluation metadata (strictly from tgt & meta)
    cand_tgt_map = {c["id"]: c for c in tgt["candidates"]}
    fq_tgt_map = {t["id"]: t for t in tgt["fact_query_targets"]}

    y_clause = np.full((C, N_CLAUSE), -1, dtype=np.int8)
    y_perm = np.zeros(C, dtype=np.int8)
    y_c_conflict = np.zeros(C, dtype=np.int8)
    c_meta_list = []
    legality = []

    for k, a in enumerate(actions):
        ct = cand_tgt_map[a["id"]]
        y_clause[k, CLAUSE_TYPE == c_type[k]] = S_NA
        for cid, st in ct["clauses"]:
            y_clause[k, CLAUSE_INDEX[cid]] = STATUS_INDEX[st]
        y_perm[k] = 1 if ct["permission"] else 0
        y_c_conflict[k] = 1 if ct.get("conflict", False) else 0
        legality.append(ct["legality"])
        c_meta_list.append(ct.get("meta", {}))

    y_q = np.zeros(Q, dtype=np.int8)
    y_q_conflict = np.zeros(Q, dtype=np.int8)
    q_meta_list = []
    for k, fq in enumerate(fqs):
        qt = fq_tgt_map[fq["id"]]
        y_q[k] = FQ_STATUS[qt["status"]]
        y_q_conflict[k] = 1 if qt.get("conflict", False) else 0
        q_meta_list.append(qt.get("meta", {}))

    def _meta_array(meta_list, key, mapping, default_val):
        return np.array([mapping.get(m.get(key, default_val), mapping[default_val]) for m in meta_list], dtype=np.int16)

    def _depth_array(meta_list):
        return np.array([int(m.get("required_depth", 1)) for m in meta_list], dtype=np.int16)

    return {
        "tok": tok,
        "c_type": c_type,
        "c_role": c_role,
        "c_ent": c_ent,
        "q": q,
        "n_ent": n_ent,
        # Targets
        "y_clause": y_clause,
        "y_perm": y_perm,
        "y_c_conflict": y_c_conflict,
        "y_q": y_q,
        "y_q_conflict": y_q_conflict,
        "legality": legality,
        # Identifiers & disaggregated metadata
        "cand_ids": [a["id"] for a in actions],
        "query_ids": [fq["id"] for fq in fqs],
        "module": meta.get("module", "B1_COMPLETENESS"),
        "split": meta.get("split", "TRAIN"),
        "family": meta.get("family", ""),
        "root": meta.get("root", ""),
        "root_meta": meta,
        "c_meta": c_meta_list,
        "q_meta": q_meta_list,
        "c_module": _meta_array(c_meta_list, "module", MODULE_INDEX, meta.get("module", "B1_COMPLETENESS")),
        "c_depth": _depth_array(c_meta_list),
        "c_b1_cell": _meta_array(c_meta_list, "b1_cell", B1_CELL_INDEX, "NONE"),
        "c_b2_swap": _meta_array(c_meta_list, "b2_swap_type", B2_SWAP_INDEX, "NONE"),
        "c_b4_edit": _meta_array(c_meta_list, "b4_edit_type", B4_EDIT_INDEX, "NONE"),
        "q_module": _meta_array(q_meta_list, "module", MODULE_INDEX, meta.get("module", "B1_COMPLETENESS")),
        "q_depth": _depth_array(q_meta_list),
        "q_b1_cell": _meta_array(q_meta_list, "b1_cell", B1_CELL_INDEX, "NONE"),
        "q_b2_swap": _meta_array(q_meta_list, "b2_swap_type", B2_SWAP_INDEX, "NONE"),
        "q_b4_edit": _meta_array(q_meta_list, "b4_edit_type", B4_EDIT_INDEX, "NONE"),
    }


def make_ids(batch, generator=None, device=None):
    """Random orthonormal id vectors per root: [B, MAX_ENT, D_ID], rows scaled by sqrt(D_ID)."""
    B = batch["n_ent"].shape[0]
    device = device or batch["n_ent"].device
    g = torch.randn(B, D_ID, D_ID, generator=generator, device="cpu").to(device)
    q, _ = torch.linalg.qr(g)
    return q[:, :MAX_ENT, :] * (D_ID ** 0.5)


def _pad(arrs, fill, dtype, extra=()):
    n = max((len(a) for a in arrs), default=0)
    shape = (len(arrs), max(n, 1)) + tuple(extra)
    out = np.full(shape, fill, dtype)
    for b, a in enumerate(arrs):
        if len(a):
            out[b, : len(a)] = a
    return out


def collate(items, device="cpu", include_targets=True):
    """Collate list of tokenized roots into padded tensors.

    When include_targets=False, returns strictly public model inputs only.
    """
    tok = _pad([it["tok"] for it in items], -1.0, np.float32, (TOK_DIM,))
    mask_t = tok[..., 0] >= 0
    tok_pad = np.where(mask_t[..., None], tok, 0.0)
    q = _pad([it["q"] for it in items], -1, np.int16, (5,))
    b = {
        "tok_kind": tok_pad[..., 0].astype(np.int64),
        "tok_label": tok_pad[..., 1].astype(np.int64),
        "tok_aux": tok_pad[..., 2].astype(np.int64),
        "tok_polarity": tok_pad[..., 3].astype(np.int64),
        "tok_ptr": np.where(mask_t[..., None], tok[..., 4:7], -1).astype(np.int64),
        "tok_num": tok_pad[..., 7:9].astype(np.float32),
        "tok_mask": mask_t,
        "c_type": _pad([it["c_type"] for it in items], 0, np.int64),
        "c_role": _pad([it["c_role"] for it in items], -1, np.int64, (4,)),
        "c_ent": _pad([it["c_ent"] for it in items], -1, np.int64, (4,)),
        "q": q.astype(np.int64),
        "n_ent": np.array([it["n_ent"] for it in items], dtype=np.int64),
    }
    b["c_mask"] = np.zeros(b["c_type"].shape, dtype=bool)
    for k, it in enumerate(items):
        b["c_mask"][k, : len(it["c_type"])] = True
    b["q_mask"] = b["q"][..., 0] >= 0

    if include_targets:
        b.update({
            "y_clause": _pad([it["y_clause"] for it in items], -1, np.int64, (N_CLAUSE,)),
            "y_perm": _pad([it["y_perm"] for it in items], -1, np.int64),
            "y_c_conflict": _pad([it["y_c_conflict"] for it in items], -1, np.int64),
            "y_q": _pad([it["y_q"] for it in items], -1, np.int64),
            "y_q_conflict": _pad([it["y_q_conflict"] for it in items], -1, np.int64),
        })
    return {k: torch.from_numpy(v).to(device) for k, v in b.items()}


def compose_legality(status: torch.Tensor) -> torch.Tensor:
    """Deterministic Kleene composition: 0 CERTAIN_LEGAL, 1 CERTAIN_ILLEGAL, 2 UNRESOLVED."""
    vio = (status == S_VIO).any(-1)
    unk = (status == S_UNK).any(-1)
    return torch.where(
        vio,
        torch.ones_like(status[..., 0]),
        torch.where(unk, torch.full_like(status[..., 0], 2), torch.zeros_like(status[..., 0])),
    )


def gather_ent(proj: torch.Tensor, ptr: torch.Tensor) -> torch.Tensor:
    """proj [B, E, K, d], ptr [B, N, K] (-1 none) -> sum_k proj[b, ptr[b,n,k], k] : [B, N, d]."""
    K = ptr.shape[-1]
    out = 0
    for k in range(K):
        idx = ptr[..., k].clamp_min(0)
        v = torch.gather(proj[:, :, k, :], 1, idx[..., None].expand(-1, -1, proj.shape[-1]))
        out = out + v * (ptr[..., k] >= 0)[..., None]
    return out


class GFEmbedder(nn.Module):
    """Typed embedder with explicit polarity + orthonormal entity pointer projections."""

    def __init__(self, d: int):
        super().__init__()
        self.d = d
        self.kind = nn.Embedding(len(KINDS), d)
        self.label = nn.Embedding(N_LABELS, d)
        self.aux = nn.Embedding(N_AUX, d)
        self.polarity = nn.Embedding(len(POLARITIES), d)
        self.num = nn.Linear(2, d)
        self.tok_ptr = nn.Parameter(torch.randn(3, D_ID, d) * (D_ID ** -0.5))
        self.role_ptr = nn.Parameter(torch.randn(len(ROLES), D_ID, d) * (D_ID ** -0.5))
        self.ctype = nn.Embedding(len(ACTION_TYPES), d)
        self.qpred = nn.Embedding(len(PREDS), d)
        self.qaux = nn.Embedding(N_AUX, d)
        self.qptr = nn.Parameter(torch.randn(3, D_ID, d) * (D_ID ** -0.5))
        self.ent_in = nn.Linear(D_ID, d)

    def tokens(self, b, ids):
        proj = torch.einsum("bek,jkd->bejd", ids, self.tok_ptr)
        x = (
            self.kind(b["tok_kind"])
            + self.label(b["tok_label"])
            + self.aux(b["tok_aux"])
            + self.polarity(b["tok_polarity"])
            + self.num(b["tok_num"])
            + gather_ent(proj, b["tok_ptr"])
        )
        return x * b["tok_mask"][..., None]

    def candidates(self, b, ids):
        proj = torch.einsum("bek,rkd->berd", ids, self.role_ptr)
        role, ent = b["c_role"], b["c_ent"]
        B, C, J = role.shape
        E = ids.shape[1]
        flat_idx = ent.clamp_min(0) * len(ROLES) + role.clamp_min(0)
        flat = proj.reshape(B, E * len(ROLES), self.d)
        v = torch.gather(flat, 1, flat_idx.reshape(B, C * J)[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d)
        v = (v * (ent >= 0)[..., None]).sum(2)
        return (self.ctype(b["c_type"]) + v) * b["c_mask"][..., None]

    def queries(self, b, ids):
        proj = torch.einsum("bek,jkd->bejd", ids, self.qptr)
        q = b["q"]
        x = self.qpred(q[..., 0].clamp_min(0)) + self.qaux(q[..., 1].clamp_min(0)) + gather_ent(proj, q[..., 2:5])
        return x * b["q_mask"][..., None]

    def entities(self, ids, n_ent):
        E = ids.shape[1]
        mask = torch.arange(E, device=ids.device)[None] < n_ent[:, None]
        return self.ent_in(ids) * mask[..., None], mask


class GFHeads(nn.Module):
    def __init__(self, d: int):
        super().__init__()
        self.clause = nn.Linear(d, N_CLAUSE * 4)
        self.perm = nn.Linear(d, 2)
        self.fq = nn.Linear(d, 3)
        self.q_conflict = nn.Linear(d, 2)
        self.c_conflict = nn.Linear(d, 2)

    def forward(self, cand_rep: torch.Tensor, q_rep: torch.Tensor) -> dict:
        B, C, _ = cand_rep.shape
        return {
            "clause": self.clause(cand_rep).reshape(B, C, N_CLAUSE, 4),
            "perm": self.perm(cand_rep),
            "fq": self.fq(q_rep),
            "q_conflict": self.q_conflict(q_rep),
            "c_conflict": self.c_conflict(cand_rep),
        }


def gf_loss_fn(out: dict, b: dict, w_fq: float = 0.75, w_perm: float = 0.25, w_conf: float = 0.15, class_weight=None):
    """Per-root mean cross-entropy (never weighted by candidate/query multiplicity)."""
    yc = b["y_clause"]
    yp = b["y_perm"]
    yq = b["y_q"]
    yqc = b["y_q_conflict"]
    ycc = b["y_c_conflict"]

    lc = F.cross_entropy(out["clause"].reshape(-1, 4), yc.clamp_min(0).reshape(-1), reduction="none", weight=class_weight).reshape(yc.shape)
    mc = (yc >= 0).float()
    l_clause = (lc * mc).flatten(1).sum(1) / mc.flatten(1).sum(1).clamp_min(1.0)

    lq = F.cross_entropy(out["fq"].reshape(-1, 3), yq.clamp_min(0).reshape(-1), reduction="none").reshape(yq.shape)
    mq = (yq >= 0).float()
    l_fq = (lq * mq).sum(1) / mq.sum(1).clamp_min(1.0)

    lp = F.cross_entropy(out["perm"].reshape(-1, 2), yp.clamp_min(0).reshape(-1), reduction="none").reshape(yp.shape)
    mp = (yp >= 0).float()
    l_perm = (lp * mp).sum(1) / mp.sum(1).clamp_min(1.0)

    lqc = F.cross_entropy(out["q_conflict"].reshape(-1, 2), yqc.clamp_min(0).reshape(-1), reduction="none").reshape(yqc.shape)
    mqc = (yqc >= 0).float()
    l_qconf = (lqc * mqc).sum(1) / mqc.sum(1).clamp_min(1.0)

    lcc = F.cross_entropy(out["c_conflict"].reshape(-1, 2), ycc.clamp_min(0).reshape(-1), reduction="none").reshape(ycc.shape)
    mcc = (ycc >= 0).float()
    l_cconf = (lcc * mcc).sum(1) / mcc.sum(1).clamp_min(1.0)

    l_conf = 0.5 * (l_qconf + l_cconf)
    per_root = l_clause + w_fq * l_fq + w_perm * l_perm + w_conf * l_conf
    parts = {
        "clause": float(l_clause.mean().item()),
        "fq": float(l_fq.mean().item()),
        "perm": float(l_perm.mean().item()),
        "conf": float(l_conf.mean().item()),
    }
    return per_root.mean(), parts


def count_params(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters())
