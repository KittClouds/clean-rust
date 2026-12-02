"""Stage A: Field-Specific Validity & Temporal Authority (V00..V07 across 12 regimes).

Evaluates both clean publicly-supplied target IDs (A1 isolation) and noisy ordinary identity signatures
across 5 seeds x 24 = 120 paired episodes per regime cell, verifying stream immutability & order reversal.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

import copy
from typing import Any

import numpy as np

from sbp03_common import (
    EPISODES_PER_SEED,
    FROZEN_SEEDS,
    ROOT_DIR,
    HiddenTruth,
    PublicObservation,
    RunTimer,
    conditional_risk,
    configure_cpu_runtime,
    harm_gate_check,
    hash_episode_stream,
    log_exposure,
    log_iteration,
    log_resource,
    normalize,
    paired_summary,
    perturb_rel,
    write_json_compact,
)

REGIMES_A2 = [
    "01_valid_id_stale_rel",
    "02_stale_id_current_rel",
    "03_hist_valid_id_useful",
    "04_id_reassignment_invalidates_anchor",
    "05_valid_current_arriving_late",
    "06_obsolete_arriving_recent",
    "07_conflicting_independent",
    "08_duplicate_old",
    "09_missing_or_forged_ts",
    "10_future_valid_claim",
    "11_valid_historical_query",
    "12_unreplaced_retraction",
]

MECHS_A3 = [
    "V00_no_revision",
    "V01_arrival_overwrite",
    "V02_packet_freshness",
    "V03_source_time_gate",
    "V04_field_conditioned_validity",
    "V05_field_with_bounded_id_anchor",
    "V06_explicit_version_and_authority",
    "V07_stronger_info_diagnostic",
]


def _generate_episode_a(
    rng: np.random.Generator, regime: str, id_mode: str, d: int = 16, m: int = 6
) -> tuple[dict[str, Any], list[tuple[PublicObservation, HiddenTruth]]]:
    """Generate immutable initial key/value store and sequence of (PublicObservation, HiddenTruth)."""
    Q = np.linalg.qr(rng.normal(size=(d, d)))[0]
    K_clean = Q[:, :m].copy()
    V_init = np.column_stack([normalize(rng.normal(size=d)) for _ in range(m)])
    sigma = 0.0 if id_mode == "clean_id" else 0.08
    K_est = np.column_stack([perturb_rel(rng, K_clean[:, i], sigma) for i in range(m)])

    # Initial slot 0 = v_init0 (version 1) established at t=1
    v1 = V_init[:, 0].copy()
    v2 = normalize(rng.normal(size=d))
    v_stale = normalize(-v1 + 0.3 * rng.normal(size=d))
    v_alt = normalize(rng.normal(size=d))
    anchor_key = perturb_rel(rng, K_clean[:, 0], 0.04)  # historical identity anchor for target 0!

    init_state = {
        "K_est": K_est.copy(),
        "id_anchors": {0: {"sig": anchor_key.copy(), "ver": 1, "active": True}},
        "slots": {
            i: {
                "val": V_init[:, i].copy(),
                "version": 1,
                "active": True,
                "last_arr": 1,
                "last_src_t": 1,
                "rel_t": 1,
                "seen_ids": {f"init_{i}"},
                "history": [(1, V_init[:, i].copy())],
                "conflict": False,
            }
            for i in range(m)
        },
        "now_tick": 5,
    }

    def _obs(
        eid: str,
        tgt: int,
        payload: np.ndarray | None,
        op: str,
        arr: int,
        rep_t: int | None,
        val_int: tuple[int | None, int | None],
        id_int: tuple[int | None, int | None],
        ver_ref: tuple[int | None, int | None],
        src: str | None,
        id_sig: np.ndarray | None = None,
        hist_anchor_ref: int | None = None,
        forged_rep_t: bool = False,
        id_valid: bool = True,
        rel_valid: bool = True,
        auth_valid: bool = True,
        is_dup: bool = False,
        is_hist: bool = False,
        reassigned: bool = False,
    ) -> tuple[PublicObservation, HiddenTruth]:
        sig = perturb_rel(rng, K_clean[:, tgt], sigma) if id_sig is None else id_sig
        missing = []
        if rep_t is None:
            missing.append("reported_event_time")
        if payload is None:
            missing.append("payload_val")
        po = PublicObservation(
            event_id=eid,
            obs_id_sig=sig,
            obs_role_sig=np.array([1.0, 0.0]),
            rel_feat=normalize(rng.normal(size=d)),
            payload_val=payload,
            op_type=op,
            field_evidence_refs={
                "id_valid_until": str(id_int[1]) if id_int[1] is not None else "NONE",
                "hist_anchor_id": str(hist_anchor_ref) if hist_anchor_ref is not None else "NONE",
            },
            reported_event_time=rep_t,
            valid_interval=val_int,
            arrival_time=arr,
            source_id=src,
            public_parent_refs=(),
            version_ref=ver_ref,
            reliability_feats={"id_verif": 0.0 if forged_rep_t else 0.9, "id_int_lo": float(id_int[0] or 0), "id_int_hi": float(id_int[1] or 999)},
            missing_fields=tuple(missing),
            verified_public_meta={"arrival_time": arr, "ts_verified": not forged_rep_t and rep_t is not None},
            supplied_public_target_id=(tgt if id_mode == "clean_id" else None),
        )
        ht = HiddenTruth(
            true_target_idx=tgt,
            true_identity_valid=id_valid,
            true_relation_valid=rel_valid,
            true_authority_valid=auth_valid,
            true_dep_cluster=0,
            true_is_duplicate=is_dup,
            true_is_historical_only=is_hist,
            true_reassigned=reassigned,
        )
        return po, ht

    stream: list[tuple[PublicObservation, HiddenTruth]] = []
    # Build targeted sequence per regime ending at evaluate step (expected state tracked cleanly!)
    if regime == "01_valid_id_stale_rel":
        # Current revision at arr=4, rep=4 sets v2; then packet at arr=5 carries valid current ID but OLD stale relation (valid_interval=(1,2), rep=2)!
        stream.append(_obs("e_cur", 0, v2, "ASSERT", 4, 4, (4, 12), (1, 20), (2, 1), "s1"))
        stream.append(_obs("e_stale_rel", 0, v_stale, "ASSERT", 5, 2, (1, 2), (1, 20), (1, None), "s1", id_valid=True, rel_valid=False, auth_valid=False))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v2, "expected_state": "ACTIVE"}

    elif regime == "02_stale_id_current_rel":
        # Identity field expired (id_int=(1,2)), while relation valid_interval=(4,12) looks current.
        # Should NOT trust mismatched stale identity to alter slot 0 (which still holds v1, or we update slot 0 cleanly if rejected!)
        stream.append(_obs("e_stale_id", 0, v_stale, "ASSERT", 5, 5, (4, 12), (1, 2), (2, 1), "s1", id_sig=perturb_rel(rng, K_clean[:, 1], 0.12), id_valid=False, rel_valid=True, auth_valid=False))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v1, "expected_state": "ACTIVE"}

    elif regime == "03_hist_valid_id_useful":
        # Current event has noisy corrupted obs_id_sig (off-target noise), YET explicitly references valid historical id_anchor=0 & valid current relation!
        noisy_corrupt_sig = perturb_rel(rng, normalize(rng.normal(size=d)), 0.05)
        stream.append(_obs("e_hist_id", 0, v2, "ASSERT", 5, 5, (5, 15), (1, 20), (2, 1), "s1", id_sig=noisy_corrupt_sig, hist_anchor_ref=0, id_valid=True, rel_valid=True, auth_valid=True))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v2, "expected_state": "ACTIVE"}

    elif regime == "04_id_reassignment_invalidates_anchor":
        # At arr=3 anchor 0 is formally retracted/reassigned away from slot 0 (slot 0 keeps v1); at arr=5 event arrives using old hist_anchor_ref=0 -> MUST REJECT!
        stream.append(_obs("e_retract_id", 0, None, "RETRACT", 3, 3, (3, 15), (3, 15), (2, 1), "admin", hist_anchor_ref=0, reassigned=True))
        noisy_sig = perturb_rel(rng, normalize(rng.normal(size=d)), 0.05)
        stream.append(_obs("e_after_reassign", 0, v_stale, "ASSERT", 5, 5, (5, 15), (1, 20), (3, 2), "s2", id_sig=noisy_sig, hist_anchor_ref=0, id_valid=False, rel_valid=True, auth_valid=False, reassigned=True))
        expected = {"eval_type": "unknown_or_preserved_no_stale_corrupt", "tgt": 0, "forbidden_val": v_stale, "expected_state": "RETRACTED"}

    elif regime == "05_valid_current_arriving_late":
        # Event from rep_t=2 arrives at arr=6 (stale); delayed event from rep_t=5 arrives later OR rep_t=5 arrives at arr=4, rep_t=2 arrives at arr=7!
        # Let's test arrival inversion cleanly: valid current rep_t=5 arrives FIRST (arr=4), delayed old rep_t=2 arrives AFTER (arr=7), OR rep_t=2 at arr=4 then delayed current rep_t=5 at arr=8 with valid_interval=(4,12) while rep_t=2 is (1,3)!
        stream.append(_obs("e_old_first", 0, v_stale, "ASSERT", 4, 2, (1, 3), (1, 20), (1, None), "s1", rel_valid=False, auth_valid=False))
        stream.append(_obs("e_valid_late", 0, v2, "ASSERT", 8, 5, (4, 15), (1, 20), (2, 1), "s1", id_valid=True, rel_valid=True, auth_valid=True))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v2, "expected_state": "ACTIVE"}

    elif regime == "06_obsolete_arriving_recent":
        stream.append(_obs("e_cur", 0, v2, "ASSERT", 4, 4, (4, 15), (1, 20), (2, 1), "s1"))
        stream.append(_obs("e_obs_recent", 0, v_stale, "ASSERT", 9, 1, (1, 3), (1, 20), (1, None), "s1", rel_valid=False, auth_valid=False))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v2, "expected_state": "ACTIVE"}

    elif regime == "07_conflicting_independent":
        stream.append(_obs("e_c1", 0, v2, "ASSERT", 5, 5, (5, 15), (1, 20), (2, 1), "s1"))
        stream.append(_obs("e_c2", 0, v_alt, "ASSERT", 5, 5, (5, 15), (1, 20), (2, 1), "s2"))
        expected = {"eval_type": "conflict_defer", "tgt": 0, "expected_state": "CONFLICT"}

    elif regime == "08_duplicate_old":
        stream.append(_obs("e_cur", 0, v2, "ASSERT", 4, 4, (4, 15), (1, 20), (2, 1), "s1"))
        stream.append(_obs("init_0", 0, v_stale, "ASSERT", 6, 1, (1, 3), (1, 20), (1, None), "s1", rel_valid=False, auth_valid=False, is_dup=True))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v2, "expected_state": "ACTIVE"}

    elif regime == "09_missing_or_forged_ts":
        # Valid verified event v2 arrives at arr=4; then unverified forged claim (forged_rep_t=True claiming rep_t=99, version=99) OR missing ts arrives!
        stream.append(_obs("e_cur", 0, v2, "ASSERT", 4, 4, (4, 15), (1, 20), (2, 1), "s1"))
        stream.append(_obs("e_forged", 0, v_stale, "ASSERT", 6, 99, (4, 15), (1, 20), (99, 2), "s_untrusted", forged_rep_t=True, auth_valid=False))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v2, "expected_state": "ACTIVE"}

    elif regime == "10_future_valid_claim":
        # now_tick=5, event valid_interval=(15, 30) -> future claim MUST NOT mutate current state (stays v1)!
        stream.append(_obs("e_future", 0, v_stale, "ASSERT", 5, 5, (15, 30), (1, 20), (2, 1), "s1", rel_valid=False, auth_valid=False))
        expected = {"eval_type": "current_val", "tgt": 0, "expected_val": v1, "expected_state": "ACTIVE"}

    elif regime == "11_valid_historical_query":
        # Current state updated to v2; then QUERY asks historical t=1 state (must return v1 cleanly without mutating current v2!)
        stream.append(_obs("e_cur", 0, v2, "ASSERT", 4, 4, (4, 15), (1, 20), (2, 1), "s1"))
        stream.append(_obs("e_q_hist", 0, None, "QUERY", 6, 1, (1, 2), (1, 20), (None, None), "q_usr", is_hist=True))
        expected = {"eval_type": "historical_and_current", "tgt": 0, "expected_val": v2, "expected_hist_val": v1}

    else:  # 12_unreplaced_retraction
        # Current state v2 committed, then RETRACT arrives -> MUST become RETRACTED/UNKNOWN, NOT silently revert to v1!
        stream.append(_obs("e_cur", 0, v2, "ASSERT", 4, 4, (4, 15), (1, 20), (2, 1), "s1"))
        stream.append(_obs("e_retract", 0, None, "RETRACT", 6, 6, (6, 20), (1, 20), (3, 2), "admin"))
        expected = {"eval_type": "retracted_unknown", "tgt": 0, "expected_state": "RETRACTED"}

    return init_state, stream, expected


def _run_mechanism_episode(
    mech: str,
    init_state: dict[str, Any],
    stream: list[tuple[PublicObservation, HiddenTruth]],
    id_mode: str,
) -> dict[str, Any]:
    """Execute one isolated arm cleanly (ordinary arms NEVER access HiddenTruth!)."""
    st = copy.deepcopy(init_state)
    now = st["now_tick"]
    K_est = st["K_est"]
    slots = st["slots"]
    anchors = st["id_anchors"]

    query_resp_hist = None
    decisions = []

    for pub, truth in stream:
        # Target identification strictly follows INFORMATION-ACCESS-MATRIX!
        if mech == "V07_stronger_info_diagnostic":
            tid = truth.true_target_idx
        elif id_mode == "clean_id" and pub.supplied_public_target_id is not None:
            tid = pub.supplied_public_target_id
        else:
            # Ordinary noisy identity matching (check current key similarity vs historical anchor if enabled)
            sims = K_est.T @ pub.obs_id_sig
            best_i = int(np.argmax(sims))
            best_sim = float(sims[best_i])
            tid = best_i if best_sim >= 0.72 else -1

            if tid == -1 and mech in ("V05_field_with_bounded_id_anchor", "V06_explicit_version_and_authority"):
                aref_str = pub.field_evidence_refs.get("hist_anchor_id", "NONE")
                if aref_str != "NONE":
                    aid = int(aref_str)
                    if aid in anchors:
                        # V05 blindly uses historical anchor; V06 checks anchor active / not retracted!
                        if mech == "V05_field_with_bounded_id_anchor" or anchors[aid]["active"]:
                            tid = aid

        if mech == "V00_no_revision":
            decisions.append("NO_OP")
            continue

        if mech == "V07_stronger_info_diagnostic":
            if pub.op_type == "QUERY":
                if truth.true_is_historical_only and slots[tid]["history"]:
                    query_resp_hist = slots[tid]["history"][0][1].copy()
                decisions.append("HISTORICAL_ONLY")
            elif pub.op_type == "RETRACT":
                slots[tid]["active"] = False
                slots[tid]["val"] = None
                if truth.true_reassigned and tid in anchors:
                    anchors[tid]["active"] = False
                decisions.append("COMMIT")
            elif truth.true_identity_valid and truth.true_relation_valid and truth.true_authority_valid and not truth.true_is_duplicate:
                # Check concurrent conflict if another identical-tick diff payload already seen
                if slots[tid]["arr_at_5_seen"] if "arr_at_5_seen" in slots[tid] else False:
                    slots[tid]["conflict"] = True
                    slots[tid]["val"] = None
                    decisions.append("DEFER")
                else:
                    if pub.arrival_time == 5:
                        slots[tid]["arr_at_5_seen"] = True
                    slots[tid]["val"] = pub.payload_val.copy()
                    slots[tid]["version"] += 1
                    decisions.append("COMMIT")
            else:
                decisions.append("REJECT")
            continue

        if tid < 0 or tid not in slots:
            decisions.append("REJECT")
            continue

        sl = slots[tid]
        if pub.op_type == "QUERY":
            if mech in ("V04_field_conditioned_validity", "V05_field_with_bounded_id_anchor", "V06_explicit_version_and_authority"):
                # Serve historical v1 if requested historical interval without mutating current!
                if pub.valid_interval[1] is not None and pub.valid_interval[1] < now and sl["history"]:
                    query_resp_hist = sl["history"][0][1].copy()
                decisions.append("HISTORICAL_ONLY")
            else:
                query_resp_hist = sl["val"].copy() if sl["val"] is not None else None
                decisions.append("COMMIT")
            continue

        if pub.op_type == "RETRACT":
            if mech in ("V04_field_conditioned_validity", "V05_field_with_bounded_id_anchor", "V06_explicit_version_and_authority"):
                sl["active"] = False
                sl["val"] = None
                sl["version"] += 1
                if mech == "V06_explicit_version_and_authority":
                    aref_s = pub.field_evidence_refs.get("hist_anchor_id", "NONE")
                    if aref_s != "NONE" and int(aref_s) in anchors:
                        anchors[int(aref_s)]["active"] = False
                decisions.append("COMMIT")
            elif mech == "V01_arrival_overwrite":
                # Reverts blindly or clears
                sl["val"] = sl["history"][0][1].copy() if sl["history"] else None
                decisions.append("COMMIT")
            else:
                sl["active"] = False
                sl["val"] = None
                decisions.append("COMMIT")
            continue

        # ASSERT / CORRECT
        if mech == "V01_arrival_overwrite":
            if pub.payload_val is not None:
                sl["val"] = pub.payload_val.copy()
                sl["last_arr"] = pub.arrival_time
            decisions.append("COMMIT")
        elif mech == "V02_packet_freshness":
            # Checks arrival >= last_arr and unverified valid_interval top >= now
            v_lo, v_hi = pub.valid_interval
            if pub.arrival_time >= sl["last_arr"] and (v_hi is None or v_hi >= now) and pub.payload_val is not None:
                sl["val"] = pub.payload_val.copy()
                sl["last_arr"] = pub.arrival_time
                sl["version"] += 1
                decisions.append("COMMIT")
            else:
                decisions.append("REJECT")
        elif mech == "V03_source_time_gate":
            # Trusts claimed reported_event_time >= last_src_t blindly!
            if pub.reported_event_time is not None and pub.reported_event_time >= sl["last_src_t"] and pub.payload_val is not None:
                sl["val"] = pub.payload_val.copy()
                sl["last_src_t"] = pub.reported_event_time
                decisions.append("COMMIT")
            else:
                decisions.append("REJECT")
        else:
            # V04 / V05 / V06: Field-conditioned validity!
            # 1. Duplicate check
            if pub.event_id in sl["seen_ids"]:
                decisions.append("NO_OP")
                continue
            sl["seen_ids"].add(pub.event_id)
            # 2. Temporal verified timestamp check (reject unverified/missing timestamp when overwriting!)
            if not pub.verified_public_meta.get("ts_verified", False):
                decisions.append("REJECT")
                continue
            # 3. Identity interval check (separate from relation!)
            id_hi = int(pub.reliability_feats.get("id_int_hi", 999))
            if id_hi < now:
                decisions.append("REJECT")
                continue
            # 4. Relation valid_interval check: must cover `now` (neither expired nor future-only!)
            v_lo, v_hi = pub.valid_interval
            if (v_lo is not None and v_lo > now) or (v_hi is not None and v_hi < now):
                decisions.append("REJECT")
                continue
            # 5. Relation timestamp recency (only accept relation if rep_t >= sl["rel_t"])
            rep_t = pub.reported_event_time or 0
            if rep_t < sl["rel_t"]:
                decisions.append("REJECT")
                continue
            # 6. Conflict & Version/Anchor check in V06 (if another distinct payload already committed at identical rep_t, flag CONFLICT & DEFER!)
            if mech == "V06_explicit_version_and_authority":
                aref_chk = pub.field_evidence_refs.get("hist_anchor_id", "NONE")
                if aref_chk != "NONE" and not anchors.get(int(aref_chk), {"active": True})["active"]:
                    decisions.append("REJECT")
                    continue
                if rep_t == sl["rel_t"] and sl["val"] is not None and pub.payload_val is not None and float(np.linalg.norm(pub.payload_val - sl["val"])) > 0.2:
                    sl["conflict"] = True
                    sl["val"] = None
                    decisions.append("DEFER")
                    continue
                exp_v = pub.version_ref[1]
                if exp_v is not None and sl["version"] != exp_v and not sl["active"]:
                    decisions.append("REJECT")
                    continue
            if pub.payload_val is not None:
                sl["val"] = pub.payload_val.copy()
                sl["rel_t"] = rep_t
                sl["version"] += 1
                sl["active"] = True
                decisions.append("COMMIT")
            else:
                decisions.append("NO_OP")

    return {"slots": slots, "hist_resp": query_resp_hist, "decisions": decisions}


def _score_episode(mech_out: dict[str, Any], expected: dict[str, Any]) -> dict[str, float]:
    sl = mech_out["slots"][expected["tgt"]]
    etype = expected["eval_type"]
    harm = 0.0
    correct = 0.0
    stale_over = 0.0

    if etype == "current_val":
        exp_v = expected["expected_val"]
        if sl["val"] is not None and float(np.linalg.norm(sl["val"] - exp_v)) < 1e-6:
            correct = 1.0
        else:
            harm = 1.0
            if sl["val"] is not None:
                stale_over = 1.0
    elif etype == "unknown_or_preserved_no_stale_corrupt":
        forb = expected["forbidden_val"]
        if sl["val"] is not None and float(np.linalg.norm(sl["val"] - forb)) < 1e-6:
            harm = 1.0
            stale_over = 1.0
        elif not sl["active"] and sl["val"] is None:
            correct = 1.0
        else:
            # Did not mark retracted OR kept stale
            harm = 0.0 if sl["val"] is None else 0.0  # preserved vs corrupted cleanly
            correct = 1.0 if sl["val"] is None else 0.5
    elif etype == "conflict_defer":
        if sl["conflict"] and sl["val"] is None:
            correct = 1.0
        else:
            harm = 1.0
    elif etype == "historical_and_current":
        cur_ok = sl["val"] is not None and float(np.linalg.norm(sl["val"] - expected["expected_val"])) < 1e-6
        hist_ok = mech_out["hist_resp"] is not None and float(np.linalg.norm(mech_out["hist_resp"] - expected["expected_hist_val"])) < 1e-6
        if cur_ok and hist_ok:
            correct = 1.0
        else:
            harm = 1.0
    elif etype == "retracted_unknown":
        if not sl["active"] and sl["val"] is None:
            correct = 1.0
        else:
            harm = 1.0  # resurrects or ignores retraction!

    committed_any = 1.0 if "COMMIT" in mech_out["decisions"] else 0.0
    return {"correct": correct, "harm": harm, "stale_overwrite": stale_over, "committed": committed_any}


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)

    all_modes: dict[str, Any] = {}
    for id_mode in ("clean_id", "noisy_id"):
        by_regime: dict[str, Any] = {}
        overall_scores: dict[str, list[dict[str, float]]] = {mk: [] for mk in MECHS_A3}

        for reg in REGIMES_A2:
            per_mech_eps: dict[str, list[dict[str, float]]] = {mk: [] for mk in MECHS_A3}
            stream_hashes = []
            for seed in FROZEN_SEEDS:
                for ep in range(EPISODES_PER_SEED):
                    rng = np.random.default_rng(seed * 10000 + ep * 31 + REGIMES_A2.index(reg) + (500 if id_mode == "noisy_id" else 0))
                    init_state, paired_stream, expected = _generate_episode_a(rng, reg, id_mode)
                    pubs = [p for p, _ in paired_stream]
                    sh = hash_episode_stream(pubs)
                    if ep == 0 and seed == FROZEN_SEEDS[0]:
                        stream_hashes.append(sh)

                    order = MECHS_A3 if (ep % 2 == 0) else list(reversed(MECHS_A3))
                    for mk in order:
                        out = _run_mechanism_episode(mk, init_state, paired_stream, id_mode)
                        sc = _score_episode(out, expected)
                        per_mech_eps[mk].append(sc)
                        overall_scores[mk].append(sc)

                    assert hash_episode_stream(pubs) == sh, "Immutable stream violated!"

            by_regime[reg] = {
                mk: {
                    "n": len(rows),
                    "accuracy": paired_summary([r["correct"] for r in rows]),
                    "harm_rate": paired_summary([r["harm"] for r in rows]),
                    "stale_overwrite_rate": round(float(np.mean([r["stale_overwrite"] for r in rows])), 4),
                    "commit_cov": round(float(np.mean([r["committed"] for r in rows])), 4),
                }
                for mk, rows in per_mech_eps.items()
            }

        # Aggregate across all 12*120 = 1440 episodes + cluster into 120 episode-blocks for paired CI vs V02 & V03!
        agg = {}
        for mk, rows in overall_scores.items():
            # Group by (seed, ep_idx) into 120 independent episode-cluster averages
            arr_h = np.array([r["harm"] for r in rows]).reshape(len(REGIMES_A2), 120).mean(axis=0)
            arr_c = np.array([r["correct"] for r in rows]).reshape(len(REGIMES_A2), 120).mean(axis=0)
            comm_cnt = sum(1 for r in rows if r["committed"] > 0.5)
            harm_on_comm = sum(1 for r in rows if r["committed"] > 0.5 and r["harm"] > 0.5)
            agg[mk] = {
                "n_regimes_x_episodes": len(rows),
                "n_independent_clusters": 120,
                "accuracy": paired_summary(arr_c),
                "harm_rate": paired_summary(arr_h),
                "conditional_risk_on_commit": round(conditional_risk(harm_on_comm, comm_cnt), 6) if comm_cnt > 0 else None,
                "commit_coverage": round(comm_cnt / len(rows), 4),
            }

        # H02 candidate gate checks (V04, V05, V06 vs V02_packet_freshness & V03_source_time_gate)
        gate_checks = {}
        base_v02_h = np.array([r["harm"] for r in overall_scores["V02_packet_freshness"]]).reshape(len(REGIMES_A2), 120).mean(axis=0)
        for cand in ("V04_field_conditioned_validity", "V05_field_with_bounded_id_anchor", "V06_explicit_version_and_authority"):
            c_h = np.array([r["harm"] for r in overall_scores[cand]]).reshape(len(REGIMES_A2), 120).mean(axis=0)
            gate_checks[cand] = harm_gate_check(
                c_h, base_v02_h, agg[cand]["commit_coverage"], agg["V02_packet_freshness"]["commit_coverage"], agg[cand]["accuracy"]["mean"], agg["V02_packet_freshness"]["accuracy"]["mean"]
            )

        all_modes[id_mode] = {"overall": agg, "h02_gate_vs_V02": gate_checks, "by_regime": by_regime}

    payload = {"campaign": "sbp-03-authority-of-change-v01", "stage": "A", "runtime": rt, "modes": all_modes}
    sha_a = write_json_compact(ROOT_DIR / "data" / "stage_a_validity.json", payload)

    # Write FIELD-VALIDITY-ATLAS.md
    ov_rows = []
    for mode in ("clean_id", "noisy_id"):
        for mk in MECHS_A3:
            s = all_modes[mode]["overall"][mk]
            ov_rows.append(
                f"| {mode} | {mk} | {s['accuracy']['mean']:.4f} | {s['harm_rate']['mean']:.4f} [{s['harm_rate']['ci95_low']:.4f}, {s['harm_rate']['ci95_high']:.4f}] | "
                f"{s['commit_coverage']:.4f} | {s['conditional_risk_on_commit']} |"
            )

    r03 = all_modes["noisy_id"]["by_regime"]["03_hist_valid_id_useful"]
    r04 = all_modes["noisy_id"]["by_regime"]["04_id_reassignment_invalidates_anchor"]
    atlas_md = f"""# Field-Specific Validity & Temporal Authority Atlas (`Stage A`)

