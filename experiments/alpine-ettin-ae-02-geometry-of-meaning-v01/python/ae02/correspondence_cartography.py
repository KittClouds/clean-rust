"""AE-02B Correspondence Cartography:
1. Reproduce select_l0_0029 historical AF06/AF07 witness against immutable AE-01 checkpoint.
2. Instrument boundaries B0..B11 with tensor norms, L2/Linf deltas, causal substitutions, and probes.
3. Audit AE01Vocabulary 64-bucket nonce hashing collisions across open AE-01 datasets.
"""

from __future__ import annotations

import copy
import json
from collections import defaultdict
from pathlib import Path
from typing import Any, Dict, List, Mapping, Tuple

import torch
import torch.nn.functional as F

from .common import AE01_BANK, AE02A_ROOT, AE02_ROOT, ensure_ae01_python_on_path, load_jsonl

ensure_ae01_python_on_path()
from ae01.run_a4_a5_integrity_continuity import load_trained_specimen  # noqa: E402
from ae01.vocab_and_encoding import AE01Vocabulary, collate_episode_batch  # noqa: E402


def _delta_stats(a: torch.Tensor, b: torch.Tensor) -> Dict[str, float]:
    diff = (a.float() - b.float()).abs()
    denom = float(a.float().norm().item())
    l2 = float((a.float() - b.float()).norm().item())
    cos = 1.0
    if a.numel() > 1 and a.float().norm().item() > 1e-8 and b.float().norm().item() > 1e-8:
        cos = float(F.cosine_similarity(a.float().reshape(1, -1), b.float().reshape(1, -1)).item())
    return {
        "l2_diff": round(l2, 6),
        "rel_l2_diff": round(l2 / max(1e-8, denom), 6),
        "linf_diff": round(float(diff.max().item()), 6),
        "cosine_sim": round(cos, 6),
        "norm_a": round(denom, 6),
        "norm_b": round(float(b.float().norm().item()), 6),
    }


def _build_matched_witness_pair() -> Tuple[Dict[str, Any], Dict[str, Any], Dict[str, Any]]:
    pkt_manifest = json.loads(
        (AE02A_ROOT / "manifests" / "LACEY-COUNTEREXAMPLE-PACKETS-RECONCILED.json").read_text(encoding="utf-8")
    )
    pkt = next(p for p in pkt_manifest["packets"] if "SEMANTIC-CORRESPONDENCE" in p["counterexample_id"])
    wd = pkt["world_definition"]
    q = pkt["query"]
    ep_orig = {
        "episode_id": wd["episode_id"],
        "level": wd["level"],
        "n_containers": wd["n_containers"],
        "containers_meta": wd["containers_meta"],
        "nonce_verbs": wd["nonce_verbs"],
        "support_events": pkt["lawful_experience_prefix_original"],
        "query": q,
    }
    ep_cf = {
        "episode_id": f"{wd['episode_id']}__permuted_correspondence",
        "level": wd["level"],
        "n_containers": wd["n_containers"],
        "containers_meta": wd["containers_meta"],
        "nonce_verbs": wd["nonce_verbs"],
        "support_events": pkt["lawful_experience_prefix_permuted_correspondence"],
        "query": q,
    }
    return pkt, ep_orig, ep_cf


