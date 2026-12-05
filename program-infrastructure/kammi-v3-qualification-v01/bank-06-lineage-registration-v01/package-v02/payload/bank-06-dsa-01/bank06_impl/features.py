"""De-leaked executable feature encoder + hard public-information firewall."""
from __future__ import annotations

import hashlib
import math
from typing import Any

import numpy as np

from .simulator import ACTION_FAMILIES, SUBMIT_LABELS, ActionChoice

# Explicit forbidden keys anywhere in input JSON dictionary tree
FORBIDDEN_KEY_SUBSTRINGS = (
    "true_",
    "oracle_",
    "world_template",
    "source_cluster",
    "partition_id",
    "exogenous_rng",
    "H_post",
    "EIG_",
    "posterior",
    "entropy",
    "VOI",
)

LENGTH_TIERS = {"short": 0.0, "medium": 0.5, "long": 1.0, "very_long": 1.0}
CHANNEL_STATUSES = {
    "available_structural": 0,
    "available_independent_op": 1,
    "available_human_budgeted": 2,
    "unavailable": 3,
    "exhausted": 4,
}
POS_STATUSES = {"missing": 0, "unsearched": 1, "unavailable": 2, "ambiguous": 3, "partial_keyword_hit": 4, "verified": 5, "refuted": 6}
OPP_STATUSES = {"unsearched": 0, "partial_admitted_only": 1, "head_sections_only": 2, "all_structural_headers_scanned": 3, "full_document_scanned": 4, "unavailable": 5}
ID_STATUSES = {"unsearched": 0, "resolved_exact": 1, "ambiguous": 2, "cross_document_alias_unresolved": 3, "missing": 4, "unavailable": 5, "verified": 6}
TEMP_STATUSES = {"unsearched": 0, "same_revision_current": 1, "cross_revision_historical": 2, "explicit_supersession_candidate": 3, "conditional_prospective": 4, "ambiguous": 5, "unavailable": 6, "verified": 7}

# Fixed dimension sizes (SAP v1.2)
D_NUM = 24
D_HIST = 48   # 4 steps x 12 dims (lossless 4-step history block!)
D_SURF = 16   # surface/alias hashed block (genuinely varies under P2a & Twin-B)
D_ACT = 16    # action family + arg + epistemic tag
D_POL = 6     # continuation policy (3) + horizon (3)
TOTAL_FEATURE_DIM = D_NUM + D_HIST + D_SURF + D_ACT + D_POL  # 110 dims


class FirewallViolationError(ValueError):
    """Raised immediately if any forbidden privileged or Bayes field enters executable features."""


def assert_public_firewall(obj: Any, path: str = "root") -> None:
    if isinstance(obj, dict):
        for k, v in obj.items():
            kl = k.lower()
            for bad in FORBIDDEN_KEY_SUBSTRINGS:
                if bad.lower() in kl:
                    raise FirewallViolationError(f"Forbidden key '{k}' detected at {path}")
            assert_public_firewall(v, f"{path}.{k}")
    elif isinstance(obj, list):
        for i, item in enumerate(obj):
            assert_public_firewall(item, f"{path}[{i}]")