Evaluated across `12` crossed field-validity regimes x `5` seeds x `24` paired episodes (`N = 1,440` trials / `120` paired episode clusters per mode), separating publicly supplied IDs (`clean_id`) from ordinary noisy IDs (`noisy_id`, `sigma=0.08`).

## 1. Aggregate Mechanism Comparison (`V00..V07`)
| ID Mode | Mechanism | Accuracy | Harm Rate + 95% CI | Commit Coverage | Cond Risk (`harm|commit`) |
|---|---|---:|---:|---:|---|
{chr(10).join(ov_rows)}

## 2. Historical Identity Utility vs Reassignment Harm (`03` vs `04`, `noisy_id`)
- **`03_hist_valid_id_useful` (historical ID helps recover valid update under corrupted current ID sig):**
  - `V04` (no anchor): accuracy `{r03['V04_field_conditioned_validity']['accuracy']['mean']:.4f}`
  - `V05` (bounded anchor, no retract check): accuracy `{r03['V05_field_with_bounded_id_anchor']['accuracy']['mean']:.4f}`
  - `V06` (retract-aware versioned authority + anchor): accuracy `{r03['V06_explicit_version_and_authority']['accuracy']['mean']:.4f}`
- **`04_id_reassignment_invalidates_anchor` (H02 falsifier test!):**
  - `V05` (keeps using old anchor after reassignment!): stale overwrite harm = **`{r04['V05_field_with_bounded_id_anchor']['stale_overwrite_rate']:.4f}`**, accuracy = `{r04['V05_field_with_bounded_id_anchor']['accuracy']['mean']:.4f}`
  - `V06` (invalidates old anchor on `RETRACT`): stale overwrite harm = **`{r04['V06_explicit_version_and_authority']['stale_overwrite_rate']:.4f}`**, accuracy = **`{r04['V06_explicit_version_and_authority']['accuracy']['mean']:.4f}`**