@torch.no_grad()
def trace_b0_to_b11(rid: str, ep_a: Mapping[str, Any], ep_b: Mapping[str, Any]) -> Dict[str, Any]:
    spec, _ = load_trained_specimen(rid, device="cpu")
    vocab = AE01Vocabulary()
    batch_a = collate_episode_batch([ep_a], vocab=vocab, mode=spec.config.diagnostic_mode, include_targets=False, device="cpu")
    batch_b = collate_episode_batch([ep_b], vocab=vocab, mode=spec.config.diagnostic_mode, include_targets=False, device="cpu")

    boundaries: Dict[str, Any] = {}

    # B0: Raw text & tokenization
    s_toks_a = batch_a["support_tokens"][0]
    s_toks_b = batch_b["support_tokens"][0]
    q_toks_a = batch_a["query_tokens"][0]
    q_toks_b = batch_b["query_tokens"][0]
    boundaries["B0_tokenization"] = {
        "support_tokens_equal": bool(torch.equal(s_toks_a, s_toks_b)),
        "support_token_diffs": int((s_toks_a != s_toks_b).sum().item()),
        "query_tokens_equal": bool(torch.equal(q_toks_a, q_toks_b)),
        "note": "Identical prompt tokens in query and support (differ only in event_marker_id if episode_id changed; outputs check final_obs).",
    }

    # B1 / B2: Lexical bucket collisions for nonce verbs & containers in this episode
    nonce_buckets = {v: vocab.token_id(v, mode="D0_RAW") for v in ep_a["nonce_verbs"]}
    surf_buckets = {cm["surface"]: vocab.token_id(cm["surface"], mode="D0_RAW") for cm in ep_a["containers_meta"]}
    all_ep_tokens = list(nonce_buckets.values()) + list(surf_buckets.values())
    boundaries["B1_B2_lexical_identity"] = {
        "nonce_verb_token_ids": nonce_buckets,
        "container_surface_token_ids": surf_buckets,
        "within_episode_bucket_collision": len(all_ep_tokens) != len(set(all_ep_tokens)),
        "episode_local_verb_addressing": "NONE (open 64-bucket stateless blake2b hash)",
    }

    # B3 & B4: Participant/role & initial state
    boundaries["B3_participant_and_role"] = _delta_stats(batch_a["role_ids"].float(), batch_b["role_ids"].float())
    boundaries["B4_initial_state"] = _delta_stats(
        batch_a["support_initial_obs"].float(), batch_b["support_initial_obs"].float()
    )

    # B5: Observed final_obs & transition slots BEFORE pooling
    fin_a = batch_a["support_final_obs"].float()
    fin_b = batch_b["support_final_obs"].float()
    boundaries["B5_observed_final_obs"] = _delta_stats(fin_a, fin_b)

    x_sup_a, sup_slots_a, lctx_a, _ = spec.encoder.encode_all_support_steps(batch_a)
    x_sup_b, sup_slots_b, lctx_b, _ = spec.encoder.encode_all_support_steps(batch_b)
    boundaries["B5b_per_step_trans_slots_before_pool"] = _delta_stats(sup_slots_a, sup_slots_b)

    # B6: Support fusion (x_sup = sup_fuse([txt_vec, init_pool, trans_pool, a_vec]))
    boundaries["B6_per_step_x_sup_after_sup_fuse"] = _delta_stats(x_sup_a, x_sup_b)
    boundaries["B6b_sum_of_x_sup_across_steps"] = _delta_stats(x_sup_a.sum(dim=1), x_sup_b.sum(dim=1))

    # Inspect individual support step norms & components at B6 for swap steps
    step_diffs = []
    for s in range(x_sup_a.shape[1]):
        st = _delta_stats(x_sup_a[0, s], x_sup_b[0, s])
        st["step"] = s
        st["prompt"] = ep_a["support_events"][s]["prompt_text"]
        st["final_a"] = ep_a["support_events"][s]["final_obs"]
        st["final_b"] = ep_b["support_events"][s]["final_obs"]
        step_diffs.append(st)
    boundaries["B6c_per_step_details"] = step_diffs

    # B7 & B8: Run support steps through memory/plastic host -> compare e_state & d_state
    e_a, d_a = spec._init_episode_states(1, torch.device("cpu"))
    e_b, d_b = spec._init_episode_states(1, torch.device("cpu"))
    S = x_sup_a.shape[1]
    ctx_a = dict(batch_a)
    ctx_b = dict(batch_b)
    m_one = torch.ones((1,), dtype=torch.float32)
    for s in range(S):
        e_a, d_a = spec._support_step_differentiable(e_a, d_a, x_sup_a[:, s], sup_slots_a[:, s], lctx_a, ctx_a, s, m_one)
        e_b, d_b = spec._support_step_differentiable(e_b, d_b, x_sup_b[:, s], sup_slots_b[:, s], lctx_b, ctx_b, s, m_one)

    boundaries["B7_B8_acquired_e_state"] = {k: _delta_stats(e_a[k], e_b[k]) for k in e_a}
    boundaries["B7_B8_dev_d_state"] = {k: _delta_stats(d_a[k], d_b[k]) for k in d_a}

    # B9: Query-conditioned memory read
    qv_a, qs_a, ql_a = spec.encoder.encode_query(batch_a)
    qv_b, qs_b, ql_b = spec.encoder.encode_query(batch_b)
    er_a, _, _ = spec._query_readout_differentiable(e_a, d_a, qv_a, qs_a, ql_a, batch_a)
    er_b, _, _ = spec._query_readout_differentiable(e_b, d_b, qv_b, qs_b, ql_b, batch_b)
    boundaries["B9_query_read_e_read"] = _delta_stats(er_a, er_b)
    boundaries["B9b_query_vector_q_vec"] = _delta_stats(qv_a, qv_b)

    # B10 & B11: SharedPredictionHeads & final execution
    preds_a = spec.heads(er_a, qv_a, qs_a, batch_a["query_container_mask"])
    preds_b = spec.heads(er_b, qv_b, qs_b, batch_b["query_container_mask"])
    nc = int(ep_a["n_containers"])
    wlog_a = preds_a["world_logits"][0, :nc]
    wlog_b = preds_b["world_logits"][0, :nc]
    boundaries["B10_B11_world_logits"] = _delta_stats(wlog_a, wlog_b)
    boundaries["B11_predictions"] = {
        "argmax_a": wlog_a.argmax(dim=-1).tolist(),
        "argmax_b": wlog_b.argmax(dim=-1).tolist(),
        "max_prob_a": round(float(torch.softmax(wlog_a, dim=-1).max().item()), 6),
        "max_prob_b": round(float(torch.softmax(wlog_b, dim=-1).max().item()), 6),
    }

    # CAUSAL AMPLIFICATION INTERVENTION TEST:
    # Amplify ONLY the state delta `(e_b - e_a)` and `(er_b - er_a)` by gamma in {1, 5, 20, 100}
    # to measure whether B8/B9 direction carries directional signal that readout attenuates vs pure noise!
    amp_sweep = []
    for gamma in (1.0, 5.0, 20.0, 100.0):
        e_amp = {k: e_a[k] + gamma * (e_b[k] - e_a[k]) for k in e_a}
        d_amp = {k: d_a[k] + gamma * (d_b[k] - d_a[k]) for k in d_a}
        er_amp, _, _ = spec._query_readout_differentiable(e_amp, d_amp, qv_b, qs_b, ql_b, batch_b)
        p_amp = spec.heads(er_amp, qv_b, qs_b, batch_b["query_container_mask"])["world_logits"][0, :nc]
        amp_sweep.append({
            "gamma": gamma,
            "argmax": p_amp.argmax(dim=-1).tolist(),
            "max_logit_diff_vs_a": round(float((p_amp - wlog_a).abs().max().item()), 6),
        })
    boundaries["B8_B9_causal_delta_amplification_probe"] = amp_sweep

    # Diagnostic summary across boundaries
    return {
        "specimen": rid,
        "boundaries": boundaries,
    }


