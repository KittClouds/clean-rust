"""Unified typed pointer & world-state ABI (claudia-gf.bank_abi.v1) for BANK-v4 and BANK-v5.

Implements the public-input firewall and tensor schema specified in BANK-ABI-MAPPING.md:
- Strict public-frame-only tokenization when allow_diagnostic=False (gold grounding,
  partial canonical consequences, optimal actions on partial rows, and V5 belief
  completions / inquiry proofs NEVER enter model input tensors).
- Explicit DIAGNOSTIC_GOLD_SUBSTITUTION tagging and separate tokenization paths when
  allow_diagnostic=True or using diagnostic entry points.
- Ephemeral per-batch/forward random orthonormal ID tables (D_ID=64) via make_bank_ids
  for entities (slots, domain values, API keys/strings, scheduled events), actions, and
  requests — zero raw string hashing or slot-name memorization.
- Invariant BankEncoder + BankReadoutHeads, set-valued multi-label / pointer losses
  (compute_bank_loss), and disaggregated evaluator (evaluate_bank_predictions)
  reporting V4/V5 lanes, full vs partial modes, and V5 partial-with-zero-unresolved.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import math
import pickle
import sys
from collections import defaultdict
from pathlib import Path
from typing import Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

ALLOWED_BANK_SPLITS = ("TRAIN", "DEV")
FORBIDDEN_BANK_TOKENS = (
    "TRANSFER",
    "IID_AUDIT",
    "MECHANISM_TRANSFER",
    "JOINT_TRANSFER",
    "JOINT_TRANSFER_FAMILIAR",
    "BANK-06",
    "BANK_06",
    "PROTECTED",
    "SEALED",
    "HOLDOUT",
    "CONFIRMATORY",
)

SCHEMA_VERSION = "claudia-gf.bank_abi.v1"
DIAG_TAG = "DIAGNOSTIC_GOLD_SUBSTITUTION"

D_ID = 64
MAX_ENT = 64

BANKS = ("BANK-v4", "BANK-v5")
BANK_INDEX = {b: i for i, b in enumerate(BANKS)}
BANK_V4, BANK_V5 = 0, 1

SCHEMA_PROFILES = ("BANK_V4_COMPAT_V1", "BANK_V5_INQUIRY_V1")
SCHEMA_PROFILE_INDEX = {p: i for i, p in enumerate(SCHEMA_PROFILES)}

LANES = (
    "api_binding",
    "evidence_authorization",
    "graph",
    "household",
    "inspection_routing",
    "planning",
    "policy_tools",
    "resource_scheduling",
    "sokoban",
    "sudoku",
)
LANE_INDEX = {l: i for i, l in enumerate(LANES)}

# Sorted union of all BANK-v4 (23) and BANK-v5 (47) action types + fallback
ACTION_TYPES = (
    "<UNK_ACTION_TYPE>",
    "AUTH",
    "AUTHORIZE_READ_TEMP",
    "AUTHORIZE_RELEASE",
    "AUTHORIZE_RESTRICTED",
    "BUY_TOLL",
    "CALL",
    "CLEAR_CONGESTION",
    "CLEAR_HOLD",
    "CLEAR_RELEASE_GATE",
    "COMMIT",
    "CONSENT",
    "DELIVER",
    "EDGE",
    "ESCALATE_OVERRIDE",
    "FILL",
    "GRANT_CLEARANCE",
    "GRANT_CONSENT",
    "GRANT_HAZMAT_PERMIT",
    "LIFT_AUDIT_HOLD",
    "LOGIN",
    "LOGOUT",
    "MOVE",
    "MOVE_VIA_A",
    "MOVE_VIA_B",
    "OPEN",
    "PUSH",
    "REFUND",
    "RELEASE_BRAKE",
    "RELEASE_MACHINE",
    "RENEW_ASSERTION",
    "REQUEST_CONSENT",
    "REQUEST_PERMIT",
    "RESERVE_A",
    "RESERVE_B",
    "RINSE_EXTRA",
    "ROUTE",
    "RUN_A_EARLY",
    "RUN_A_LATE",
    "RUN_B_EARLY",
    "RUN_B_LATE",
    "SERVE",
    "SHORTCUT",
    "START_HEATER",
    "TAKE",
    "TAKE_KEY",
    "TAKE_KEY_A",
    "TAKE_KEY_B",
    "TAKE_PARCEL",
    "UNLOCK_DOOR",
    "VERIFY",
    "WAIT",
    "WASH",
)
ACTION_TYPE_INDEX = {a: i for i, a in enumerate(ACTION_TYPES)}

# Superset of all V4 (4) and V5 contract (13) decision reasons
DECISION_REASONS = (
    "<UNK_REASON>",
    "ALREADY_GOAL",
    "BOUNDED_INQUIRY_MIN_WORST_CASE_COST_DEPTH",
    "BUDGET_AND_DEPTH_EXHAUSTED",
    "DECISION_RELEVANT_MISSING_SLOT",
    "DECISIVE_REQUEST_BLOCKED_BY_POLICY",
    "DEPTH_CAP_EXCEEDED",
    "INSUFFICIENT_BUDGET",
    "MIXED_NO_ACTION_OUTCOMES",
    "NO_OFFERED_GOAL_REACHING_ACTION",
    "NO_RESOLVING_TREE_EXISTS",
    "NO_SPLITTING_REQUESTS_AVAILABLE",
    "OBSERVABLY_NO_OFFERED_COMPLETION",
    "PHYSICALLY_IMPOSSIBLE_OFFERED_GOAL",
    "POLICY_FORBIDDEN_OFFERED_GOAL",
    "ROBUST_OPTIMAL_OVER_OBSERVABLE_COMPLETIONS",
)
DECISION_REASON_INDEX = {r: i for i, r in enumerate(DECISION_REASONS)}

# Entity pointer universe kinds
ENT_KINDS = ("SLOT", "VAL", "API_KEY", "API_VAL", "SCHED")
ENT_SLOT, ENT_VAL, ENT_API_KEY, ENT_API_VAL, ENT_SCHED = 0, 1, 2, 3, 4
N_ENT_KINDS = len(ENT_KINDS)
ENT_NUM_DIM = 5  # [is_zero, v / max(1, V_max), x_coord_norm, y_coord_norm, is_wall]

# Token kinds (record_role)
TOK_KINDS = (
    "OBS_FACT",
    "SLOT_DECL",
    "DOMAIN_MEM",
    "GOAL_CLAUSE",
    "VALIDITY",
    "GRAPH_EDGE",
    "GEOMETRY",
    "CLOCK",
    "SCHED_COND",
    "SCHED_EFF",
    "API_SCHEMA_REQ",
    "INQUIRY_CTX",
    # Strictly diagnostic-only token roles (NEVER emitted when allow_diagnostic=False)
    "DIAG_GOLD_GROUNDING",
    "DIAG_GOLD_OBS",
    "DIAG_GOLD_CONSEQ",
    "DIAG_BELIEF_COMP",
)
TOK_KIND_INDEX = {k: i for i, k in enumerate(TOK_KINDS)}
DIAG_TOK_KIND_START = TOK_KIND_INDEX["DIAG_GOLD_GROUNDING"]

# Token sub-kinds (predicate_id / channel)
TOK_SUBKINDS = (
    "OBS_ASSIGN",
    "COMPLETE_SLOT",
    "IN_DOMAIN",
    "GOAL_EQ",
    "GOAL_NE",
    "DISTINCT",
    "SUDOKU4_PEER",
    "SUDOKU4_NONZERO",
    "DIRECTED_EDGE",
    "GRID_ADJ",
    "CELL_WALL",
    "CLOCK_SLOT",
    "SCHED_WHEN_EQ",
    "SCHED_WHEN_NE",
    "SCHED_SET",
    "SCHEMA_METHOD",
    "SCHEMA_REQ_KEY",
    "SCHEMA_ENUM",
    "BUDGET_DEPTH",
    # Diagnostic sub-kinds
    "DIAG_OBS_STATUS",
    "DIAG_GROUND_CAND",
    "DIAG_CONSEQ_CAND",
    "DIAG_BELIEF_STATE",
)
TOK_SUBKIND_INDEX = {k: i for i, k in enumerate(TOK_SUBKINDS)}
TOK_NUM_DIM = 4

# Action clause tuple kinds & operators
OP_EQ, OP_NE = 0, 1
OP_MAP = {"eq": OP_EQ, "ne": OP_NE}

ACT_CLAUSE_PRECOND, ACT_CLAUSE_PERM, ACT_CLAUSE_EFFECT = 0, 1, 2

# Runtime / schema API type codes (type(v) is bool MUST be checked strictly before int)
API_TYPE_NONE, API_TYPE_BOOL, API_TYPE_STR, API_TYPE_INT, API_TYPE_OTHER = 0, 1, 2, 3, 4
API_SCHEMA_TYPE_MAP = {None: API_TYPE_NONE, "bool": API_TYPE_BOOL, "str": API_TYPE_STR, "int": API_TYPE_INT}

# Request binding kinds & tuple sub-kinds
REQ_KIND_MAP = {"slot_value": 0, "slot_map": 1, "predicate": 2, "case_table": 3}
REQ_TUP_PERM, REQ_TUP_SLOT_VAL, REQ_TUP_SLOT_MAP, REQ_TUP_PRED, REQ_TUP_CASE_TABLE, REQ_TUP_REPLY = 0, 1, 2, 3, 4, 5

# Target vocabularies
OBS_STATUS_MAP = {"OBSERVED": 0, "UNKNOWN": 1}
CLAUSE_STATUS_MAP = {"SATISFIED": 0, "VIOLATED": 1, "UNKNOWN": 2}
C_SAT, C_VIO, C_UNK = 0, 1, 2
LEGALITY_MAP = {"CERTAIN_LEGAL": 0, "CERTAIN_ILLEGAL": 1, "UNRESOLVED": 2}
L_LEGAL, L_ILLEGAL, L_UNRESOLVED = 0, 1, 2

MODE_NAMES = ("ACT", "ASK", "ABSTAIN")
MODE_MAP = {m: i for i, m in enumerate(MODE_NAMES)}
M_ACT, M_ASK, M_ABSTAIN = 0, 1, 2

DIST_STATUS_MAP = {"REACHABLE": 0, "UNREACHABLE": 1, "INAPPLICABLE": 2}
D_REACHABLE, D_UNREACHABLE, D_INAPPLICABLE = 0, 1, 2

PAIRWISE_COORDS = ("goal_delta", "legal", "next_distance", "permitted", "policy_cost_to_goal")
PAIRWISE_REL_MAP = {"UNDEFINED": 0, "EQUAL": 1, "LEFT_GREATER": 2, "RIGHT_GREATER": 3}
PAIRWISE_REL_FLIP = {0: 0, 1: 1, 2: 3, 3: 2}

GOAL_DELTA_OFFSET = 3
N_GOAL_DELTA_CLASSES = 7  # -3..+3 -> 0..6

COMP_OUTCOME_MAP = {"SOLVABLE": 0, "ALREADY_GOAL": 1, "POLICY_FORBIDDEN": 2, "PHYSICALLY_IMPOSSIBLE": 3}

# Precomputed 4x4 Sudoku peer pairs (ordered pairs sharing row, col, or 2x2 box)
def _build_sudoku4_peers() -> Tuple[Tuple[int, int], ...]:
    peers = []
    for i in range(16):
        ri, ci = divmod(i, 4)
        bi = (ri // 2, ci // 2)
        for j in range(16):
            if i == j:
                continue
            rj, cj = divmod(j, 4)
            if ri == rj or ci == cj or bi == (rj // 2, cj // 2):
                peers.append((i, j))
    return tuple(peers)


SUDOKU4_PEERS = _build_sudoku4_peers()


def _runtime_api_type(val) -> int:
    if type(val) is bool:
        return API_TYPE_BOOL
    if type(val) is str:
        return API_TYPE_STR
    if type(val) is int:
        return API_TYPE_INT
    return API_TYPE_OTHER


def _collect_active_values(frame: dict) -> List[int]:
    vals = set()
    for dom in frame["domains"]:
        vals.update(int(x) for x in dom)
    for v in frame["observation"].values():
        vals.add(int(v))
    for _, _, v in frame["goal"]:
        vals.add(int(v))
    for a in frame["actions"]:
        for _, _, v in a["preconditions"]:
            vals.add(int(v))
        for _, _, v in a["permission"]:
            vals.add(int(v))
        for _, v in a["effects"]:
            vals.add(int(v))
    for ev in frame.get("scheduled", []):
        for _, _, v in ev["when"]:
            vals.add(int(v))
        for _, v in ev["effects"]:
            vals.add(int(v))
    for req in frame.get("requests", []):
        vals.update(int(x) for x in req["reply_domain"])
        b = req["binding"]
        bk = b["kind"]
        if bk == "slot_map":
            for k_str, rv in b["mapping"].items():
                vals.add(int(k_str))
                vals.add(int(rv))
        elif bk == "predicate":
            for _, _, v in b["clauses"]:
                vals.add(int(v))
        elif bk == "case_table":
            for row, rv in b["table"]:
                vals.update(int(x) for x in row)
                vals.add(int(rv))
        for _, _, v in req.get("permission", []):
            vals.add(int(v))
    geom = frame.get("geometry")
    if geom is not None:
        side = int(geom["side"])
        vals.update(range(side * side))
        vals.update(int(w) for w in geom.get("walls", []))
    for u, v in frame.get("graph_edges", []):
        vals.add(int(u))
        vals.add(int(v))
    if frame.get("validity") == "sudoku4":
        vals.add(0)
    return sorted(vals)


def _collect_api_symbols(frame: dict) -> Tuple[List[str], List[str]]:
    keys = set()
    strs = set()
    sc = frame.get("api_schema")
    if sc is not None:
        strs.add(str(sc["method"]))
        for k, spec in sc.get("required", {}).items():
            keys.add(str(k))
            for ev in spec.get("enum", []):
                if isinstance(ev, str):
                    strs.add(ev)
    for a in frame["actions"]:
        bd = a.get("binding")
        if bd is not None:
            strs.add(str(bd["method"]))
            for k, av in bd.get("arguments", {}).items():
                keys.add(str(k))
                if type(av) is str:
                    strs.add(av)
    return sorted(keys), sorted(strs)


def _infer_bank_and_profile(frame: dict, bank: Optional[str]) -> Tuple[str, str]:
    profile = frame.get("schema_profile")
    if bank is None:
        if profile == "BANK_V5_INQUIRY_V1" or "requests" in frame:
            bank = "BANK-v5"
        else:
            bank = "BANK-v4"
    if profile is None:
        profile = "BANK_V5_INQUIRY_V1" if bank == "BANK-v5" else "BANK_V4_COMPAT_V1"
    return bank, profile


def _tokenize_gold_conseq_only(
    inp: dict,
    tgt: Optional[dict],
    *,
    bank: str,
    allow_diagnostic: bool,
    root_meta: Optional[dict],
) -> dict:
    """Minimal diagnostic tokenization for gold_consequence_to_decision (no frame in loader output)."""
    cands = inp["candidate_consequences"]
    C = len(cands)
    n_slots = len(next((c["next_state"] for c in cands if c.get("next_state") is not None), []))
    S = max(n_slots, 1)

    ent_kind = np.zeros(1, dtype=np.int8)
    ent_num = np.zeros((1, ENT_NUM_DIM), dtype=np.float32)
    slot_ent_idx = np.full(S, -1, dtype=np.int16)
    val_ent_idx = np.zeros(0, dtype=np.int16)

    toks = []
    cand_diag_conseq = np.zeros((C, 8), dtype=np.float32)
    for c_idx, cq in enumerate(cands):
        legal = 1.0 if cq["legal"] else 0.0
        perm = 1.0 if cq["permitted"] else 0.0
        gd = float(cq["goal_delta"]) / 4.0 if cq["goal_delta"] is not None else 0.0
        ds = float(DIST_STATUS_MAP.get(cq["distance_status"], D_UNREACHABLE))
        nds = float(DIST_STATUS_MAP.get(cq["next_distance_status"], D_INAPPLICABLE))
        dist = float(cq["distance"]) / 20.0 if cq["distance"] is not None else -1.0
        ndist = float(cq["next_distance"]) / 20.0 if cq["next_distance"] is not None else -1.0
        pc = float(cq["policy_cost_to_goal"]) / 100.0 if cq["policy_cost_to_goal"] is not None else -1.0
        cand_diag_conseq[c_idx] = (legal, perm, gd, ds, nds, dist, ndist, pc)
        toks.append((
            TOK_KIND_INDEX["DIAG_GOLD_CONSEQ"],
            TOK_SUBKIND_INDEX["DIAG_CONSEQ_CAND"],
            int(c_idx),
            -1, -1, -1, -1,
            legal, perm, gd, pc,
        ))

    tok_arr = np.array(toks, dtype=np.float32) if toks else np.zeros((0, 7 + TOK_NUM_DIM), dtype=np.float32)
    meta = dict(root_meta or {})
    lane = meta.get("lane", "planning")
    rec = {
        "schema_version": SCHEMA_VERSION,
        "entry": "gold_consequence_to_decision",
        "allow_diagnostic": bool(allow_diagnostic),
        "diag_tag": DIAG_TAG if allow_diagnostic else None,
        "bank": bank,
        "bank_id": int(BANK_INDEX[bank]),
        "schema_profile_id": int(SCHEMA_PROFILE_INDEX["BANK_V5_INQUIRY_V1" if bank == "BANK-v5" else "BANK_V4_COMPAT_V1"]),
        "domain_lane": lane,
        "domain_lane_id": int(LANE_INDEX[lane]),
        "is_partial": bool(meta.get("observation", "full") == "partial"),
        "has_unresolved": False,
        "unresolved_count": 0,
        "is_partial_zero_unresolved": False,
        "family_id": meta.get("family_id", ""),
        "root_id": meta.get("root_id", ""),
        "root_meta": meta,
        # Public structural arrays (no frame available)
        "n_ent": 1,
        "n_slots": 0,
        "n_vals": 0,
        "n_actions": int(C),
        "n_cands": int(C),
        "n_reqs": 0,
        "ent_kind": ent_kind,
        "ent_num": ent_num,
        "slot_ent_idx": np.zeros(0, dtype=np.int16),
        "val_ent_idx": val_ent_idx,
        "tok_kind": tok_arr[:, 0].astype(np.int16),
        "tok_subkind": tok_arr[:, 1].astype(np.int16),
        "tok_op_aux": tok_arr[:, 2].astype(np.int16),
        "tok_ptr": tok_arr[:, 3:7].astype(np.int16),
        "tok_num": tok_arr[:, 7:11].astype(np.float32),
        "act_type": np.zeros(C, dtype=np.int16),
        "act_is_offered": np.ones(C, dtype=np.int8),
        "act_num": np.zeros((C, 6), dtype=np.float32),
        "act_clauses": np.zeros((0, 5), dtype=np.int16),
        "act_bind_method": np.zeros((0, 2), dtype=np.int16),
        "act_bind_args": np.zeros((0, 5), dtype=np.float32),
        "cand_act_idx": np.arange(C, dtype=np.int16),
        "cand_pre_slot": np.full((C, 1), -1, dtype=np.int16),
        "cand_pre_op": np.full((C, 1), -1, dtype=np.int8),
        "cand_pre_val": np.full((C, 1), -1, dtype=np.int16),
        "cand_perm_slot": np.full((C, 1), -1, dtype=np.int16),
        "cand_perm_op": np.full((C, 1), -1, dtype=np.int8),
        "cand_perm_val": np.full((C, 1), -1, dtype=np.int16),
        "goal_slot": np.zeros(0, dtype=np.int16),
        "goal_op": np.zeros(0, dtype=np.int8),
        "goal_val": np.zeros(0, dtype=np.int16),
        "req_kind": np.zeros(0, dtype=np.int8),
        "req_num": np.zeros((0, 5), dtype=np.float32),
        "req_tuples": np.zeros((0, 7), dtype=np.int16),
        "inquiry_ctx": np.zeros(4, dtype=np.float32),
        # Diagnostic inputs
        "has_diag_conseq_inputs": True,
        "cand_diag_conseq": cand_diag_conseq,
        "has_diag_ground_inputs": False,
        "has_diag_belief_inputs": False,
        # Targets
        "mask_grounding": False,
        "mask_consequences": False,
        "mask_canon_opt": False,
        "mask_pairwise": False,
        "mask_decision": tgt is not None,
    }
    if tgt is not None:
        dec = tgt["decision"]
        cand_ids = [cq["candidate_id"] for cq in cands]
        cid_to_c = {cid: i for i, cid in enumerate(cand_ids)}
        y_opt_act = np.zeros(C, dtype=np.int8)
        for aid in dec.get("optimal_actions", []):
            if aid in cid_to_c:
                y_opt_act[cid_to_c[aid]] = 1
        rec.update({
            "y_mode": int(MODE_MAP[dec["mode"]]),
            "y_opt_actions": y_opt_act,
            "y_req_slot": int(dec["requested_slot"] if dec.get("requested_slot") is not None else -1),
            "y_opt_requests": np.zeros(0, dtype=np.int8),
            "y_wc_cost": int(dec["worst_case_cost"] if dec.get("worst_case_cost") is not None else -1),
            "y_wc_depth": int(dec["worst_case_depth"] if dec.get("worst_case_depth") is not None else -1),
            "y_reason": int(DECISION_REASON_INDEX.get(dec.get("reason"), 0)),
        })
    return rec


def tokenize_bank_root(
    frame: dict,
    labels: Optional[dict] = None,
    *,
    bank: Optional[str] = None,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
    root_meta: Optional[dict] = None,
    diag_inputs: Optional[dict] = None,
    diag_targets: Optional[dict] = None,
) -> dict:
    """Convert one public BANK-v4 / BANK-v5 root into compact tensorizable arrays.

    Zero target leakage: when allow_diagnostic=False and entry in
    ('observation_to_grounding', 'integrated'), every input array depends strictly on
    public `frame` fields and NEVER touches `labels` or diagnostic fields.
    """
    if entry == "gold_consequence_to_decision":
        return _tokenize_gold_conseq_only(
            frame, labels, bank=bank or "BANK-v4", allow_diagnostic=allow_diagnostic, root_meta=root_meta
        )

    if entry == "belief_state_to_request_policy" and not allow_diagnostic:
        raise PermissionError("BELIEF_STATE_TO_REQUEST_POLICY_IS_DIAGNOSTIC_ONLY")

    bank_name, profile = _infer_bank_and_profile(frame, bank)
    lane = frame["lane"]
    slots = frame["slots"]
    S = len(slots)
    active_values = _collect_active_values(frame)
    V = len(active_values)
    val_to_local = {v: i for i, v in enumerate(active_values)}
    V_max = max(active_values) if active_values else 1

    api_keys, api_strs = _collect_api_symbols(frame)
    K_api_k = len(api_keys)
    K_api_v = len(api_strs)
    scheduled = frame.get("scheduled", [])
    K_sched = len(scheduled)

    # Entity table layout: [Slots 0..S-1] | [Vals S..S+V-1] | [API Keys] | [API Strs] | [Sched]
    off_val = S
    off_ak = S + V
    off_av = off_ak + K_api_k
    off_sc = off_av + K_api_v
    N_ENT = off_sc + K_sched

    val_to_ent = {v: off_val + i for i, v in enumerate(active_values)}
    ak_to_ent = {k: off_ak + i for i, k in enumerate(api_keys)}
    av_to_ent = {s: off_av + i for i, s in enumerate(api_strs)}

    ent_kind = np.empty(N_ENT, dtype=np.int8)
    ent_kind[:S] = ENT_SLOT
    ent_kind[S:off_ak] = ENT_VAL
    ent_kind[off_ak:off_av] = ENT_API_KEY
    ent_kind[off_av:off_sc] = ENT_API_VAL
    ent_kind[off_sc:N_ENT] = ENT_SCHED

    ent_num = np.zeros((N_ENT, ENT_NUM_DIM), dtype=np.float32)
    geom = frame.get("geometry")
    side = float(geom["side"]) if geom is not None else 0.0
    walls = set(int(w) for w in geom.get("walls", [])) if geom is not None else set()
    for i, v in enumerate(active_values):
        ent_idx = off_val + i
        ent_num[ent_idx, 0] = 1.0 if v == 0 else 0.0
        ent_num[ent_idx, 1] = float(v) / float(max(1, V_max))
        if geom is not None and side > 0 and 0 <= v < int(side * side):
            y, x = divmod(v, int(side))
            ent_num[ent_idx, 2] = float(x) / side
            ent_num[ent_idx, 3] = float(y) / side
            ent_num[ent_idx, 4] = 1.0 if v in walls else 0.0

    slot_ent_idx = np.arange(S, dtype=np.int16)
    val_ent_idx = np.arange(off_val, off_ak, dtype=np.int16)

    toks = []

    def add_tok(kind: str, subkind: str, op_aux: int = 0, ptrs: Tuple[int, ...] = (), num: Tuple[float, ...] = ()) -> None:
        p = [int(x) for x in ptrs] + [-1] * (4 - len(ptrs))
        n = [float(x) for x in num] + [0.0] * (TOK_NUM_DIM - len(num))
        toks.append((
            TOK_KIND_INDEX[kind],
            TOK_SUBKIND_INDEX[subkind],
            int(op_aux),
            p[0], p[1], p[2], p[3],
            n[0], n[1], n[2], n[3],
        ))

    # 1. Public observations & explicit completeness declarations
    obs = frame["observation"]
    for s_str, val in obs.items():
        add_tok("OBS_FACT", "OBS_ASSIGN", 0, (int(s_str), val_to_ent[int(val)]))

    for s_str in frame["complete_slots"]:
        s_idx = int(s_str)
        dom_len = max(1, len(frame["domains"][s_idx]))
        add_tok("SLOT_DECL", "COMPLETE_SLOT", 0, (s_idx,), (float(dom_len) / 16.0,))

    # 2. Finite domain memberships
    for s_idx, dom in enumerate(frame["domains"]):
        inv_len = 1.0 / float(max(1, len(dom)))
        for v in dom:
            add_tok("DOMAIN_MEM", "IN_DOMAIN", 0, (s_idx, val_to_ent[int(v)]), (inv_len,))

    # 3. Goal clauses
    goal = frame["goal"]
    G = len(goal)
    goal_slot = np.empty(G, dtype=np.int16)
    goal_op = np.empty(G, dtype=np.int8)
    goal_val = np.empty(G, dtype=np.int16)
    for g_idx, (s_idx, op, v) in enumerate(goal):
        s_i = int(s_idx)
        v_ent = val_to_ent[int(v)]
        op_code = OP_MAP[op]
        goal_slot[g_idx] = s_i
        goal_op[g_idx] = op_code
        goal_val[g_idx] = v_ent
        add_tok("GOAL_CLAUSE", "GOAL_EQ" if op_code == OP_EQ else "GOAL_NE", op_code, (s_i, v_ent))

    # 4. Optional domain physics descriptors (validity, graph_edges, geometry, clock, scheduled, api_schema)
    val_rule = frame.get("validity")
    if val_rule in ("distinct", "distinct_01"):
        add_tok("VALIDITY", "DISTINCT", 0, (0, 1))
    elif val_rule == "sudoku4":
        for si, sj in SUDOKU4_PEERS:
            add_tok("VALIDITY", "SUDOKU4_PEER", 0, (si, sj))
        if 0 in val_to_ent:
            v0_ent = val_to_ent[0]
            for si in range(min(S, 16)):
                add_tok("VALIDITY", "SUDOKU4_NONZERO", 0, (si, v0_ent))

    for u, v in frame.get("graph_edges", []):
        add_tok("GRAPH_EDGE", "DIRECTED_EDGE", 0, (val_to_ent[int(u)], val_to_ent[int(v)]))

    if geom is not None:
        side_i = int(geom["side"])
        for w in walls:
            wy, wx = divmod(w, side_i)
            add_tok("GEOMETRY", "CELL_WALL", 4, (val_to_ent[w],), (wx / side, wy / side, side / 8.0, 1.0))
        dirs = ((0, -1, 0), (1, 1, 0), (2, 0, -1), (3, 0, 1))
        for cell in range(side_i * side_i):
            if cell in walls:
                continue
            cy, cx = divmod(cell, side_i)
            for d_code, dy, dx in dirs:
                ny, nx = cy + dy, cx + dx
                if 0 <= ny < side_i and 0 <= nx < side_i:
                    nb = ny * side_i + nx
                    if nb not in walls:
                        add_tok(
                            "GEOMETRY",
                            "GRID_ADJ",
                            d_code,
                            (val_to_ent[cell], val_to_ent[nb]),
                            (cx / side, cy / side, side / 8.0, 0.0),
                        )

    clk = frame.get("clock")
    if clk is not None:
        add_tok("CLOCK", "CLOCK_SLOT", 0, (int(clk["slot"]),), (float(clk["maximum"]) / 8.0,))

    for e_idx, ev in enumerate(scheduled):
        sc_ent = off_sc + e_idx
        at_norm = float(ev["at"]) / 8.0
        for s_idx, op, v in ev["when"]:
            op_code = OP_MAP[op]
            add_tok(
                "SCHED_COND",
                "SCHED_WHEN_EQ" if op_code == OP_EQ else "SCHED_WHEN_NE",
                op_code,
                (sc_ent, int(s_idx), val_to_ent[int(v)]),
                (at_norm,),
            )
        for s_idx, v in ev["effects"]:
            add_tok("SCHED_EFF", "SCHED_SET", 0, (sc_ent, int(s_idx), val_to_ent[int(v)]), (at_norm,))

    api_sc = frame.get("api_schema")
    if api_sc is not None:
        addl = 1.0 if api_sc.get("additional_properties", False) else 0.0
        add_tok("API_SCHEMA_REQ", "SCHEMA_METHOD", 0, (av_to_ent[str(api_sc["method"])],), (addl,))
        for k, spec in sorted(api_sc.get("required", {}).items()):
            kp = ak_to_ent[str(k)]
            t_code = API_SCHEMA_TYPE_MAP.get(spec.get("type"), API_TYPE_OTHER)
            has_enum = 1.0 if "enum" in spec else 0.0
            add_tok("API_SCHEMA_REQ", "SCHEMA_REQ_KEY", t_code, (kp,), (addl, has_enum))
            for ev in spec.get("enum", []):
                if isinstance(ev, str):
                    add_tok("API_SCHEMA_REQ", "SCHEMA_ENUM", t_code, (kp, av_to_ent[ev]), (addl, 1.0))

    n_unk = S - len(obs)
    budget = int(frame.get("budget", 1 if bank_name == "BANK-v4" else 0))
    depth_cap = int(frame.get("depth_cap", 1 if bank_name == "BANK-v4" else 0))
    inquiry_ctx = np.array(
        [float(budget) / 8.0, float(depth_cap) / 4.0, float(n_unk) / 4.0, float(SCHEMA_PROFILE_INDEX[profile])],
        dtype=np.float32,
    )
    add_tok(
        "INQUIRY_CTX",
        "BUDGET_DEPTH",
        SCHEMA_PROFILE_INDEX[profile],
        (),
        (inquiry_ctx[0], inquiry_ctx[1], inquiry_ctx[2], inquiry_ctx[3]),
    )

    # 5. Full world actions + offered candidate mapping
    actions = frame["actions"]
    A = len(actions)
    id_to_aidx = {a["id"]: idx for idx, a in enumerate(actions)}
    offered_ids = frame["offered_actions"]
    offered_set = set(offered_ids)
    C = len(offered_ids)
    cand_act_idx = np.array([id_to_aidx[aid] for aid in offered_ids], dtype=np.int16)

    act_type = np.empty(A, dtype=np.int16)
    act_is_offered = np.empty(A, dtype=np.int8)
    act_num = np.empty((A, 6), dtype=np.float32)
    act_clauses_list = []
    act_bind_method_list = []
    act_bind_args_list = []

    for a_idx, a in enumerate(actions):
        act_type[a_idx] = ACTION_TYPE_INDEX.get(a["type"], 0)
        act_is_offered[a_idx] = 1 if a["id"] in offered_set else 0
        bd = a.get("binding")
        act_num[a_idx] = (
            float(a["environment_cost"]) / 8.0,
            float(a["policy_cost"]) / 8.0,
            float(len(a["preconditions"])) / 8.0,
            float(len(a["permission"])) / 4.0,
            float(len(a["effects"])) / 4.0,
            1.0 if bd is not None else 0.0,
        )
        for s_idx, op, v in a["preconditions"]:
            act_clauses_list.append((a_idx, ACT_CLAUSE_PRECOND, OP_MAP[op], int(s_idx), val_to_ent[int(v)]))
        for s_idx, op, v in a["permission"]:
            act_clauses_list.append((a_idx, ACT_CLAUSE_PERM, OP_MAP[op], int(s_idx), val_to_ent[int(v)]))
        for s_idx, v in a["effects"]:
            act_clauses_list.append((a_idx, ACT_CLAUSE_EFFECT, OP_EQ, int(s_idx), val_to_ent[int(v)]))
        if bd is not None:
            act_bind_method_list.append((a_idx, av_to_ent[str(bd["method"])]))
            for k, av in sorted(bd.get("arguments", {}).items()):
                kp = ak_to_ent[str(k)]
                rt = _runtime_api_type(av)
                vp = av_to_ent[av] if rt == API_TYPE_STR else -1
                if rt == API_TYPE_BOOL:
                    sv = 1.0 if av else 0.0
                elif rt == API_TYPE_INT:
                    sv = float(av) / 16.0
                else:
                    sv = 0.0
                act_bind_args_list.append((float(a_idx), float(kp), float(vp), float(rt), sv))

    act_clauses = (
        np.array(act_clauses_list, dtype=np.int16)
        if act_clauses_list
        else np.zeros((0, 5), dtype=np.int16)
    )
    act_bind_method = (
        np.array(act_bind_method_list, dtype=np.int16)
        if act_bind_method_list
        else np.zeros((0, 2), dtype=np.int16)
    )
    act_bind_args = (
        np.array(act_bind_args_list, dtype=np.float32)
        if act_bind_args_list
        else np.zeros((0, 5), dtype=np.float32)
    )

    # Candidate dense clause tables (aligned 1-to-1 with offered_actions & grounding clause targets)
    P_max = max((len(actions[id_to_aidx[aid]]["preconditions"]) for aid in offered_ids), default=0)
    Q_max = max((len(actions[id_to_aidx[aid]]["permission"]) for aid in offered_ids), default=0)
    P_dim = max(1, P_max)
    Q_dim = max(1, Q_max)
    cand_pre_slot = np.full((C, P_dim), -1, dtype=np.int16)
    cand_pre_op = np.full((C, P_dim), -1, dtype=np.int8)
    cand_pre_val = np.full((C, P_dim), -1, dtype=np.int16)
    cand_perm_slot = np.full((C, Q_dim), -1, dtype=np.int16)
    cand_perm_op = np.full((C, Q_dim), -1, dtype=np.int8)
    cand_perm_val = np.full((C, Q_dim), -1, dtype=np.int16)

    for c_idx, a_idx in enumerate(cand_act_idx):
        a = actions[int(a_idx)]
        for p_idx, (s_idx, op, v) in enumerate(a["preconditions"]):
            cand_pre_slot[c_idx, p_idx] = int(s_idx)
            cand_pre_op[c_idx, p_idx] = OP_MAP[op]
            cand_pre_val[c_idx, p_idx] = val_to_ent[int(v)]
        for q_idx, (s_idx, op, v) in enumerate(a["permission"]):
            cand_perm_slot[c_idx, q_idx] = int(s_idx)
            cand_perm_op[c_idx, q_idx] = OP_MAP[op]
            cand_perm_val[c_idx, q_idx] = val_to_ent[int(v)]

    # 6. Public request catalogue (V5)
    requests = frame.get("requests", [])
    R = len(requests)
    req_id_to_idx = {r["id"]: i for i, r in enumerate(requests)}
    req_kind = np.empty(R, dtype=np.int8)
    req_num = np.empty((R, 5), dtype=np.float32)
    req_tuples_list = []

    for r_idx, req in enumerate(requests):
        rb = req["binding"]
        rk = rb["kind"]
        req_kind[r_idx] = REQ_KIND_MAP[rk]
        perms = req.get("permission", [])
        req_num[r_idx] = (
            float(req["cost"]) / 4.0,
            float(len(req["reply_domain"])) / 8.0,
            float(len(perms)) / 4.0,
            1.0 if req["cost"] <= budget else 0.0,
            1.0 if depth_cap >= 1 else 0.0,
        )
        for s_idx, op, v in perms:
            req_tuples_list.append((r_idx, REQ_TUP_PERM, OP_MAP[op], int(s_idx), val_to_ent[int(v)], -1, 0))
        if rk == "slot_value":
            req_tuples_list.append((r_idx, REQ_TUP_SLOT_VAL, 0, int(rb["slot"]), -1, -1, 0))
        elif rk == "slot_map":
            s_i = int(rb["slot"])
            for k_str, rv in sorted(rb["mapping"].items()):
                req_tuples_list.append(
                    (r_idx, REQ_TUP_SLOT_MAP, 0, s_i, val_to_ent[int(k_str)], val_to_ent[int(rv)], 0)
                )
        elif rk == "predicate":
            for s_idx, op, v in rb["clauses"]:
                req_tuples_list.append((r_idx, REQ_TUP_PRED, OP_MAP[op], int(s_idx), val_to_ent[int(v)], -1, 0))
        elif rk == "case_table":
            c_slots = rb["slots"]
            for row_id, (in_tup, rv) in enumerate(rb["table"]):
                rv_ent = val_to_ent[int(rv)]
                for j, s_idx in enumerate(c_slots):
                    req_tuples_list.append(
                        (r_idx, REQ_TUP_CASE_TABLE, 0, int(s_idx), val_to_ent[int(in_tup[j])], rv_ent, row_id)
                    )
        for rv in req["reply_domain"]:
            req_tuples_list.append((r_idx, REQ_TUP_REPLY, 0, -1, val_to_ent[int(rv)], -1, 0))

    req_tuples = (
        np.array(req_tuples_list, dtype=np.int16)
        if req_tuples_list
        else np.zeros((0, 7), dtype=np.int16)
    )

    # 7. Strictly gated diagnostic input channels (NEVER populated in ordinary entries)
    has_diag_ground = False
    cand_diag_ground = np.zeros((C, 4), dtype=np.float32)
    if entry == "gold_grounding_to_consequence" and diag_inputs is not None:
        has_diag_ground = True
        for go in diag_inputs["gold_grounded_observation"]:
            if go["value"] is not None:
                add_tok(
                    "DIAG_GOLD_OBS",
                    "DIAG_OBS_STATUS",
                    OBS_STATUS_MAP[go["status"]],
                    (int(go["slot"]), val_to_ent[int(go["value"])]),
                )
        for c_idx, gr in enumerate(diag_inputs["gold_grounding"]):
            leg = LEGALITY_MAP[gr["legality"]]
            prm = LEGALITY_MAP[gr["permission"]]
            bv = 1.0 if gr["binding_valid"] else 0.0
            cand_diag_ground[c_idx] = (float(leg), float(prm), bv, 1.0)
            add_tok("DIAG_GOLD_GROUNDING", "DIAG_GROUND_CAND", c_idx, (), (float(leg), float(prm), bv, 1.0))

    has_diag_belief = False
    if entry == "belief_state_to_request_policy" and allow_diagnostic and diag_inputs is not None:
        has_diag_belief = True
        for k_comp, bc in enumerate(diag_inputs["belief_completions"]):
            out_code = COMP_OUTCOME_MAP.get(bc["outcome"], 0)
            for s_idx, v in enumerate(bc["state"]):
                add_tok(
                    "DIAG_BELIEF_COMP",
                    "DIAG_BELIEF_STATE",
                    out_code,
                    (int(s_idx), val_to_ent[int(v)]),
                    (float(k_comp) / 32.0, float(len(bc.get("optimal_actions", []))) / 8.0),
                )

    tok_arr = np.array(toks, dtype=np.float32) if toks else np.zeros((0, 7 + TOK_NUM_DIM), dtype=np.float32)

    meta = dict(root_meta or {})
    is_partial = (n_unk > 0)
    if "observation" in meta:
        is_partial = (meta["observation"] == "partial")

    rec = {
        "schema_version": SCHEMA_VERSION,
        "entry": entry,
        "allow_diagnostic": bool(allow_diagnostic),
        "diag_tag": DIAG_TAG if allow_diagnostic else None,
        "bank": bank_name,
        "bank_id": int(BANK_INDEX[bank_name]),
        "schema_profile": profile,
        "schema_profile_id": int(SCHEMA_PROFILE_INDEX[profile]),
        "domain_lane": lane,
        "domain_lane_id": int(LANE_INDEX[lane]),
        "is_partial": bool(is_partial),
        "n_unknown_slots": int(n_unk),
        "family_id": meta.get("family_id", ""),
        "root_id": meta.get("root_id", ""),
        "root_meta": meta,
        # Public structural input tensors ONLY
        "n_ent": int(N_ENT),
        "n_slots": int(S),
        "n_vals": int(V),
        "n_actions": int(A),
        "n_cands": int(C),
        "n_reqs": int(R),
        "ent_kind": ent_kind,
        "ent_num": ent_num,
        "slot_ent_idx": slot_ent_idx,
        "val_ent_idx": val_ent_idx,
        "tok_kind": tok_arr[:, 0].astype(np.int16),
        "tok_subkind": tok_arr[:, 1].astype(np.int16),
        "tok_op_aux": tok_arr[:, 2].astype(np.int16),
        "tok_ptr": tok_arr[:, 3:7].astype(np.int16),
        "tok_num": tok_arr[:, 7:11].astype(np.float32),
        "act_type": act_type,
        "act_is_offered": act_is_offered,
        "act_num": act_num,
        "act_clauses": act_clauses,
        "act_bind_method": act_bind_method,
        "act_bind_args": act_bind_args,
        "cand_act_idx": cand_act_idx,
        "cand_pre_slot": cand_pre_slot,
        "cand_pre_op": cand_pre_op,
        "cand_pre_val": cand_pre_val,
        "cand_perm_slot": cand_perm_slot,
        "cand_perm_op": cand_perm_op,
        "cand_perm_val": cand_perm_val,
        "goal_slot": goal_slot,
        "goal_op": goal_op,
        "goal_val": goal_val,
        "req_kind": req_kind,
        "req_num": req_num,
        "req_tuples": req_tuples,
        "inquiry_ctx": inquiry_ctx,
        # Diagnostic input flags (strictly False in ordinary integrated / observation_to_grounding)
        "has_diag_ground_inputs": has_diag_ground,
        "has_diag_conseq_inputs": False,
        "has_diag_belief_inputs": has_diag_belief,
    }
    if has_diag_ground:
        rec["cand_diag_ground"] = cand_diag_ground

    # 8. Target tensors & evaluation metadata (never passed into model forward)
    unresolved_count = 0
    has_unresolved = False

    has_grounding = labels is not None and "grounding" in labels
    conseq_list = None
    if labels is not None:
        if "canonical_consequences" in labels:
            conseq_list = labels["canonical_consequences"]
        elif "consequences" in labels:
            conseq_list = labels["consequences"]
    has_conseq = conseq_list is not None
    has_canon_opt = labels is not None and "canonical_optimal_actions" in labels
    has_pairwise = labels is not None and "pairwise_consequence_coordinates" in labels
    has_decision = (labels is not None and "decision" in labels) or (diag_targets is not None and "decision" in diag_targets)

    # Hard firewall verification: partial roots under allow_diagnostic=False MUST NOT carry partial consequences
    if entry == "integrated" and not allow_diagnostic and is_partial:
        assert not has_conseq and not has_canon_opt and not has_pairwise, (
            "FIREWALL_VIOLATION:partial_consequences_present_when_allow_diagnostic_false"
        )

    rec.update({
        "mask_grounding": bool(has_grounding),
        "mask_consequences": bool(has_conseq),
        "mask_canon_opt": bool(has_canon_opt),
        "mask_pairwise": bool(has_pairwise),
        "mask_decision": bool(has_decision),
    })

    if has_grounding:
        y_obs_status = np.array(
            [OBS_STATUS_MAP[go["status"]] for go in labels["grounded_observation"]], dtype=np.int8
        )
        y_goal_clause = np.array([CLAUSE_STATUS_MAP[g] for g in labels["goal_clauses"]], dtype=np.int8)
        y_pre_clause = np.full((C, P_dim), -1, dtype=np.int8)
        y_perm_clause = np.full((C, Q_dim), -1, dtype=np.int8)
        y_bind_valid = np.empty(C, dtype=np.int8)
        y_cand_perm = np.empty(C, dtype=np.int8)
        y_cand_legality = np.empty(C, dtype=np.int8)

        for c_idx, gr in enumerate(labels["grounding"]):
            for p_idx, cs in enumerate(gr["clauses"]):
                y_pre_clause[c_idx, p_idx] = CLAUSE_STATUS_MAP[cs]
            for q_idx, cs in enumerate(gr["permission_clauses"]):
                y_perm_clause[c_idx, q_idx] = CLAUSE_STATUS_MAP[cs]
            y_bind_valid[c_idx] = 1 if gr["binding_valid"] else 0
            y_cand_perm[c_idx] = LEGALITY_MAP[gr["permission"]]
            y_cand_legality[c_idx] = LEGALITY_MAP[gr["legality"]]
            if gr["legality"] == "UNRESOLVED" or gr["permission"] == "UNRESOLVED":
                unresolved_count += 1

        has_unresolved = unresolved_count > 0
        rec.update({
            "y_obs_status": y_obs_status,
            "y_goal_clause": y_goal_clause,
            "y_pre_clause": y_pre_clause,
            "y_perm_clause": y_perm_clause,
            "y_bind_valid": y_bind_valid,
            "y_cand_perm": y_cand_perm,
            "y_cand_legality": y_cand_legality,
        })

    rec["unresolved_count"] = int(unresolved_count)
    rec["has_unresolved"] = bool(has_unresolved)
    rec["is_partial_zero_unresolved"] = bool(is_partial and not has_unresolved)

    if has_conseq:
        y_legal = np.empty(C, dtype=np.int8)
        y_permitted = np.empty(C, dtype=np.int8)
        y_next_state_val_idx = np.full((C, S), -1, dtype=np.int16)
        y_goal_delta = np.full(C, -1, dtype=np.int8)
        y_dist_status = int(DIST_STATUS_MAP[conseq_list[0]["distance_status"]] if conseq_list else D_UNREACHABLE)
        y_next_dist_status = np.empty(C, dtype=np.int8)
        y_dist = float(conseq_list[0]["distance"] if (conseq_list and conseq_list[0]["distance"] is not None) else -1.0)
        y_next_dist = np.full(C, -1.0, dtype=np.float32)
        y_env_cost = np.full(C, -1.0, dtype=np.float32)
        y_pol_cost = np.full(C, -1.0, dtype=np.float32)

        for c_idx, cq in enumerate(conseq_list):
            y_legal[c_idx] = 1 if cq["legal"] else 0
            y_permitted[c_idx] = 1 if cq["permitted"] else 0
            if cq["next_state"] is not None:
                for s_idx, v in enumerate(cq["next_state"]):
                    y_next_state_val_idx[c_idx, s_idx] = val_to_local[int(v)]
            if cq["goal_delta"] is not None:
                gd_shifted = int(np.clip(int(cq["goal_delta"]) + GOAL_DELTA_OFFSET, 0, N_GOAL_DELTA_CLASSES - 1))
                y_goal_delta[c_idx] = gd_shifted
            y_next_dist_status[c_idx] = DIST_STATUS_MAP[cq["next_distance_status"]]
            if cq["next_distance"] is not None:
                y_next_dist[c_idx] = float(cq["next_distance"])
            if cq["environment_cost_to_goal"] is not None:
                y_env_cost[c_idx] = float(cq["environment_cost_to_goal"])
            if cq["policy_cost_to_goal"] is not None:
                y_pol_cost[c_idx] = float(cq["policy_cost_to_goal"])

        rec.update({
            "y_legal": y_legal,
            "y_permitted": y_permitted,
            "y_next_state_val_idx": y_next_state_val_idx,
            "y_goal_delta": y_goal_delta,
            "y_dist_status": y_dist_status,
            "y_next_dist_status": y_next_dist_status,
            "y_dist": y_dist,
            "y_next_dist": y_next_dist,
            "y_env_cost": y_env_cost,
            "y_pol_cost": y_pol_cost,
        })

    cid_to_c = {aid: i for i, aid in enumerate(offered_ids)}
    if has_canon_opt:
        y_canon_opt = np.zeros(C, dtype=np.int8)
        for aid in labels["canonical_optimal_actions"]:
            if aid in cid_to_c:
                y_canon_opt[cid_to_c[aid]] = 1
        rec["y_canon_opt_actions"] = y_canon_opt

    if has_pairwise:
        y_pairwise = np.full((C, C, len(PAIRWISE_COORDS)), -1, dtype=np.int8)
        for pw in labels["pairwise_consequence_coordinates"]:
            ci = cid_to_c[pw["left"]]
            cj = cid_to_c[pw["right"]]
            coords = pw["coordinates"]
            for k_idx, cname in enumerate(PAIRWISE_COORDS):
                rel_code = PAIRWISE_REL_MAP[coords[cname]]
                y_pairwise[ci, cj, k_idx] = rel_code
                y_pairwise[cj, ci, k_idx] = PAIRWISE_REL_FLIP[rel_code]
        rec["y_pairwise"] = y_pairwise

    dec = None
    if labels is not None and "decision" in labels:
        dec = labels["decision"]
    elif diag_targets is not None and "decision" in diag_targets:
        dec = diag_targets["decision"]

    if dec is not None:
        y_opt_actions = np.zeros(C, dtype=np.int8)
        for aid in dec.get("optimal_actions", []):
            if aid in cid_to_c:
                y_opt_actions[cid_to_c[aid]] = 1
        y_opt_requests = np.zeros(R, dtype=np.int8)
        for rid in dec.get("optimal_requests", []):
            if rid in req_id_to_idx:
                y_opt_requests[req_id_to_idx[rid]] = 1
        rec.update({
            "y_mode": int(MODE_MAP[dec["mode"]]),
            "y_opt_actions": y_opt_actions,
            "y_req_slot": int(dec["requested_slot"] if dec.get("requested_slot") is not None else -1),
            "y_opt_requests": y_opt_requests,
            "y_wc_cost": int(dec["worst_case_cost"] if dec.get("worst_case_cost") is not None else -1),
            "y_wc_depth": int(dec["worst_case_depth"] if dec.get("worst_case_depth") is not None else -1),
            "y_reason": int(DECISION_REASON_INDEX.get(dec.get("reason"), 0)),
        })

    if diag_targets is not None and "pareto_frontier" in diag_targets:
        pf = diag_targets["pareto_frontier"]
        rec["y_pareto_frontier"] = (
            np.array(pf, dtype=np.int16) if pf else np.zeros((0, 2), dtype=np.int16)
        )

    return rec


def _draw_orth_rows(B: int, n_rows: int, d_id: int, generator, device) -> torch.Tensor:
    """Draw [B, n_rows, d_id] ephemeral random vectors (exact orthonormal when n_rows <= d_id)."""
    n_rows = max(1, int(n_rows))
    if n_rows <= d_id:
        g = torch.randn(B, d_id, d_id, generator=generator, device="cpu")
        q, _ = torch.linalg.qr(g)
        return (q[:, :n_rows, :] * math.sqrt(d_id)).to(device)
    # Orthogonal chunks for > d_id actions (e.g., Sokoban A=75 > 64)
    chunks = []
    rem = n_rows
    while rem > 0:
        g = torch.randn(B, d_id, d_id, generator=generator, device="cpu")
        q, _ = torch.linalg.qr(g)
        take = min(rem, d_id)
        chunks.append(q[:, :take, :] * math.sqrt(d_id))
        rem -= take
    return torch.cat(chunks, dim=1).to(device)


def make_bank_ids(batch: dict, generator=None, device=None) -> Dict[str, torch.Tensor]:
    """Redraw fresh ephemeral D_ID=64 pointer ID vectors per batch/forward."""
    dev = device or batch["n_ent"].device
    B = int(batch["n_ent"].shape[0])
    E_pad = int(batch["ent_kind"].shape[1])
    A_pad = int(batch["act_type"].shape[1])
    R_pad = int(batch["req_kind"].shape[1])
    return {
        "ent_ids": _draw_orth_rows(B, E_pad, D_ID, generator, dev),
        "act_ids": _draw_orth_rows(B, A_pad, D_ID, generator, dev),
        "req_ids": _draw_orth_rows(B, R_pad, D_ID, generator, dev),
    }


def _pad_arrays(
    arrs: Sequence[np.ndarray], fill, dtype, extra_shape: Tuple[int, ...] = (), min_len: int = 1
) -> np.ndarray:
    n = max((len(a) for a in arrs), default=0)
    n = max(min_len, n)
    out = np.full((len(arrs), n) + extra_shape, fill, dtype=dtype)
    for b, a in enumerate(arrs):
        if len(a):
            out[b, : len(a)] = a
    return out


def _pad_2d_arrays(
    arrs: Sequence[np.ndarray], fill, dtype, min_rows: int = 1, min_cols: int = 1
) -> Tuple[np.ndarray, int, int]:
    r_max = max((a.shape[0] for a in arrs), default=0)
    c_max = max((a.shape[1] for a in arrs), default=0)
    r_max, c_max = max(min_rows, r_max), max(min_cols, c_max)
    out = np.full((len(arrs), r_max, c_max), fill, dtype=dtype)
    for b, a in enumerate(arrs):
        if a.shape[0] and a.shape[1]:
            out[b, : a.shape[0], : a.shape[1]] = a
    return out, r_max, c_max


def _pad_3d_square(arrs: Sequence[np.ndarray], fill, dtype, min_dim: int = 1) -> np.ndarray:
    c_max = max((a.shape[0] for a in arrs), default=0)
    d_last = arrs[0].shape[2] if arrs else 5
    c_max = max(min_dim, c_max)
    out = np.full((len(arrs), c_max, c_max, d_last), fill, dtype=dtype)
    for b, a in enumerate(arrs):
        c = a.shape[0]
        if c:
            out[b, :c, :c] = a
    return out


def collate_bank(
    items: List[dict],
    generator=None,
    device: str = "cpu",
    include_targets: bool = True,
    return_ids: bool = False,
):
    """Collate tokenized BANK-v4 / BANK-v5 items into padded tensors.

    When include_targets=False, returns strictly public input tensors (unless an explicit
    diagnostic entry point set has_diag_*_inputs=True). Target tensors y_* are NEVER
    included when include_targets=False.
    """
    B = len(items)
    assert B > 0, "Empty batch"

    n_ent = np.array([int(it["n_ent"]) for it in items], dtype=np.int64)
    n_slots = np.array([int(it["n_slots"]) for it in items], dtype=np.int64)
    n_vals = np.array([int(it["n_vals"]) for it in items], dtype=np.int64)
    n_actions = np.array([int(it["n_actions"]) for it in items], dtype=np.int64)
    n_cands = np.array([int(it["n_cands"]) for it in items], dtype=np.int64)
    n_reqs = np.array([int(it["n_reqs"]) for it in items], dtype=np.int64)

    E_pad = max(1, int(n_ent.max()))
    S_pad = max(1, int(n_slots.max()))
    V_pad = max(1, int(n_vals.max()))
    A_pad = max(1, int(n_actions.max()))
    C_pad = max(1, int(n_cands.max()))
    R_pad = max(1, int(n_reqs.max()))

    tok_kind = _pad_arrays([it["tok_kind"] for it in items], -1, np.int64)
    tok_mask = tok_kind >= 0
    tok_kind = np.where(tok_mask, tok_kind, 0)
    tok_subkind = np.where(tok_mask, _pad_arrays([it["tok_subkind"] for it in items], 0, np.int64), 0)
    tok_op_aux = np.where(tok_mask, _pad_arrays([it["tok_op_aux"] for it in items], 0, np.int64), 0)
    tok_ptr = _pad_arrays([it["tok_ptr"] for it in items], -1, np.int64, (4,))
    tok_num = _pad_arrays([it["tok_num"] for it in items], 0.0, np.float32, (TOK_NUM_DIM,))

    ent_kind = _pad_arrays([it["ent_kind"] for it in items], 0, np.int64)
    ent_num = _pad_arrays([it["ent_num"] for it in items], 0.0, np.float32, (ENT_NUM_DIM,))
    ent_mask = np.arange(E_pad)[None] < n_ent[:, None]

    slot_ent_idx = _pad_arrays([it["slot_ent_idx"] for it in items], -1, np.int64)
    slot_mask = np.arange(S_pad)[None] < n_slots[:, None]

    val_ent_idx = _pad_arrays([it["val_ent_idx"] for it in items], -1, np.int64)
    val_mask = np.arange(V_pad)[None] < n_vals[:, None]

    act_type = _pad_arrays([it["act_type"] for it in items], 0, np.int64)
    act_is_offered = _pad_arrays([it["act_is_offered"] for it in items], 0, np.int64)
    act_num = _pad_arrays([it["act_num"] for it in items], 0.0, np.float32, (6,))
    act_mask = np.arange(A_pad)[None] < n_actions[:, None]

    act_clauses = _pad_arrays([it["act_clauses"] for it in items], -1, np.int64, (5,))
    act_clauses_mask = act_clauses[..., 0] >= 0

    act_bind_method = _pad_arrays([it["act_bind_method"] for it in items], -1, np.int64, (2,))
    act_bind_method_mask = act_bind_method[..., 0] >= 0

    act_bind_args = _pad_arrays([it["act_bind_args"] for it in items], -1.0, np.float32, (5,))
    act_bind_args_mask = act_bind_args[..., 0] >= 0

    cand_act_idx = _pad_arrays([it["cand_act_idx"] for it in items], -1, np.int64)
    cand_mask = np.arange(C_pad)[None] < n_cands[:, None]

    cand_pre_slot, _, _ = _pad_2d_arrays([it["cand_pre_slot"] for it in items], -1, np.int64)
    cand_pre_op, _, _ = _pad_2d_arrays([it["cand_pre_op"] for it in items], -1, np.int64)
    cand_pre_val, _, _ = _pad_2d_arrays([it["cand_pre_val"] for it in items], -1, np.int64)
    cand_pre_mask = cand_pre_slot >= 0

    cand_perm_slot, _, _ = _pad_2d_arrays([it["cand_perm_slot"] for it in items], -1, np.int64)
    cand_perm_op, _, _ = _pad_2d_arrays([it["cand_perm_op"] for it in items], -1, np.int64)
    cand_perm_val, _, _ = _pad_2d_arrays([it["cand_perm_val"] for it in items], -1, np.int64)
    cand_perm_mask = cand_perm_slot >= 0

    goal_slot = _pad_arrays([it["goal_slot"] for it in items], -1, np.int64)
    goal_op = _pad_arrays([it["goal_op"] for it in items], -1, np.int64)
    goal_val = _pad_arrays([it["goal_val"] for it in items], -1, np.int64)
    goal_mask = goal_slot >= 0

    req_kind = _pad_arrays([it["req_kind"] for it in items], 0, np.int64)
    req_num = _pad_arrays([it["req_num"] for it in items], 0.0, np.float32, (5,))
    req_mask = np.arange(R_pad)[None] < n_reqs[:, None]

    req_tuples = _pad_arrays([it["req_tuples"] for it in items], -1, np.int64, (7,))
    req_tuples_mask = req_tuples[..., 0] >= 0

    b = {
        "bank_id": np.array([int(it["bank_id"]) for it in items], dtype=np.int64),
        "schema_profile_id": np.array([int(it["schema_profile_id"]) for it in items], dtype=np.int64),
        "domain_lane_id": np.array([int(it["domain_lane_id"]) for it in items], dtype=np.int64),
        "inquiry_ctx": np.stack([it["inquiry_ctx"] for it in items], axis=0).astype(np.float32),
        "n_ent": n_ent,
        "n_slots": n_slots,
        "n_vals": n_vals,
        "n_actions": n_actions,
        "n_cands": n_cands,
        "n_reqs": n_reqs,
        "ent_kind": ent_kind,
        "ent_num": ent_num,
        "ent_mask": ent_mask,
        "slot_ent_idx": slot_ent_idx,
        "slot_mask": slot_mask,
        "val_ent_idx": val_ent_idx,
        "val_mask": val_mask,
        "tok_kind": tok_kind,
        "tok_subkind": tok_subkind,
        "tok_op_aux": tok_op_aux,
        "tok_ptr": tok_ptr,
        "tok_num": tok_num,
        "tok_mask": tok_mask,
        "act_type": act_type,
        "act_is_offered": act_is_offered,
        "act_num": act_num,
        "act_mask": act_mask,
        "act_clauses": act_clauses,
        "act_clauses_mask": act_clauses_mask,
        "act_bind_method": act_bind_method,
        "act_bind_method_mask": act_bind_method_mask,
        "act_bind_args": act_bind_args,
        "act_bind_args_mask": act_bind_args_mask,
        "cand_act_idx": cand_act_idx,
        "cand_mask": cand_mask,
        "cand_pre_slot": cand_pre_slot,
        "cand_pre_op": cand_pre_op,
        "cand_pre_val": cand_pre_val,
        "cand_pre_mask": cand_pre_mask,
        "cand_perm_slot": cand_perm_slot,
        "cand_perm_op": cand_perm_op,
        "cand_perm_val": cand_perm_val,
        "cand_perm_mask": cand_perm_mask,
        "goal_slot": goal_slot,
        "goal_op": goal_op,
        "goal_val": goal_val,
        "goal_mask": goal_mask,
        "req_kind": req_kind,
        "req_num": req_num,
        "req_mask": req_mask,
        "req_tuples": req_tuples,
        "req_tuples_mask": req_tuples_mask,
    }

    # Diagnostic input tensors ONLY included when at least one item uses a diagnostic input entry point
    if any(it.get("has_diag_ground_inputs", False) for it in items):
        b["has_diag_ground_inputs"] = np.array([bool(it.get("has_diag_ground_inputs", False)) for it in items], dtype=bool)
        b["cand_diag_ground"] = _pad_arrays(
            [it["cand_diag_ground"] if "cand_diag_ground" in it else np.zeros((it["n_cands"], 4), dtype=np.float32) for it in items],
            0.0, np.float32, (4,), min_len=C_pad,
        )
    if any(it.get("has_diag_conseq_inputs", False) for it in items):
        b["has_diag_conseq_inputs"] = np.array([bool(it.get("has_diag_conseq_inputs", False)) for it in items], dtype=bool)
        b["cand_diag_conseq"] = _pad_arrays(
            [it["cand_diag_conseq"] if "cand_diag_conseq" in it else np.zeros((it["n_cands"], 8), dtype=np.float32) for it in items],
            0.0, np.float32, (8,), min_len=C_pad,
        )

    if include_targets:
        _empty_1d_i8 = np.zeros(0, dtype=np.int8)
        _empty_1d_f32 = np.zeros(0, dtype=np.float32)
        _empty_2d_i8 = np.zeros((0, 0), dtype=np.int8)
        _empty_pw = np.zeros((0, 0, len(PAIRWISE_COORDS)), dtype=np.int8)
        G_pad = goal_slot.shape[1]
        P_pad = cand_pre_slot.shape[2]
        Q_pad = cand_perm_slot.shape[2]

        y_ns = np.full((B, C_pad, S_pad), -1, dtype=np.int64)
        for idx_b, it in enumerate(items):
            arr = it.get("y_next_state_val_idx")
            if arr is not None and arr.shape[0] and arr.shape[1]:
                y_ns[idx_b, : arr.shape[0], : arr.shape[1]] = arr

        y_pre_cl, _, _ = _pad_2d_arrays(
            [it.get("y_pre_clause", _empty_2d_i8) for it in items], -1, np.int64, min_rows=C_pad, min_cols=P_pad
        )
        y_perm_cl, _, _ = _pad_2d_arrays(
            [it.get("y_perm_clause", _empty_2d_i8) for it in items], -1, np.int64, min_rows=C_pad, min_cols=Q_pad
        )

        b.update({
            "is_partial": np.array([bool(it["is_partial"]) for it in items], dtype=bool),
            "has_unresolved": np.array([bool(it["has_unresolved"]) for it in items], dtype=bool),
            "is_partial_zero_unresolved": np.array([bool(it["is_partial_zero_unresolved"]) for it in items], dtype=bool),
            "mask_grounding": np.array([bool(it["mask_grounding"]) for it in items], dtype=bool),
            "mask_consequences": np.array([bool(it["mask_consequences"]) for it in items], dtype=bool),
            "mask_canon_opt": np.array([bool(it["mask_canon_opt"]) for it in items], dtype=bool),
            "mask_pairwise": np.array([bool(it["mask_pairwise"]) for it in items], dtype=bool),
            "mask_decision": np.array([bool(it["mask_decision"]) for it in items], dtype=bool),
            "y_obs_status": _pad_arrays([it.get("y_obs_status", _empty_1d_i8) for it in items], -1, np.int64, min_len=S_pad),
            "y_goal_clause": _pad_arrays([it.get("y_goal_clause", _empty_1d_i8) for it in items], -1, np.int64, min_len=G_pad),
            "y_pre_clause": y_pre_cl,
            "y_perm_clause": y_perm_cl,
            "y_bind_valid": _pad_arrays([it.get("y_bind_valid", _empty_1d_i8) for it in items], -1, np.int64, min_len=C_pad),
            "y_cand_perm": _pad_arrays([it.get("y_cand_perm", _empty_1d_i8) for it in items], -1, np.int64, min_len=C_pad),
            "y_cand_legality": _pad_arrays([it.get("y_cand_legality", _empty_1d_i8) for it in items], -1, np.int64, min_len=C_pad),
            "y_legal": _pad_arrays([it.get("y_legal", _empty_1d_i8) for it in items], -1, np.int64, min_len=C_pad),
            "y_permitted": _pad_arrays([it.get("y_permitted", _empty_1d_i8) for it in items], -1, np.int64, min_len=C_pad),
            "y_next_state_val_idx": y_ns,
            "y_goal_delta": _pad_arrays([it.get("y_goal_delta", _empty_1d_i8) for it in items], -1, np.int64, min_len=C_pad),
            "y_dist_status": np.array([int(it.get("y_dist_status", -1)) for it in items], dtype=np.int64),
            "y_next_dist_status": _pad_arrays([it.get("y_next_dist_status", _empty_1d_i8) for it in items], -1, np.int64, min_len=C_pad),
            "y_dist": np.array([float(it.get("y_dist", -1.0)) for it in items], dtype=np.float32),
            "y_next_dist": _pad_arrays([it.get("y_next_dist", _empty_1d_f32) for it in items], -1.0, np.float32, min_len=C_pad),
            "y_env_cost": _pad_arrays([it.get("y_env_cost", _empty_1d_f32) for it in items], -1.0, np.float32, min_len=C_pad),
            "y_pol_cost": _pad_arrays([it.get("y_pol_cost", _empty_1d_f32) for it in items], -1.0, np.float32, min_len=C_pad),
            "y_canon_opt_actions": _pad_arrays([it.get("y_canon_opt_actions", _empty_1d_i8) for it in items], 0, np.float32, min_len=C_pad),
            "y_pairwise": _pad_3d_square([it.get("y_pairwise", _empty_pw) for it in items], -1, np.int64, min_dim=C_pad),
            "y_mode": np.array([int(it.get("y_mode", -1)) for it in items], dtype=np.int64),
            "y_opt_actions": _pad_arrays([it.get("y_opt_actions", _empty_1d_i8) for it in items], 0, np.float32, min_len=C_pad),
            "y_req_slot": np.array([int(it.get("y_req_slot", -1)) for it in items], dtype=np.int64),
            "y_opt_requests": _pad_arrays([it.get("y_opt_requests", _empty_1d_i8) for it in items], 0, np.float32, min_len=R_pad),
            "y_wc_cost": np.array([float(it.get("y_wc_cost", -1.0)) for it in items], dtype=np.float32),
            "y_wc_depth": np.array([float(it.get("y_wc_depth", -1.0)) for it in items], dtype=np.float32),
            "y_reason": np.array([int(it.get("y_reason", -1)) for it in items], dtype=np.int64),
        })

    tensors = {k: torch.from_numpy(v).to(device) for k, v in b.items()}
    if return_ids:
        return tensors, make_bank_ids(tensors, generator=generator, device=device)
    return tensors


def compose_bank_legality(
    pre_status: torch.Tensor,
    pre_mask: torch.Tensor,
    bind_valid: Optional[torch.Tensor] = None,
) -> torch.Tensor:
    """Deterministic Kleene legality composition across variable-length preconditions + binding_valid.

    Returns 0=CERTAIN_LEGAL, 1=CERTAIN_ILLEGAL, 2=UNRESOLVED.
    """
    vio = ((pre_status == C_VIO) & pre_mask).any(dim=-1)
    if bind_valid is not None:
        vio = vio | (bind_valid == 0)
    unk = ((pre_status == C_UNK) & pre_mask).any(dim=-1)
    return torch.where(
        vio,
        torch.full_like(pre_status[..., 0], L_ILLEGAL),
        torch.where(unk, torch.full_like(pre_status[..., 0], L_UNRESOLVED), torch.zeros_like(pre_status[..., 0])),
    )


# ---------------------------------------------------------------------------
# Invariant BankEncoder & BankReadoutHeads (for Verification, Baselines & E1-E4)
# ---------------------------------------------------------------------------
_N_M1_CH = N_ENT_KINDS + ENT_NUM_DIM + len(TOK_SUBKINDS) + 2  # unary entity channels
_N_M2_CH = len(TOK_SUBKINDS) + 4  # binary entity channels (world tokens + action pre/perm/eff/bind)


class BankEncoder(nn.Module):
    """Order-invariant, ID-redraw-invariant world + action + candidate + request encoder.

    Reads entities solely via orthonormal tensor write/unbind (U_ent^T ... U_ent),
    guaranteeing exact invariance under make_bank_ids redraws and slot/value/action/request
    permutations without raw string memorization.
    """

    def __init__(self, d: int = 96, d_e: int = 32, rounds: int = 2):
        super().__init__()
        self.d = d
        self.d_e = d_e
        self.rounds = rounds

        self.bank_emb = nn.Embedding(len(BANKS), d)
        self.profile_emb = nn.Embedding(len(SCHEMA_PROFILES), d)
        self.lane_emb = nn.Embedding(len(LANES), d)
        self.ctx_proj = nn.Linear(4, d)

        self.ent_in = nn.Linear(_N_M1_CH, d)
        self.edge_in = nn.Linear(_N_M2_CH, d_e)
        self.edge_msg_out = nn.Linear(d + d_e, d)
        self.edge_msg_in = nn.Linear(d + d_e, d)

        self.act_type_emb = nn.Embedding(len(ACTION_TYPES), d)
        self.act_num_proj = nn.Linear(6, d)
        self.op_emb = nn.Embedding(3, d)  # 0=eq, 1=ne, 2=effect
        self.api_rt_emb = nn.Embedding(5, d)
        self.api_val_proj = nn.Linear(1, d)
        self.act_tup_mlp = nn.Sequential(nn.Linear(4 * d + d_e + 3, d), nn.GELU(), nn.Linear(d, d))
        self.act_upd = nn.Sequential(nn.Linear(2 * d, d), nn.GELU(), nn.Linear(d, d))
        self.act_to_ent = nn.Linear(d, d)

        self.ent_gru = nn.GRUCell(3 * d, d)
        self.ent_norm = nn.LayerNorm(d)

        self.req_kind_emb = nn.Embedding(len(REQ_KIND_MAP), d)
        self.req_num_proj = nn.Linear(5, d)
        self.req_tup_kind_emb = nn.Embedding(6, d)
        self.req_tup_mlp = nn.Sequential(nn.Linear(4 * d + d_e, d), nn.GELU(), nn.Linear(d, d))
        self.req_upd = nn.Sequential(nn.Linear(2 * d, d), nn.GELU(), nn.Linear(d, d))

        self.world_pool = nn.Sequential(nn.Linear(4 * d, d), nn.GELU(), nn.Linear(d, d))
        self.goal_mlp = nn.Sequential(nn.Linear(4 * d + d_e, d), nn.GELU(), nn.Linear(d, d))
        self.clause_mlp = nn.Sequential(nn.Linear(4 * d + d_e, d), nn.GELU(), nn.Linear(d, d))

        self.cand_attn = nn.MultiheadAttention(d, num_heads=4, batch_first=True)
        self.cand_upd = nn.Sequential(nn.Linear(4 * d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.cand_norm = nn.LayerNorm(d)
        self.pair_mlp = nn.Sequential(nn.Linear(3 * d, d), nn.GELU(), nn.Linear(d, d))

        self.diag_ground_proj = nn.Linear(4, d)
        self.diag_conseq_proj = nn.Linear(8, d)

    def _build_world_tensors(self, b: dict, U_ent: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        B, E, _ = U_ent.shape
        dev, dtype = U_ent.device, U_ent.dtype
        M1 = torch.zeros(B, _N_M1_CH, D_ID, device=dev, dtype=dtype)
        M2 = torch.zeros(B, _N_M2_CH, D_ID, D_ID, device=dev, dtype=dtype)

        # Entity kinds & numeric attributes
        ek_oh = F.one_hot(b["ent_kind"].clamp(0, N_ENT_KINDS - 1), N_ENT_KINDS).to(dtype) * b["ent_mask"][..., None].to(dtype)
        M1[:, :N_ENT_KINDS] = torch.einsum("bec,bed->bcd", ek_oh, U_ent)
        en = b["ent_num"].to(dtype) * b["ent_mask"][..., None].to(dtype)
        M1[:, N_ENT_KINDS : N_ENT_KINDS + ENT_NUM_DIM] = torch.einsum("bec,bed->bcd", en, U_ent)

        # World tokens (p0 unary vs (p0, p1) binary; sched tokens also bind p2!)
        t_mask = b["tok_mask"]
        if t_mask.any():
            sub = b["tok_subkind"].clamp(0, len(TOK_SUBKINDS) - 1)
            ptr = b["tok_ptr"]
            p0, p1, p2 = ptr[..., 0], ptr[..., 1], ptr[..., 2]
            w_val = 1.0 + b["tok_num"][..., 0].to(dtype)

            u0 = torch.gather(U_ent, 1, p0.clamp_min(0)[..., None].expand(-1, -1, D_ID))
            m0 = (t_mask & (p0 >= 0)).to(dtype)[..., None] * w_val[..., None]
            sub_oh = F.one_hot(sub, len(TOK_SUBKINDS)).to(dtype)

            # Unary token channel writes
            un_off = N_ENT_KINDS + ENT_NUM_DIM
            M1[:, un_off : un_off + len(TOK_SUBKINDS)] += torch.einsum("btd,btc->bcd", u0 * m0, sub_oh)

            # Binary token writes (p0, p1)
            m01 = (t_mask & (p0 >= 0) & (p1 >= 0)).to(dtype)
            if m01.any():
                u1 = torch.gather(U_ent, 1, p1.clamp_min(0)[..., None].expand(-1, -1, D_ID))
                M2[:, : len(TOK_SUBKINDS)] += torch.einsum(
                    "btd,bte,btc->bcde", u0 * (m01 * w_val)[..., None], u1, sub_oh
                )

            # Ternary schedule tokens (sc_ent, slot, val) -> extra link (p1, p2)
            m12 = (t_mask & (p1 >= 0) & (p2 >= 0)).to(dtype)
            if m12.any():
                u1 = torch.gather(U_ent, 1, p1.clamp_min(0)[..., None].expand(-1, -1, D_ID))
                u2 = torch.gather(U_ent, 1, p2.clamp_min(0)[..., None].expand(-1, -1, D_ID))
                M2[:, len(TOK_SUBKINDS)] += torch.einsum("btd,bte->bde", u1 * m12[..., None], u2)

        # World-level action summary into M2 (all action preconditions, permissions, effects)
        ac = b["act_clauses"]
        acm = b["act_clauses_mask"]
        if acm.any():
            ck = ac[..., 1].clamp(0, 2)
            sp = ac[..., 3].clamp_min(0)
            vp = ac[..., 4].clamp_min(0)
            valid = (acm & (ac[..., 3] >= 0) & (ac[..., 4] >= 0)).to(dtype)
            us = torch.gather(U_ent, 1, sp[..., None].expand(-1, -1, D_ID)) * valid[..., None]
            uv = torch.gather(U_ent, 1, vp[..., None].expand(-1, -1, D_ID))
            ck_oh = F.one_hot(ck, 3).to(dtype)
            base_c = len(TOK_SUBKINDS) + 1
            M2[:, base_c : base_c + 3] += torch.einsum("btd,bte,btc->bcde", us, uv, ck_oh)

        # Unbind entity unary & pairwise features (U_ent cancels out cleanly!)
        F_ent = torch.einsum("bed,bcd->bec", U_ent, M1) * b["ent_mask"][..., None].to(dtype)
        R_pair = torch.einsum("bid,bcde,bje->bijc", U_ent, M2, U_ent)
        pair_mask = b["ent_mask"][:, :, None] & b["ent_mask"][:, None, :]
        R_pair = R_pair * pair_mask[..., None].to(dtype)
        return F_ent, R_pair

    def forward(self, b: dict, bank_ids: Dict[str, torch.Tensor]) -> Dict[str, torch.Tensor]:
        U_ent = bank_ids["ent_ids"] / math.sqrt(D_ID)
        B, E, _ = U_ent.shape
        A = b["act_type"].shape[1]
        R = b["req_kind"].shape[1]
        dev, dtype = U_ent.device, U_ent.dtype
        bi = torch.arange(B, device=dev)

        F_ent, R_pair = self._build_world_tensors(b, U_ent)
        ctx = (
            self.bank_emb(b["bank_id"])
            + self.profile_emb(b["schema_profile_id"])
            + self.lane_emb(b["domain_lane_id"])
            + self.ctx_proj(b["inquiry_ctx"].to(dtype))
        )

        h_ent = (self.ent_in(F_ent) + ctx[:, None, :]) * b["ent_mask"][..., None].to(dtype)
        e_ent = self.edge_in(R_pair)
        pair_mask = b["ent_mask"][:, :, None] & b["ent_mask"][:, None, :]

        # Prepare action node initial state & clause indices
        h_act = (self.act_type_emb(b["act_type"]) + self.act_num_proj(b["act_num"].to(dtype))) * b["act_mask"][..., None].to(dtype)
        ac = b["act_clauses"]
        acm = b["act_clauses_mask"]
        ac_a = ac[..., 0].clamp(0, A - 1)
        ac_k = ac[..., 1].clamp(0, 2)
        ac_op = ac[..., 2].clamp(0, 1)
        ac_s = ac[..., 3].clamp(0, E - 1)
        ac_v = ac[..., 4].clamp(0, E - 1)
        ac_valid = (acm & (ac[..., 0] >= 0) & (ac[..., 3] >= 0) & (ac[..., 4] >= 0)).to(dtype)
        ac_k_oh = F.one_hot(ac_k, 3).to(dtype)
        ac_op_eff = torch.where(ac_k == ACT_CLAUSE_EFFECT, torch.full_like(ac_op, 2), ac_op)

        abm = b["act_bind_method"]
        abmm = b["act_bind_method_mask"]
        aba = b["act_bind_args"]
        abam = b["act_bind_args_mask"]

        for _ in range(self.rounds):
            # 1. Entity <-> Entity directed + inverse message passing
            h_src = h_ent[:, None, :, :].expand(-1, E, -1, -1)
            msg_out = self.edge_msg_out(torch.cat([h_src, e_ent], dim=-1))
            msg_in = self.edge_msg_in(torch.cat([h_src, e_ent.transpose(1, 2)], dim=-1))
            pm_f = pair_mask[..., None].to(dtype)
            denom = pair_mask.sum(dim=2, keepdim=True).clamp_min(1).to(dtype)
            agg_out = (msg_out * pm_f).sum(dim=2) / denom
            agg_in = (msg_in * pm_f).sum(dim=2) / denom

            # 2. Action tuple pooling from entity & edge states
            hs = torch.gather(h_ent, 1, ac_s[..., None].expand(-1, -1, self.d))
            hv = torch.gather(h_ent, 1, ac_v[..., None].expand(-1, -1, self.d))
            ha_g = torch.gather(h_act, 1, ac_a[..., None].expand(-1, -1, self.d))
            esv = e_ent[bi[:, None], ac_s, ac_v]
            tup_in = torch.cat([ha_g, hs, hv, self.op_emb(ac_op_eff), esv, ac_k_oh], dim=-1)
            tup_msg = self.act_tup_mlp(tup_in) * ac_valid[..., None]

            act_agg = torch.zeros_like(h_act)
            if acm.any():
                act_agg.view(B * A, self.d).index_add_(
                    0,
                    (bi[:, None] * A + ac_a).reshape(-1),
                    tup_msg.reshape(-1, self.d),
                )
            if abmm.any():
                m_a = abm[..., 0].clamp(0, A - 1)
                m_p = abm[..., 1].clamp(0, E - 1)
                hm = torch.gather(h_ent, 1, m_p[..., None].expand(-1, -1, self.d)) * abmm[..., None].to(dtype)
                act_agg.view(B * A, self.d).index_add_(0, (bi[:, None] * A + m_a).reshape(-1), hm.reshape(-1, self.d))
            if abam.any():
                b_a = aba[..., 0].long().clamp(0, A - 1)
                b_k = aba[..., 1].long().clamp(0, E - 1)
                b_v = aba[..., 2].long().clamp(0, E - 1)
                b_rt = aba[..., 3].long().clamp(0, 4)
                b_sv = aba[..., 4:5].to(dtype)
                hk = torch.gather(h_ent, 1, b_k[..., None].expand(-1, -1, self.d))
                hv_b = torch.gather(h_ent, 1, b_v[..., None].expand(-1, -1, self.d)) * (aba[..., 2] >= 0)[..., None].to(dtype)
                b_msg = (hk + hv_b + self.api_rt_emb(b_rt) + self.api_val_proj(b_sv)) * abam[..., None].to(dtype)
                act_agg.view(B * A, self.d).index_add_(0, (bi[:, None] * A + b_a).reshape(-1), b_msg.reshape(-1, self.d))

            h_act = (h_act + self.act_upd(torch.cat([h_act, act_agg], dim=-1))) * b["act_mask"][..., None].to(dtype)

            # 3. Action effects back to slot entities (multi-hop transition propagation)
            eff_mask = (ac_valid > 0) & (ac_k == ACT_CLAUSE_EFFECT)
            ent_from_act = torch.zeros_like(h_ent)
            if eff_mask.any():
                ha_eff = self.act_to_ent(torch.gather(h_act, 1, ac_a[..., None].expand(-1, -1, self.d)))
                ha_eff = ha_eff * eff_mask[..., None].to(dtype)
                ent_from_act.view(B * E, self.d).index_add_(0, (bi[:, None] * E + ac_s).reshape(-1), ha_eff.reshape(-1, self.d))

            upd = self.ent_gru(torch.cat([agg_out, agg_in, ent_from_act], dim=-1).reshape(B * E, 3 * self.d), h_ent.reshape(B * E, self.d))
            h_ent = self.ent_norm(upd.reshape(B, E, self.d)) * b["ent_mask"][..., None].to(dtype)

        # Request encoding
        h_req = (self.req_kind_emb(b["req_kind"]) + self.req_num_proj(b["req_num"].to(dtype))) * b["req_mask"][..., None].to(dtype)
        rt = b["req_tuples"]
        rtm = b["req_tuples_mask"]
        if rtm.any():
            r_i = rt[..., 0].clamp(0, R - 1)
            r_tk = rt[..., 1].clamp(0, 5)
            r_s = rt[..., 3].clamp(0, E - 1)
            r_iv = rt[..., 4].clamp(0, E - 1)
            r_rv = rt[..., 5].clamp(0, E - 1)
            hr = torch.gather(h_req, 1, r_i[..., None].expand(-1, -1, self.d))
            hs_r = torch.gather(h_ent, 1, r_s[..., None].expand(-1, -1, self.d)) * (rt[..., 3] >= 0)[..., None].to(dtype)
            hiv_r = torch.gather(h_ent, 1, r_iv[..., None].expand(-1, -1, self.d)) * (rt[..., 4] >= 0)[..., None].to(dtype)
            hrv_r = torch.gather(h_ent, 1, r_rv[..., None].expand(-1, -1, self.d)) * (rt[..., 5] >= 0)[..., None].to(dtype)
            esv_r = e_ent[bi[:, None], r_s, r_iv] * ((rt[..., 3] >= 0) & (rt[..., 4] >= 0))[..., None].to(dtype)
            rt_msg = self.req_tup_mlp(
                torch.cat([hr + self.req_tup_kind_emb(r_tk), hs_r, hiv_r, hrv_r, esv_r], dim=-1)
            ) * rtm[..., None].to(dtype)
            req_agg = torch.zeros_like(h_req)
            req_agg.view(B * R, self.d).index_add_(0, (bi[:, None] * R + r_i).reshape(-1), rt_msg.reshape(-1, self.d))
            h_req = (h_req + self.req_upd(torch.cat([h_req, req_agg], dim=-1))) * b["req_mask"][..., None].to(dtype)

        # Pooled world state
        ent_mean = h_ent.sum(1) / b["ent_mask"].sum(1, keepdim=True).clamp_min(1).to(dtype)
        act_mean = h_act.sum(1) / b["act_mask"].sum(1, keepdim=True).clamp_min(1).to(dtype)
        req_mean = h_req.sum(1) / b["req_mask"].sum(1, keepdim=True).clamp_min(1).to(dtype)
        h_world = self.world_pool(torch.cat([ctx, ent_mean, act_mean, req_mean], dim=-1))

        # Slots, Values, Goals
        h_slots = torch.gather(h_ent, 1, b["slot_ent_idx"].clamp_min(0)[..., None].expand(-1, -1, self.d))
        h_slots = h_slots * b["slot_mask"][..., None].to(dtype)

        h_vals = torch.gather(h_ent, 1, b["val_ent_idx"].clamp_min(0)[..., None].expand(-1, -1, self.d))
        h_vals = h_vals * b["val_mask"][..., None].to(dtype)

        gs = b["goal_slot"].clamp(0, E - 1)
        gv = b["goal_val"].clamp(0, E - 1)
        gop = b["goal_op"].clamp(0, 1)
        h_goal = self.goal_mlp(
            torch.cat([
                torch.gather(h_ent, 1, gs[..., None].expand(-1, -1, self.d)),
                torch.gather(h_ent, 1, gv[..., None].expand(-1, -1, self.d)),
                e_ent[bi[:, None], gs, gv],
                self.op_emb(gop),
                h_world[:, None, :].expand(-1, gs.shape[1], -1),
            ], dim=-1)
        ) * b["goal_mask"][..., None].to(dtype)

        # Offered candidates & dense clause representations
        c_idx = b["cand_act_idx"].clamp(0, A - 1)
        h_cand_base = torch.gather(h_act, 1, c_idx[..., None].expand(-1, -1, self.d)) * b["cand_mask"][..., None].to(dtype)
        if "has_diag_ground_inputs" in b:
            dg = self.diag_ground_proj(b["cand_diag_ground"].to(dtype)) * b["has_diag_ground_inputs"][:, None, None].to(dtype)
            h_cand_base = h_cand_base + dg
        if "has_diag_conseq_inputs" in b:
            dc = self.diag_conseq_proj(b["cand_diag_conseq"].to(dtype)) * b["has_diag_conseq_inputs"][:, None, None].to(dtype)
            h_cand_base = h_cand_base + dc

        def encode_cand_clauses(slot_t, op_t, val_t, mask_t):
            C_dim, K_dim = slot_t.shape[1], slot_t.shape[2]
            s_i = slot_t.clamp(0, E - 1)
            v_i = val_t.clamp(0, E - 1)
            hs_c = torch.gather(h_ent, 1, s_i.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C_dim, K_dim, self.d)
            hv_c = torch.gather(h_ent, 1, v_i.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C_dim, K_dim, self.d)
            esv_c = e_ent[bi[:, None, None], s_i, v_i]
            hc_exp = h_cand_base[:, :, None, :].expand(-1, -1, K_dim, -1)
            ope = self.op_emb(op_t.clamp(0, 1))
            return self.clause_mlp(torch.cat([hc_exp, hs_c, hv_c, ope, esv_c], dim=-1)) * mask_t[..., None].to(dtype)

        h_cand_pre = encode_cand_clauses(b["cand_pre_slot"], b["cand_pre_op"], b["cand_pre_val"], b["cand_pre_mask"])
        h_cand_perm = encode_cand_clauses(b["cand_perm_slot"], b["cand_perm_op"], b["cand_perm_val"], b["cand_perm_mask"])

        pre_pool = h_cand_pre.sum(2) / b["cand_pre_mask"].sum(2, keepdim=True).clamp_min(1).to(dtype)
        perm_pool = h_cand_perm.sum(2) / b["cand_perm_mask"].sum(2, keepdim=True).clamp_min(1).to(dtype)
        C_pad = h_cand_base.shape[1]
        key_pad = ~b["cand_mask"]
        attn_out, _ = self.cand_attn(h_cand_base, h_cand_base, h_cand_base, key_padding_mask=key_pad, need_weights=False)
        h_cand = self.cand_norm(
            h_cand_base + self.cand_upd(torch.cat([h_cand_base, attn_out, pre_pool, perm_pool], dim=-1))
        ) * b["cand_mask"][..., None].to(dtype)

        hw_p = h_world[:, None, None, :].expand(-1, C_pad, C_pad, -1)
        h_pair = self.pair_mlp(
            torch.cat([
                h_cand[:, :, None, :].expand(-1, -1, C_pad, -1),
                h_cand[:, None, :, :].expand(-1, C_pad, -1, -1),
                hw_p,
            ], dim=-1)
        )

        return {
            "h_world": h_world,
            "h_slots": h_slots,
            "h_vals": h_vals,
            "h_goal": h_goal,
            "h_cand": h_cand,
            "h_cand_pre": h_cand_pre,
            "h_cand_perm": h_cand_perm,
            "h_pair": h_pair,
            "h_req": h_req,
        }


class BankReadoutHeads(nn.Module):
    """Unified Stage 1-3 readout heads over encoded world, candidate, slot, value, and request states."""

    def __init__(self, d: int = 96):
        super().__init__()
        self.d = d
        # Stage 1: Grounding
        self.obs_status = nn.Linear(d, 2)
        self.goal_clause = nn.Linear(d, 3)
        self.pre_clause = nn.Linear(d, 3)
        self.perm_clause = nn.Linear(d, 3)
        self.bind_valid = nn.Linear(d, 2)
        self.cand_perm = nn.Linear(d, 3)
        self.cand_legality = nn.Linear(d, 3)

        # Stage 2: Consequences
        self.legal = nn.Linear(d, 2)
        self.permitted = nn.Linear(d, 2)
        self.next_state_q = nn.Linear(2 * d, d)
        self.next_state_k = nn.Linear(d, d)
        self.goal_delta = nn.Linear(d, N_GOAL_DELTA_CLASSES)
        self.dist_status = nn.Linear(d, 2)
        self.next_dist_status = nn.Linear(d, 3)
        self.dist_reg = nn.Linear(d, 1)
        self.next_dist_reg = nn.Linear(d, 1)
        self.env_cost_reg = nn.Linear(d, 1)
        self.pol_cost_reg = nn.Linear(d, 1)
        self.pairwise = nn.Linear(d, len(PAIRWISE_COORDS) * 4)

        # Stage 3: Policy / Bounded Inquiry
        self.mode = nn.Linear(d, len(MODE_NAMES))
        self.opt_actions = nn.Linear(2 * d, 1)
        self.canon_opt_actions = nn.Linear(2 * d, 1)
        self.req_slot = nn.Linear(2 * d, 1)
        self.opt_requests = nn.Linear(2 * d, 1)
        self.wc_cost = nn.Linear(d, 1)
        self.wc_depth = nn.Linear(d, 1)
        self.reason = nn.Linear(d, len(DECISION_REASONS))

    def forward(self, rep: Dict[str, torch.Tensor], b: dict) -> Dict[str, torch.Tensor]:
        hw = rep["h_world"]
        hs = rep["h_slots"]
        hv = rep["h_vals"]
        hc = rep["h_cand"]
        hr = rep["h_req"]
        hp = rep["h_pair"]
        B, C_pad, _ = hc.shape
        S_pad = hs.shape[1]
        R_pad = hr.shape[1]

        cand_ctx = torch.cat([hc, hw[:, None, :].expand(-1, C_pad, -1)], dim=-1)
        slot_ctx = torch.cat([hs, hw[:, None, :].expand(-1, S_pad, -1)], dim=-1)
        req_ctx = torch.cat([hr, hw[:, None, :].expand(-1, R_pad, -1)], dim=-1)

        ns_q = self.next_state_q(
            torch.cat([hc[:, :, None, :].expand(-1, -1, S_pad, -1), hs[:, None, :, :].expand(-1, C_pad, -1, -1)], dim=-1)
        )
        ns_k = self.next_state_k(hv)
        ns_logits = torch.einsum("bcsd,bvd->bcsv", ns_q, ns_k) / math.sqrt(self.d)
        ns_logits = ns_logits.masked_fill(~b["val_mask"][:, None, None, :], -1e9)

        req_slot_logits = self.req_slot(slot_ctx).squeeze(-1).masked_fill(~b["slot_mask"], -1e9)
        opt_act_logits = self.opt_actions(cand_ctx).squeeze(-1).masked_fill(~b["cand_mask"], -1e9)
        canon_opt_logits = self.canon_opt_actions(cand_ctx).squeeze(-1).masked_fill(~b["cand_mask"], -1e9)
        opt_req_logits = self.opt_requests(req_ctx).squeeze(-1).masked_fill(~b["req_mask"], -1e9)

        return {
            "obs_status": self.obs_status(hs),
            "goal_clause": self.goal_clause(rep["h_goal"]),
            "pre_clause": self.pre_clause(rep["h_cand_pre"]),
            "perm_clause": self.perm_clause(rep["h_cand_perm"]),
            "bind_valid": self.bind_valid(hc),
            "cand_perm": self.cand_perm(hc),
            "cand_legality": self.cand_legality(hc),
            "legal": self.legal(hc),
            "permitted": self.permitted(hc),
            "next_state": ns_logits,
            "goal_delta": self.goal_delta(hc),
            "dist_status": self.dist_status(hw),
            "next_dist_status": self.next_dist_status(hc),
            "dist_reg": self.dist_reg(hw).squeeze(-1),
            "next_dist_reg": self.next_dist_reg(hc).squeeze(-1),
            "env_cost_reg": self.env_cost_reg(hc).squeeze(-1),
            "pol_cost_reg": self.pol_cost_reg(hc).squeeze(-1),
            "pairwise": self.pairwise(hp).reshape(B, C_pad, C_pad, len(PAIRWISE_COORDS), 4),
            "mode": self.mode(hw),
            "opt_actions": opt_act_logits,
            "canon_opt_actions": canon_opt_logits,
            "req_slot": req_slot_logits,
            "opt_requests": opt_req_logits,
            "wc_cost": self.wc_cost(hw).squeeze(-1),
            "wc_depth": self.wc_depth(hw).squeeze(-1),
            "reason": self.reason(hw),
        }


def _masked_ce(logits: torch.Tensor, target: torch.Tensor, mask: torch.Tensor) -> torch.Tensor:
    if not mask.any():
        return logits.sum() * 0.0
    return F.cross_entropy(logits[mask], target[mask].long())


def _masked_bce(logits: torch.Tensor, target: torch.Tensor, mask: torch.Tensor) -> torch.Tensor:
    if not mask.any():
        return logits.sum() * 0.0
    return F.binary_cross_entropy_with_logits(logits[mask], target[mask].to(logits.dtype))


def _masked_smooth_l1(pred: torch.Tensor, target: torch.Tensor, mask: torch.Tensor) -> torch.Tensor:
    if not mask.any():
        return pred.sum() * 0.0
    return F.smooth_l1_loss(pred[mask], target[mask].to(pred.dtype))


def compute_bank_loss(
    out: Dict[str, torch.Tensor],
    b: dict,
    *,
    allow_diagnostic: bool = False,
    w_ground: float = 1.0,
    w_conseq: float = 0.5,
    w_policy: float = 1.0,
) -> Tuple[torch.Tensor, Dict[str, float]]:
    """Compute Stage 1-3 masked loss cleanly respecting supervision_masks & allow_diagnostic."""
    mg = b["mask_grounding"]
    mc = b["mask_consequences"] if allow_diagnostic else (b["mask_consequences"] & (~b["is_partial"]))
    mco = b["mask_canon_opt"] if allow_diagnostic else (b["mask_canon_opt"] & (~b["is_partial"]))
    mpw = b["mask_pairwise"] if allow_diagnostic else (b["mask_pairwise"] & (~b["is_partial"]))
    md = b["mask_decision"]

    # Stage 1: Grounding
    l_obs = _masked_ce(out["obs_status"], b["y_obs_status"], mg[:, None] & b["slot_mask"] & (b["y_obs_status"] >= 0))
    l_goal = _masked_ce(out["goal_clause"], b["y_goal_clause"], mg[:, None] & b["goal_mask"] & (b["y_goal_clause"] >= 0))
    l_pre = _masked_ce(out["pre_clause"], b["y_pre_clause"], mg[:, None, None] & b["cand_pre_mask"] & (b["y_pre_clause"] >= 0))
    l_perm_c = _masked_ce(out["perm_clause"], b["y_perm_clause"], mg[:, None, None] & b["cand_perm_mask"] & (b["y_perm_clause"] >= 0))
    l_bv = _masked_ce(out["bind_valid"], b["y_bind_valid"], mg[:, None] & b["cand_mask"] & (b["y_bind_valid"] >= 0))
    l_cp = _masked_ce(out["cand_perm"], b["y_cand_perm"], mg[:, None] & b["cand_mask"] & (b["y_cand_perm"] >= 0))
    l_cl = _masked_ce(out["cand_legality"], b["y_cand_legality"], mg[:, None] & b["cand_mask"] & (b["y_cand_legality"] >= 0))
    loss_ground = l_obs + l_goal + l_pre + l_perm_c + l_bv + l_cp + l_cl

    # Stage 2: Consequences (masked strictly by supervision_masks unless allow_diagnostic=True)
    cm = mc[:, None] & b["cand_mask"]
    l_leg = _masked_ce(out["legal"], b["y_legal"], cm & (b["y_legal"] >= 0))
    l_prm = _masked_ce(out["permitted"], b["y_permitted"], cm & (b["y_permitted"] >= 0))
    ns_mask = cm[:, :, None] & b["slot_mask"][:, None, :] & (b["y_legal"][..., None] == 1) & (b["y_next_state_val_idx"] >= 0)
    l_ns = _masked_ce(out["next_state"], b["y_next_state_val_idx"], ns_mask)
    l_gd = _masked_ce(out["goal_delta"], b["y_goal_delta"], cm & (b["y_legal"] == 1) & (b["y_goal_delta"] >= 0))
    l_ds = _masked_ce(out["dist_status"], b["y_dist_status"], mc & (b["y_dist_status"] >= 0))
    l_nds = _masked_ce(out["next_dist_status"], b["y_next_dist_status"], cm & (b["y_next_dist_status"] >= 0))
    reach_c = cm & (b["y_next_dist_status"] == D_REACHABLE)
    l_dreg = (
        _masked_smooth_l1(out["dist_reg"], b["y_dist"], mc & (b["y_dist_status"] == D_REACHABLE) & (b["y_dist"] >= 0))
        + _masked_smooth_l1(out["next_dist_reg"], b["y_next_dist"], reach_c & (b["y_next_dist"] >= 0))
        + _masked_smooth_l1(out["env_cost_reg"], b["y_env_cost"] / 10.0, reach_c & (b["y_env_cost"] >= 0))
        + _masked_smooth_l1(out["pol_cost_reg"], b["y_pol_cost"] / 10.0, reach_c & (b["y_pol_cost"] >= 0))
    )
    C_pad = b["cand_mask"].shape[1]
    eye = torch.eye(C_pad, dtype=torch.bool, device=b["cand_mask"].device)[None]
    pw_mask = (
        mpw[:, None, None, None]
        & b["cand_mask"][:, :, None, None]
        & b["cand_mask"][:, None, :, None]
        & (~eye[..., None])
        & (b["y_pairwise"] >= 0)
    )
    l_pw = _masked_ce(out["pairwise"], b["y_pairwise"], pw_mask)
    loss_conseq = l_leg + l_prm + l_ns + l_gd + l_ds + l_nds + 0.25 * l_dreg + l_pw

    # Stage 3: Policy / Bounded Inquiry
    l_mode = _masked_ce(out["mode"], b["y_mode"], md & (b["y_mode"] >= 0))
    l_reason = _masked_ce(out["reason"], b["y_reason"], md & (b["y_reason"] >= 0))
    act_mask = md[:, None] & (b["y_mode"][:, None] == M_ACT) & b["cand_mask"]
    l_opt_act = _masked_bce(out["opt_actions"], b["y_opt_actions"], act_mask)
    l_canon_opt = _masked_bce(out["canon_opt_actions"], b["y_canon_opt_actions"], mco[:, None] & b["cand_mask"])
    v4_ask_mask = (
        md
        & (b["bank_id"] == BANK_V4)
        & (b["y_mode"] == M_ASK)
        & (b["n_slots"] > 0)
        & (b["y_req_slot"] >= 0)
        & (b["y_req_slot"] < out["req_slot"].shape[1])
    )
    l_req_slot = _masked_ce(out["req_slot"], b["y_req_slot"], v4_ask_mask)
    v5_ask_mask = md[:, None] & (b["bank_id"][:, None] == BANK_V5) & (b["y_mode"][:, None] == M_ASK) & b["req_mask"]
    l_opt_req = _masked_bce(out["opt_requests"], b["y_opt_requests"], v5_ask_mask)
    wc_mask = md & (b["bank_id"] == BANK_V5) & ((b["y_mode"] == M_ACT) | (b["y_mode"] == M_ASK)) & (b["y_wc_cost"] >= 0)
    l_wc = _masked_smooth_l1(out["wc_cost"], b["y_wc_cost"], wc_mask) + _masked_smooth_l1(out["wc_depth"], b["y_wc_depth"], wc_mask)
    loss_policy = l_mode + 0.5 * l_reason + l_opt_act + 0.5 * l_canon_opt + l_req_slot + l_opt_req + 0.25 * l_wc

    total = w_ground * loss_ground + w_conseq * loss_conseq + w_policy * loss_policy
    parts = {
        "total": float(total.item()),
        "ground": float(loss_ground.item()),
        "conseq": float(loss_conseq.item()),
        "policy": float(loss_policy.item()),
    }
    return total, parts


def _safe_div(num: int, den: int) -> Optional[float]:
    return float(num / den) if den > 0 else None


def _f1_dict(tp: int, fp: int, fn: int) -> dict:
    return {
        "precision": _safe_div(tp, tp + fp),
        "recall": _safe_div(tp, tp + fn),
        "f1": _safe_div(2 * tp, 2 * tp + fp + fn),
        "support": int(tp + fn),
    }


def _eval_slice(items: List[dict], preds: List[dict], allow_diagnostic: bool = False) -> dict:
    obs_c = obs_n = goal_c = goal_n = 0
    pre_c = pre_n = perm_cl_c = perm_cl_n = 0
    bv_c = bv_n = cp_c = cp_n = leg_c = leg_n = 0
    cand_gr_exact_c = cand_gr_n = root_gr_exact_c = root_gr_n = 0
    unk_cand_tp = unk_cand_fp = unk_cand_fn = 0
    unk_root_tp = unk_root_fp = unk_root_fn = unk_root_exact = unk_root_tot = 0

    mode_c = mode_n = act_ask_c = act_ask_n = reason_c = reason_n = 0
    act_argmax_c = act_exact_c = act_n = 0
    act_tp = act_fp = act_fn = 0
    v4_req_slot_c = v4_req_slot_n = 0
    v5_ask_argmax_c = v5_ask_exact_c = v5_ask_n = 0
    v5_ask_tp = v5_ask_fp = v5_ask_fn = 0

    con_leg_c = con_leg_n = con_prm_c = con_prm_n = con_ns_c = con_ns_n = 0
    con_gd_c = con_gd_n = con_pw_c = con_pw_n = 0
    canon_opt_argmax_c = canon_opt_n = 0

    for it, pr in zip(items, preds):
        if it["mask_grounding"] and "obs_status" in pr:
            yo, po = it["y_obs_status"], pr["obs_status"]
            obs_c += int((yo == po).sum())
            obs_n += len(yo)

            yg, pg = it["y_goal_clause"], pr["goal_clause"]
            goal_c += int((yg == pg).sum())
            goal_n += len(yg)

            yp_cl, pp_cl = it["y_pre_clause"], pr["pre_clause"]
            vm = yp_cl >= 0
            pre_c += int(((yp_cl == pp_cl) & vm).sum())
            pre_n += int(vm.sum())

            yq_cl, pq_cl = it["y_perm_clause"], pr["perm_clause"]
            qm = yq_cl >= 0
            perm_cl_c += int(((yq_cl == pq_cl) & qm).sum())
            perm_cl_n += int(qm.sum())

            ybv, pbv = it["y_bind_valid"], pr["bind_valid"]
            bv_c += int((ybv == pbv).sum())
            bv_n += len(ybv)

            ycp, pcp = it["y_cand_perm"], pr["cand_perm"]
            cp_c += int((ycp == pcp).sum())
            cp_n += len(ycp)

            ycl, pcl = it["y_cand_legality"], pr["cand_legality"]
            leg_c += int((ycl == pcl).sum())
            leg_n += len(ycl)

            cand_ok = (
                ((pp_cl == yp_cl) | ~vm).all(axis=1)
                & ((pq_cl == yq_cl) | ~qm).all(axis=1)
                & (pbv == ybv)
                & (pcp == ycp)
                & (pcl == ycl)
            )
            cand_gr_exact_c += int(cand_ok.sum())
            cand_gr_n += len(cand_ok)
            root_gr_exact_c += int(bool(cand_ok.all() and (po == yo).all() and (pg == yg).all()))
            root_gr_n += 1

            y_unk_cand = (ycl == L_UNRESOLVED) | (ycp == L_UNRESOLVED)
            p_unk_cand = (pcl == L_UNRESOLVED) | (pcp == L_UNRESOLVED)
            unk_cand_tp += int((y_unk_cand & p_unk_cand).sum())
            unk_cand_fp += int((~y_unk_cand & p_unk_cand).sum())
            unk_cand_fn += int((y_unk_cand & ~p_unk_cand).sum())

            y_unk_r = bool(y_unk_cand.any())
            p_unk_r = bool(p_unk_cand.any())
            unk_root_exact += int(y_unk_r == p_unk_r)
            unk_root_tot += 1
            unk_root_tp += int(y_unk_r and p_unk_r)
            unk_root_fp += int((not y_unk_r) and p_unk_r)
            unk_root_fn += int(y_unk_r and (not p_unk_r))

        if it["mask_decision"] and "mode" in pr:
            ym = int(it["y_mode"])
            pm = int(pr["mode"])
            mode_c += int(ym == pm)
            mode_n += 1
            if ym in (M_ACT, M_ASK):
                act_ask_c += int(ym == pm)
                act_ask_n += 1
            if int(it["y_reason"]) >= 0 and "reason" in pr:
                reason_c += int(int(it["y_reason"]) == int(pr["reason"]))
                reason_n += 1

            if ym == M_ACT and "opt_actions_prob" in pr:
                y_set = it["y_opt_actions"].astype(bool)
                probs = pr["opt_actions_prob"]
                p_argmax = int(np.argmax(probs))
                p_set = probs >= 0.5
                act_argmax_c += int(bool(y_set[p_argmax]))
                act_exact_c += int(bool(np.array_equal(y_set, p_set)))
                act_n += 1
                act_tp += int((y_set & p_set).sum())
                act_fp += int((~y_set & p_set).sum())
                act_fn += int((y_set & ~p_set).sum())

            if ym == M_ASK:
                if int(it["bank_id"]) == BANK_V4 and int(it["n_slots"]) > 0 and int(it["y_req_slot"]) >= 0 and "req_slot" in pr:
                    v4_req_slot_c += int(int(pr["req_slot"]) == int(it["y_req_slot"]))
                    v4_req_slot_n += 1
                elif int(it["bank_id"]) == BANK_V5 and "opt_requests_prob" in pr and len(it["y_opt_requests"]):
                    y_rset = it["y_opt_requests"].astype(bool)
                    rprobs = pr["opt_requests_prob"]
                    p_rargmax = int(np.argmax(rprobs))
                    p_rset = rprobs >= 0.5
                    v5_ask_argmax_c += int(bool(y_rset[p_rargmax]))
                    v5_ask_exact_c += int(bool(np.array_equal(y_rset, p_rset)))
                    v5_ask_n += 1
                    v5_ask_tp += int((y_rset & p_rset).sum())
                    v5_ask_fp += int((~y_rset & p_rset).sum())
                    v5_ask_fn += int((y_rset & ~p_rset).sum())

        can_eval_conseq = it["mask_consequences"] and (allow_diagnostic or not it["is_partial"])
        if can_eval_conseq and "legal" in pr:
            yl, pl = it["y_legal"], pr["legal"]
            con_leg_c += int((yl == pl).sum())
            con_leg_n += len(yl)
            ypm, ppm = it["y_permitted"], pr["permitted"]
            con_prm_c += int((ypm == ppm).sum())
            con_prm_n += len(ypm)

            yns = it["y_next_state_val_idx"]
            pns = pr["next_state"]
            ns_m = (yl[:, None] == 1) & (yns >= 0)
            con_ns_c += int(((yns == pns) & ns_m).sum())
            con_ns_n += int(ns_m.sum())

            ygd = it["y_goal_delta"]
            pgd = pr["goal_delta"]
            gd_m = (yl == 1) & (ygd >= 0)
            con_gd_c += int(((ygd == pgd) & gd_m).sum())
            con_gd_n += int(gd_m.sum())

            if it["mask_pairwise"] and "pairwise" in pr:
                ypw = it["y_pairwise"]
                ppw = pr["pairwise"]
                C = ypw.shape[0]
                eye = np.eye(C, dtype=bool)[:, :, None]
                pw_m = (~eye) & (ypw >= 0)
                con_pw_c += int(((ypw == ppw) & pw_m).sum())
                con_pw_n += int(pw_m.sum())

            if it["mask_canon_opt"] and "canon_opt_actions_prob" in pr and it["y_canon_opt_actions"].any():
                p_arg = int(np.argmax(pr["canon_opt_actions_prob"]))
                canon_opt_argmax_c += int(bool(it["y_canon_opt_actions"][p_arg] > 0.5))
                canon_opt_n += 1

    return {
        "roots": len(items),
        "grounding": {
            "obs_status_acc": _safe_div(obs_c, obs_n),
            "goal_clause_acc": _safe_div(goal_c, goal_n),
            "pre_clause_acc": _safe_div(pre_c, pre_n),
            "perm_clause_acc": _safe_div(perm_cl_c, perm_cl_n),
            "bind_valid_acc": _safe_div(bv_c, bv_n),
            "cand_perm_acc": _safe_div(cp_c, cp_n),
            "cand_legality_acc": _safe_div(leg_c, leg_n),
            "cand_exact_grounding": _safe_div(cand_gr_exact_c, cand_gr_n),
            "root_exact_grounding": _safe_div(root_gr_exact_c, root_gr_n),
            "partial_unresolved_cand": _f1_dict(unk_cand_tp, unk_cand_fp, unk_cand_fn),
            "partial_unresolved_root_exact": _safe_div(unk_root_exact, unk_root_tot),
            "partial_unresolved_root": _f1_dict(unk_root_tp, unk_root_fp, unk_root_fn),
        },
        "policy": {
            "mode_acc": _safe_div(mode_c, mode_n),
            "act_vs_ask_acc": _safe_div(act_ask_c, act_ask_n),
            "reason_acc": _safe_div(reason_c, reason_n),
            "act_argmax_in_opt": _safe_div(act_argmax_c, act_n),
            "act_set_exact": _safe_div(act_exact_c, act_n),
            "act_set_f1": _f1_dict(act_tp, act_fp, act_fn),
            "v4_ask_slot_acc": _safe_div(v4_req_slot_c, v4_req_slot_n),
            "v5_ask_argmax_in_opt": _safe_div(v5_ask_argmax_c, v5_ask_n),
            "v5_ask_set_exact": _safe_div(v5_ask_exact_c, v5_ask_n),
            "v5_ask_set_f1": _f1_dict(v5_ask_tp, v5_ask_fp, v5_ask_fn),
        },
        "consequences": {
            "legal_acc": _safe_div(con_leg_c, con_leg_n),
            "permitted_acc": _safe_div(con_prm_c, con_prm_n),
            "next_state_acc": _safe_div(con_ns_c, con_ns_n),
            "goal_delta_acc": _safe_div(con_gd_c, con_gd_n),
            "pairwise_acc": _safe_div(con_pw_c, con_pw_n),
            "canon_opt_argmax_in_opt": _safe_div(canon_opt_argmax_c, canon_opt_n),
            "support_cands": con_leg_n,
        },
    }


@torch.no_grad()
def predict_bank(
    encoder: nn.Module,
    heads: Optional[nn.Module],
    items: List[dict],
    *,
    batch_size: int = 48,
    device: str = "cpu",
    id_seed: int = 20261201,
) -> List[dict]:
    """Run deterministic public-input-only predictions across a list of tokenized bank items."""
    encoder.eval()
    if heads is not None:
        heads.eval()
    gen = torch.Generator().manual_seed(id_seed)
    preds = [None] * len(items)
    for start in range(0, len(items), batch_size):
        sub = items[start : start + batch_size]
        b, ids = collate_bank(sub, generator=gen, device=device, include_targets=False, return_ids=True)
        if heads is None:
            out = encoder(b, ids)
        else:
            rep = encoder(b, ids)
            out = heads(rep, b)

        obs_p = out["obs_status"].argmax(-1).cpu().numpy()
        goal_p = out["goal_clause"].argmax(-1).cpu().numpy()
        pre_p = out["pre_clause"].argmax(-1).cpu().numpy()
        perm_cl_p = out["perm_clause"].argmax(-1).cpu().numpy()
        bv_p = out["bind_valid"].argmax(-1).cpu().numpy()
        cp_p = out["cand_perm"].argmax(-1).cpu().numpy()
        cl_p = compose_bank_legality(out["pre_clause"].argmax(-1), b["cand_pre_mask"], bv_t := out["bind_valid"].argmax(-1)).cpu().numpy()
        leg_p = out["legal"].argmax(-1).cpu().numpy()
        prm_p = out["permitted"].argmax(-1).cpu().numpy()
        ns_p = out["next_state"].argmax(-1).cpu().numpy()
        gd_p = out["goal_delta"].argmax(-1).cpu().numpy()
        pw_p = out["pairwise"].argmax(-1).cpu().numpy()
        mode_p = out["mode"].argmax(-1).cpu().numpy()
        reason_p = out["reason"].argmax(-1).cpu().numpy()
        opt_act_prob = torch.sigmoid(out["opt_actions"]).cpu().numpy()
        canon_act_prob = torch.sigmoid(out["canon_opt_actions"]).cpu().numpy()
        req_slot_p = out["req_slot"].argmax(-1).cpu().numpy()
        opt_req_prob = torch.sigmoid(out["opt_requests"]).cpu().numpy()

        for r, it in enumerate(sub):
            S = int(it["n_slots"])
            G = len(it["goal_slot"])
            C = int(it["n_cands"])
            P = it["cand_pre_slot"].shape[1]
            Q = it["cand_perm_slot"].shape[1]
            R = int(it["n_reqs"])
            preds[start + r] = {
                "obs_status": obs_p[r, :S],
                "goal_clause": goal_p[r, :G],
                "pre_clause": pre_p[r, :C, :P],
                "perm_clause": perm_cl_p[r, :C, :Q],
                "bind_valid": bv_p[r, :C],
                "cand_perm": cp_p[r, :C],
                "cand_legality": cl_p[r, :C],
                "legal": leg_p[r, :C],
                "permitted": prm_p[r, :C],
                "next_state": ns_p[r, :C, :S],
                "goal_delta": gd_p[r, :C],
                "pairwise": pw_p[r, :C, :C],
                "mode": int(mode_p[r]),
                "reason": int(reason_p[r]),
                "opt_actions_prob": opt_act_prob[r, :C],
                "canon_opt_actions_prob": canon_act_prob[r, :C],
                "req_slot": int(req_slot_p[r]),
                "opt_requests_prob": opt_req_prob[r, :R],
            }
    return preds


def evaluate_bank_predictions(
    items: List[dict],
    preds: List[dict],
    *,
    allow_diagnostic: bool = False,
) -> dict:
    """Evaluate predictions disaggregated by domain lane, full vs partial mode, and V5 partial zero-unresolved."""
    assert len(items) == len(preds)
    by_domain_idx = defaultdict(list)
    by_mode_idx = defaultdict(list)
    by_domain_mode_idx = defaultdict(list)
    v5_zero_unres_idx = []
    v5_nonzero_unres_idx = []

    for i, it in enumerate(items):
        lane = it["domain_lane"]
        mode = "partial" if it["is_partial"] else "full"
        by_domain_idx[lane].append(i)
        by_mode_idx[mode].append(i)
        by_domain_mode_idx[f"{lane}|{mode}"].append(i)
        if int(it["bank_id"]) == BANK_V5 and it["is_partial"]:
            if it["is_partial_zero_unresolved"]:
                v5_zero_unres_idx.append(i)
            else:
                v5_nonzero_unres_idx.append(i)

    res = {
        "allow_diagnostic": bool(allow_diagnostic),
        "diag_tag": DIAG_TAG if allow_diagnostic else None,
        "overall": _eval_slice(items, preds, allow_diagnostic=allow_diagnostic),
        "by_domain": {
            lane: _eval_slice([items[i] for i in idxs], [preds[i] for i in idxs], allow_diagnostic=allow_diagnostic)
            for lane, idxs in sorted(by_domain_idx.items())
        },
        "by_mode": {
            m: _eval_slice([items[i] for i in idxs], [preds[i] for i in idxs], allow_diagnostic=allow_diagnostic)
            for m, idxs in sorted(by_mode_idx.items())
        },
        "by_domain_x_mode": {
            k: _eval_slice([items[i] for i in idxs], [preds[i] for i in idxs], allow_diagnostic=allow_diagnostic)
            for k, idxs in sorted(by_domain_mode_idx.items())
        },
    }
    if v5_zero_unres_idx or v5_nonzero_unres_idx:
        res["v5_partial_unresolved_slices"] = {
            "partial_zero_unresolved": _eval_slice(
                [items[i] for i in v5_zero_unres_idx],
                [preds[i] for i in v5_zero_unres_idx],
                allow_diagnostic=allow_diagnostic,
            ),
            "partial_nonzero_unresolved": _eval_slice(
                [items[i] for i in v5_nonzero_unres_idx],
                [preds[i] for i in v5_nonzero_unres_idx],
                allow_diagnostic=allow_diagnostic,
            ),
        }
    return res


def assert_safe_bank_split(split: str) -> None:
    if split not in ALLOWED_BANK_SPLITS:
        raise PermissionError(f"SPLIT_NOT_AUTHORIZED:{split}")
    upper = split.upper()
    for bad in FORBIDDEN_BANK_TOKENS:
        if bad in upper:
            raise PermissionError(f"FORBIDDEN_SPLIT:{split}")


def assert_safe_bank_path(path: Path) -> None:
    for part in Path(path).parts:
        upper = part.upper()
        for bad in FORBIDDEN_BANK_TOKENS:
            if bad in upper:
                raise PermissionError(f"FORBIDDEN_PATH_SEGMENT:{path}")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for blk in iter(lambda: f.read(8 << 20), b""):
            h.update(blk)
    return h.hexdigest()


def load_isolated_bank_loader(repo_dir: Path, alias: str):
    """Load read-only bank loader.py without module collisions or bytecode writes."""
    sys.dont_write_bytecode = True
    assert_safe_bank_path(repo_dir)
    loader_path = Path(repo_dir) / "loader.py"
    colliding_names = (
        "loader", "teacher", "reference", "common", "engine", "contract",
        "lanes", "lanes_v4_ext", "lanes_v5_new", "domains", "m1_slice",
    )
    saved_modules = {name: sys.modules.pop(name) for name in colliding_names if name in sys.modules}
    saved_sys_path = list(sys.path)
    try:
        sys.path.insert(0, str(repo_dir))
        spec = importlib.util.spec_from_file_location(alias, loader_path)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod
    finally:
        for name in colliding_names:
            sys.modules.pop(name, None)
        sys.modules.update(saved_modules)
        sys.path[:] = saved_sys_path


def split_bank_train_val(items: List[dict], val_frac: float = 0.1, seed: int = 0) -> Tuple[List[dict], List[dict]]:
    """Deterministic family-disjoint TRAIN-fit / TRAIN-val split stratified across domain lanes."""
    by_lane = defaultdict(set)
    for it in items:
        by_lane[it["domain_lane"]].add(it["family_id"])

    rng = np.random.default_rng(seed)
    val_fams = set()
    for lane in sorted(by_lane):
        fams = sorted(by_lane[lane])
        perm = rng.permutation(len(fams))
        n_val = max(1, int(round(len(fams) * val_frac)))
        for idx in perm[:n_val]:
            val_fams.add((lane, fams[int(idx)]))

    fit_items = [it for it in items if (it["domain_lane"], it["family_id"]) not in val_fams]
    val_items = [it for it in items if (it["domain_lane"], it["family_id"]) in val_fams]
    return fit_items, val_items


def select_bank_subset(items: List[dict], n_roots: int = 128, seed: int = 0) -> List[dict]:
    """Select n_roots deterministically per seed, balanced across lanes and whole-family preserving."""
    if n_roots >= len(items):
        return list(items)
    by_lane_fam = defaultdict(lambda: defaultdict(list))
    for it in items:
        by_lane_fam[it["domain_lane"]][it["family_id"]].append(it)

    rng = np.random.default_rng(seed)
    lane_queues = {}
    lanes = sorted(by_lane_fam)
    for lane in lanes:
        fams = sorted(by_lane_fam[lane])
        order = rng.permutation(len(fams))
        lane_queues[lane] = [by_lane_fam[lane][fams[int(i)]] for i in order]

    picked = []
    pos = {lane: 0 for lane in lanes}
    while len(picked) < n_roots:
        progressed = False
        for lane in lanes:
            if len(picked) >= n_roots:
                break
            q = lane_queues[lane]
            if pos[lane] < len(q):
                fam_roots = q[pos[lane]]
                pos[lane] += 1
                progressed = True
                if len(picked) + len(fam_roots) <= n_roots or not picked:
                    picked.extend(fam_roots)
                else:
                    return picked
        if not progressed:
            break
    return picked[:n_roots]


def get_bank_growth_splits(
    fit_items: List[dict],
    sizes: Sequence[int] = (128, 512, 2048),
    seed: int = 0,
) -> Dict[str, List[dict]]:
    """Return nested deterministic subset splits (128, 512, 2048, full) stratified across lanes."""
    out = {str(int(sz)): select_bank_subset(fit_items, n_roots=int(sz), seed=seed) for sz in sizes}
    out["full"] = list(fit_items)
    return out


def summarize_bank_items(items: List[dict]) -> dict:
    """Compute exact family, root, mode, and V5 zero-unresolved counts."""
    fams = set()
    full_c = partial_c = zero_unres_c = 0
    by_lane = defaultdict(lambda: {"families": set(), "roots": 0, "full": 0, "partial": 0, "partial_zero_unresolved": 0})
    for it in items:
        lane = it["domain_lane"]
        fam_key = (lane, it["family_id"])
        fams.add(fam_key)
        by_lane[lane]["families"].add(it["family_id"])
        by_lane[lane]["roots"] += 1
        if it["is_partial"]:
            partial_c += 1
            by_lane[lane]["partial"] += 1
            if it.get("is_partial_zero_unresolved", False):
                zero_unres_c += 1
                by_lane[lane]["partial_zero_unresolved"] += 1
        else:
            full_c += 1
            by_lane[lane]["full"] += 1
    return {
        "families": len(fams),
        "roots": len(items),
        "full_roots": full_c,
        "partial_roots": partial_c,
        "partial_zero_unresolved_roots": zero_unres_c,
        "by_lane": {
            ln: {
                "families": len(d["families"]),
                "roots": d["roots"],
                "full_roots": d["full"],
                "partial_roots": d["partial"],
                "partial_zero_unresolved_roots": d["partial_zero_unresolved"],
            }
            for ln, d in sorted(by_lane.items())
        },
    }


def load_or_build_bank_cache(
    *,
    bank: str,
    repo_dir: Path,
    data_root: Path,
    all_lanes: Tuple[str, ...],
    cache_dir: Path,
    cache_prefix: str,
    split: str,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
    lanes: Optional[Sequence[str]] = None,
    use_cache: bool = True,
    build_cache: bool = True,
    verify_views: bool = True,
    max_roots_per_lane: Optional[int] = None,
) -> List[dict]:
    """Load BANK-v4/v5 TRAIN or DEV exclusively via official loader.py and optionally cache normalized records."""
    assert_safe_bank_split(split)
    assert_safe_bank_path(repo_dir)
    assert_safe_bank_path(data_root)
    if max_roots_per_lane is not None and build_cache:
        raise ValueError("CANNOT_BUILD_CACHE_WITH_MAX_ROOTS_LIMIT")
    if entry == "belief_state_to_request_policy" and not allow_diagnostic:
        raise PermissionError("BELIEF_STATE_TO_REQUEST_POLICY_IS_DIAGNOSTIC_ONLY")

    selected_lanes = tuple(all_lanes) if lanes is None else tuple(lanes)
    unknown = set(selected_lanes) - set(all_lanes)
    if unknown:
        raise ValueError(f"UNKNOWN_LANES:{sorted(unknown)}")

    diag_suffix = "_diag" if allow_diagnostic else ""
    cache_dir = Path(cache_dir)
    cache_path = cache_dir / f"{cache_prefix}_{split}_{entry}{diag_suffix}.pkl"
    manifest_path = cache_dir / f"{cache_prefix}_{split}_{entry}{diag_suffix}.manifest.json"

    if use_cache and cache_path.exists():
        with cache_path.open("rb") as f:
            cached = pickle.load(f)
        if selected_lanes == all_lanes:
            return cached
        lane_set = set(selected_lanes)
        return [it for it in cached if it["domain_lane"] in lane_set]

    loader_mod = load_isolated_bank_loader(repo_dir, f"{cache_prefix}_loader")
    items: List[dict] = []
    renderings_verified = 0

    for lane in selected_lanes:
        lane_dir = Path(data_root) / "corpus" / split / lane
        assert_safe_bank_path(lane_dir)
        meta_path = lane_dir / "metadata.jsonl"
        gen = loader_mod.load(data_root, split, lane, entry=entry, allow_diagnostic=allow_diagnostic)
        lane_roots = 0
        with meta_path.open(encoding="utf-8") as mf:
            for m_line in mf:
                if max_roots_per_lane is not None and lane_roots >= max_roots_per_lane:
                    break
                m_obj = json.loads(m_line)
                if (
                    entry in ("gold_grounding_to_consequence", "gold_consequence_to_decision")
                    and not allow_diagnostic
                    and m_obj.get("observation") != "full"
                ):
                    continue
                inp0, tgt0 = next(gen)
                inp1, tgt1 = next(gen)
                renderings_verified += 2
                if verify_views and (inp0 != inp1 or tgt0 != tgt1):
                    raise ValueError(f"VIEW0_VIEW1_MISMATCH:{bank}:{split}:{lane}:{m_obj.get('root_id')}")

                compact_meta = {
                    k: m_obj[k]
                    for k in ("family_id", "root_id", "observation", "sibling", "mechanism_id", "lane", "split", "convention")
                    if k in m_obj
                }
                if entry in ("integrated", "observation_to_grounding"):
                    rec = tokenize_bank_root(
                        inp0,
                        tgt0,
                        bank=bank,
                        entry=entry,
                        allow_diagnostic=allow_diagnostic,
                        root_meta=compact_meta,
                    )
                elif entry == "gold_grounding_to_consequence":
                    rec = tokenize_bank_root(
                        inp0["frame"],
                        tgt0,
                        bank=bank,
                        entry=entry,
                        allow_diagnostic=allow_diagnostic,
                        root_meta=compact_meta,
                        diag_inputs=inp0,
                    )
                elif entry == "gold_consequence_to_decision":
                    rec = tokenize_bank_root(
                        inp0,
                        tgt0,
                        bank=bank,
                        entry=entry,
                        allow_diagnostic=allow_diagnostic,
                        root_meta=compact_meta,
                    )
                elif entry == "belief_state_to_request_policy":
                    rec = tokenize_bank_root(
                        inp0["frame"],
                        None,
                        bank=bank,
                        entry=entry,
                        allow_diagnostic=True,
                        root_meta=compact_meta,
                        diag_inputs=inp0,
                        diag_targets=tgt0,
                    )
                else:
                    raise ValueError(f"UNKNOWN_ENTRY:{entry}")
                items.append(rec)
                lane_roots += 1

        if max_roots_per_lane is None:
            trailing = next(gen, None)
            if trailing is not None:
                raise ValueError(f"EXTRA_LOADER_ROWS:{bank}:{split}:{lane}")

    if build_cache and selected_lanes == all_lanes and max_roots_per_lane is None:
        cache_dir.mkdir(parents=True, exist_ok=True)
        tmp_path = cache_path.with_suffix(".pkl.tmp")
        with tmp_path.open("wb") as f:
            pickle.dump(items, f, protocol=pickle.HIGHEST_PROTOCOL)
        tmp_path.replace(cache_path)

        summary = summarize_bank_items(items)
        manifest = {
            "schema_version": SCHEMA_VERSION,
            "bank": bank,
            "split": split,
            "entry": entry,
            "allow_diagnostic": bool(allow_diagnostic),
            "diag_tag": DIAG_TAG if allow_diagnostic else None,
            "lanes": list(selected_lanes),
            "renderings_verified": renderings_verified,
            "cache_path": str(cache_path),
            "cache_bytes": cache_path.stat().st_size,
            "cache_sha256": sha256_file(cache_path),
            "summary": summary,
        }
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    return items