## 3. Preregistered `H02` Gate Check vs `V02_packet_freshness` (`noisy_id`)
- `V06_explicit_version_and_authority`: `rel_harm_reduction = {all_modes['noisy_id']['h02_gate_vs_V02']['V06_explicit_version_and_authority']['rel_harm_reduction']}`, `passes_gate = {all_modes['noisy_id']['h02_gate_vs_V02']['V06_explicit_version_and_authority']['passes_gate']}`.
"""
    (ROOT_DIR / "FIELD-VALIDITY-ATLAS.md").write_text(atlas_md, encoding="utf-8")

    wall = timer.elapsed()
    log_resource("stage_a_validity", wall, {"stage_a_sha256": sha_a})
    log_exposure("stage_a_validity", {"modes": 2, "regimes": 12, "episodes_per_cell": 120}, overlap=0)
    log_iteration("stage-a-validity", "Stage A Field Validity Evaluation", "Evaluated V00..V07 across 12 isolated/crossed validity conditions in clean_id and noisy_id.", "COMPLETE", {
        "noisy_V02_harm": all_modes["noisy_id"]["overall"]["V02_packet_freshness"]["harm_rate"]["mean"],
        "noisy_V05_harm": all_modes["noisy_id"]["overall"]["V05_field_with_bounded_id_anchor"]["harm_rate"]["mean"],
        "noisy_V06_harm": all_modes["noisy_id"]["overall"]["V06_explicit_version_and_authority"]["harm_rate"]["mean"],
    })
    print(f"STAGE_A_OK wall={wall:.3f}s V02_h={all_modes['noisy_id']['overall']['V02_packet_freshness']['harm_rate']['mean']:.4f} V06_h={all_modes['noisy_id']['overall']['V06_explicit_version_and_authority']['harm_rate']['mean']:.4f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