def audit_tokenizer_collisions() -> Dict[str, Any]:
    """Audit how often distinct words within an episode collide inside AE01Vocabulary's 64 nonce buckets."""
    vocab = AE01Vocabulary()
    splits = [
        ("AE01-DEV", load_jsonl(AE01_BANK / "populations" / "ae_dev.jsonl")),
        ("AE01-SELECT", load_jsonl(AE01_BANK / "populations" / "ae_select.jsonl")),
        ("AE01-CONFIRM_EXPOSED", load_jsonl(AE01_BANK / "populations" / "confirm_custody" / "ae_confirm.jsonl")),
    ]
    out: Dict[str, Any] = {"n_nonce_buckets": vocab.n_nonce_buckets, "by_split": {}}
    for name, eps in splits:
        verb_coll_eps = 0
        surf_coll_eps = 0
        any_coll_eps = 0
        sample_coll = []
        for ep in eps:
            v_ids = [vocab.token_id(v, mode="D0_RAW") for v in ep["nonce_verbs"]]
            s_names = sorted({cm["surface"] for cm in ep["containers_meta"]})
            s_ids = [vocab.token_id(s, mode="D0_RAW") for s in s_names]
            vc = len(v_ids) != len(set(v_ids))
            sc = len(s_ids) != len(set(s_ids))
            ac = len(v_ids + s_ids) != len(set(v_ids + s_ids))
            verb_coll_eps += int(vc)
            surf_coll_eps += int(sc)
            any_coll_eps += int(ac)
            if vc and len(sample_coll) < 5:
                sample_coll.append({"episode_id": ep["episode_id"], "verbs": dict(zip(ep["nonce_verbs"], v_ids))})
        out["by_split"][name] = {
            "total_episodes": len(eps),
            "verb_verb_collision_episodes": verb_coll_eps,
            "verb_verb_collision_rate": round(verb_coll_eps / max(1, len(eps)), 4),
            "surface_surface_collision_episodes": surf_coll_eps,
            "any_within_episode_bucket_collision": any_coll_eps,
            "sample_verb_collisions": sample_coll,
        }
    return out