def encode_public_features(
    public_dict: dict[str, Any],
    action: ActionChoice,
    policy_idx: int = 0,
    horizon_H: int = 3,
    ablate_zero_action: bool = False,
    ablate_zero_state: bool = False,
    ablate_zero_history: bool = False,
) -> np.ndarray:
    """
    Deterministic feature vector phi(H_t, S_t, a, pi, H) strictly obeying `public_state_schema_v1.1.json`.
    Total width = 110 floats (24 numeric + 48 lossless history + 16 surface + 16 action + 6 policy/horizon).
    """
    assert_public_firewall(public_dict)
    vec = np.zeros(TOTAL_FEATURE_DIM, dtype=np.float32)

    if not ablate_zero_state:
        s = public_dict["operational_state_S_t"]
        pq = public_dict["public_question"]
        pos0 = s["positive_support"][0]
        opp = s["opposition_search_status"]
        idb = s["identity_binding"]
        tmp = s["temporal_applicability"]
        vis = s["evidence_visibility"]
        ver = s["verification_availability"]
        rem = s["remaining_resources"]
        u7 = s["observable_uncertainty_indicators"]

        # 24 numeric/de-leaked dims
        num = np.array([
            float(pq["requires_cross_revision_check"]),
            float(pq["requires_identity_binding"]),
            POS_STATUSES[pos0["epistemic_status"]] / 6.0,
            OPP_STATUSES[opp["status"]] / 5.0,
            opp["headers_inspected"] / max(1.0, float(opp["headers_total"])),
            float(opp["tail_header_inspected"]),
            opp["tables_total"] / 3.0,
            opp["uninformative_heading_count"] / 3.0,
            float(opp["lexical_gap_warning"]),
            min(1.0, opp["opposition_cues_seen"] / 3.0),
            ID_STATUSES[idb["status"]] / 6.0,
            idb["candidate_operation_count"] / 4.0,
            float(idb["cross_doc_checked"]),
            TEMP_STATUSES[tmp["status"]] / 7.0,
            tmp["observed_revision_gap"] / 3.0,
            float(tmp["supersession_cues_seen"]),
            LENGTH_TIERS[vis["doc_length_tier"]],
            math.log1p(vis["known_total_tokens"]) / 10.0,
            CHANNEL_STATUSES[ver["channel_status"]] / 4.0,
            min(1.0, rem["tokens_budget"] / 4.0),
            min(1.0, rem["verification_units"] / 3.0),
            u7["unsearched_header_fraction"],
            u7["unresolved_slot_fraction"],
            u7["conflicting_cue_ratio"],
        ], dtype=np.float32)
        vec[:D_NUM] = num

        # 16 surface-token hashed dims (non-vacuous P2a/Twin-B signal)
        surf = np.zeros(D_SURF, dtype=np.float32)
        for tok in idb["alias_surface_tokens"]:
            h = hashlib.sha256(tok.encode("utf-8")).digest()
            slot = h[0] % D_SURF
            sign = 1.0 if (h[1] & 1) == 0 else -1.0
            surf[slot] += sign
        norm = float(np.linalg.norm(surf))
        if norm > 0:
            surf /= norm
        vec[D_NUM + D_HIST : D_NUM + D_HIST + D_SURF] = surf

    if not ablate_zero_history and not ablate_zero_state:
        hist = public_dict["history_H_t"]
        # Last 4 steps padded cleanly so distinct <=4-step trajectories are strictly lossless
        recent = hist[-4:]
        h_vec = np.zeros(D_HIST, dtype=np.float32)
        for slot_idx, ev in enumerate(recent):
            base = slot_idx * 12
            if ev["action_id"] in ACTION_FAMILIES:
                h_vec[base + ACTION_FAMILIES.index(ev["action_id"])] = 1.0
            h_vec[base + 8] = 1.0 if ev.get("new_evidence_found", False) else 0.0
            h_vec[base + 9] = 1.0 if ev.get("cue_found", False) else 0.0
            h_vec[base + 10] = 1.0 if ev.get("channel_blocked", False) else 0.0
            step_tok = sum(ev.get("resource_spent", {}).values())
            h_vec[base + 11] = math.log1p(step_tok) / 10.0
        vec[D_NUM : D_NUM + D_HIST] = h_vec

    if not ablate_zero_action:
        a_vec = np.zeros(D_ACT, dtype=np.float32)
        if action.action_id in ACTION_FAMILIES:
            a_vec[ACTION_FAMILIES.index(action.action_id)] = 1.0
        if action.action_id == "A8_SubmitOperationalDisposition" and action.arg in SUBMIT_LABELS:
            a_vec[8 + SUBMIT_LABELS.index(action.arg)] = 1.0
        tags = public_dict["operational_state_S_t"]["legal_action_constraints"]["epistemic_admissibility_tags"]
        key = f"A8:{action.arg}"
        if key in tags:
            a_vec[12] = 1.0 if tags[key] == "epistemically_justified" else 0.0
            a_vec[13] = 1.0 if tags[key] == "premature_unverified" else 0.0
        vec[D_NUM + D_HIST + D_SURF : D_NUM + D_HIST + D_SURF + D_ACT] = a_vec

    p_vec = np.zeros(D_POL, dtype=np.float32)
    p_vec[policy_idx % 3] = 1.0
    h_map = {1: 3, 3: 4, 6: 5}
    p_vec[h_map.get(horizon_H, 4)] = 1.0
    vec[D_NUM + D_HIST + D_SURF + D_ACT :] = p_vec
    return vec