def main() -> None:
    pkt, ep_orig, ep_cf = _build_matched_witness_pair()

    # Check both identical event_ids AND counterfactual event_ids on original checkpoint
    replay_targets = [
        "S4_PLASTIC_CTM__S4-GUARDED__W64_T4__soft_sink__typed_role_slots__D0_RAW__s20261207",
        "S4_PLASTIC_CTM__S4-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_SEAM__STANDARD__W64_T4__soft_sink__typed_role_slots__D0_RAW__s20261207",
        "S2_CMM__STANDARD__W64_T4__soft_sink__typed_role_slots__D0_RAW__s20261207",
        "S1_GRU__STANDARD__W64_T4__soft_sink__typed_role_slots__D0_RAW__s20261207",
    ]
    traces = [trace_b0_to_b11(rid, ep_orig, ep_cf) for rid in replay_targets]

    # Exact verification of historical 0.002132 claim using identical ep_id vs __permuted_correspondence event_marker
    s4_slots_trace = traces[0]
    ep_cf_same_id = copy.deepcopy(ep_cf)
    ep_cf_same_id["episode_id"] = ep_orig["episode_id"]
    trace_same_id = trace_b0_to_b11(replay_targets[0], ep_orig, ep_cf_same_id)

    coll_audit = audit_tokenizer_collisions()

    receipt = {
        "schema": "ae02b.correspondence_replay_and_cartography/1",
        "witness_episode_id": pkt["world_definition"]["episode_id"],
        "query_prompt": pkt["query"]["prompt_text"],
        "query_initial_obs": pkt["query"]["initial_obs"],
        "expected_original": pkt["query"]["expected_world_original"],
        "expected_counterfactual": pkt["query"]["expected_world_permuted"],
        "s4_slots_same_id_replay": trace_same_id,
        "traces_across_specimens": traces,
        "tokenizer_collision_audit": coll_audit,
    }
    out_dir = AE02_ROOT / "manifests"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "AE01-CORRESPONDENCE-REPLAY-RECEIPT.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")

    print("=== HISTORICAL WITNESS REPLAY (select_l0_0029, S4+typed_role_slots) ===")
    b = s4_slots_trace["boundaries"]
    print("Predictions A:", b["B11_predictions"]["argmax_a"], "B:", b["B11_predictions"]["argmax_b"],
          "expected A:", pkt["query"]["expected_world_original"], "expected B:", pkt["query"]["expected_world_permuted"])
    print("Logit diff (rel/linf):", b["B10_B11_world_logits"])
    print("Same-ep-id logit diff:", trace_same_id["boundaries"]["B10_B11_world_logits"])
    print("B5 trans_slots diff:", b["B5b_per_step_trans_slots_before_pool"])
    print("B6 x_sup per-step diff:", b["B6_per_step_x_sup_after_sup_fuse"])
    print("B6b sum(x_sup) diff:", b["B6b_sum_of_x_sup_across_steps"])
    print("B7_B8 e_state diffs:", b["B7_B8_acquired_e_state"])
    print("B9 e_read diff:", b["B9_query_read_e_read"])
    print("B8->B9 amplification sweep:", b["B8_B9_causal_delta_amplification_probe"])
    print("Tokenizer collisions:", json.dumps(coll_audit["by_split"], indent=2))


if __name__ == "__main__":
    main()
