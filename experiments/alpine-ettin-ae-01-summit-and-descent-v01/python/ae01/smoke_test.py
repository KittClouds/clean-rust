"""Comprehensive self-test and census suite for AE-01 PyTorch specimens and AE_CAPSULE_V1 ABI."""

from __future__ import annotations

import copy
import json
import os
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List

import torch

# Ensure `python/` is importable when running `python python/ae01/smoke_test.py` directly
_PKG_ROOT = Path(__file__).resolve().parent.parent
if str(_PKG_ROOT) not in sys.path:
    sys.path.insert(0, str(_PKG_ROOT))

from ae01 import (
    AE01Vocabulary,
    CapsuleValidationError,
    SpecimenConfig,
    TrainConfig,
    assert_non_confirm_path,
    build_specimen,
    cold_restore_subprocess_check,
    collate_episode_batch,
    compute_batch_metrics,
    decode_capsule,
    encode_capsule,
    encode_episode,
    paired_episode_bootstrap,
    restore_capsule_from_path,
    train_specimen,
    write_capsule_file,
)
from ae01.capsule_io import DEFAULT_DEV_HMAC_KEY, DEFAULT_SCHEMA_ID, FIXED_HEADER_BYTES
from ae01.metrics_and_train import get_peak_rss_mib


def make_synthetic_episodes(n_episodes: int = 16) -> List[Dict[str, Any]]:
    """Create a synthetic lawful batch of AE-01 episodes with nonce verbs, delayed feedback, and strata."""
    episodes: List[Dict[str, Any]] = []
    nonce_pairs = [("velk", "zorf"), ("brin", "kelp"), ("tarn", "plov"), ("drim", "yalk")]
    for i in range(n_episodes):
        v1, v2 = nonce_pairs[i % len(nonce_pairs)]
        is_rel = (i % 3 == 0)
        is_ambig = (i % 5 == 0)
        init_state = [1 + (i % 6), 0, 1 + ((i + 2) % 6), 0]
        final_ev0 = [init_state[0], init_state[0], init_state[2], 0]
        expected_w = [final_ev0[0], final_ev0[1], final_ev0[0], 0]
        expected_worlds = [expected_w, init_state] if is_ambig else [expected_w]

        ep = {
            "episode_id": f"syn_ep_{i:03d}",
            "split": "AE-DEV",
            "level": "L2",
            "stratum": "heldout_partial_obs" if is_ambig else "standard",
            "template_family": "before_cond_v1",
            "skeleton_id": f"sk_{i % 4}",
            "vocab_signature": f"{v1}_{v2}",
            "n_containers": 4,
            "containers_meta": [
                {"handle": 0, "surface": "Mara", "role_tag": "primary"},
                {"handle": 1, "surface": "Elara", "role_tag": "other"},
                {"handle": 2, "surface": "Vorn", "role_tag": "upper"},
                {"handle": 3, "surface": "Kestrel", "role_tag": "lower"},
            ],
            "nonce_verbs": [v1, v2],
            "support_events": [
                {
                    "event_id": f"syn_ep_{i:03d}:ev0:v1",
                    "seq_idx": 0,
                    "source_authority": "LAWFUL_OBSERVED",
                    "prompt_text": f"Before {v1} Mara into Elara, {v2} Elara.",
                    "initial_obs": list(init_state),
                    "final_obs": list(final_ev0),
                    "feedback_delay": 0,
                    "parsed_hint_d1_spans": [[7, 11], [12, 16]],
                    "parsed_hint_d2_handles": [0, 1],
                    "parsed_hint_d3_ast": {
                        "clauses": [
                            {"condition": {"kind": "Always"}, "action": {"verb": v2, "args": [1], "negated": False}},
                            {"condition": {"kind": "UnlessEmpty", "handle": 0}, "action": {"verb": v1, "args": [0, 1], "negated": False}},
                        ]
                    },
                },
                {
                    "event_id": f"syn_ep_{i:03d}:ev1:v1",
                    "seq_idx": 1,
                    "source_authority": "WITHHELD" if is_ambig else "LAWFUL_OBSERVED",
                    "prompt_text": f"If Vorn holds gamma, do not {v1} Mara into Vorn.",
                    "initial_obs": list(final_ev0),
                    "final_obs": None if is_ambig else list(expected_w),
                    "feedback_delay": 1 if is_ambig else 0,
                    "parsed_hint_d1_spans": [[3, 7]],
                    "parsed_hint_d2_handles": [2, 0],
                    "parsed_hint_d3_ast": {
                        "clauses": [
                            {"condition": {"kind": "IfHolds", "handle": 2, "sym": 3}, "action": {"verb": v1, "args": [0, 2], "negated": True}},
                        ]
                    },
                },
            ],
            "query": {
                "query_id": f"q_{i:03d}",
                "query_kind": "RELATIONAL" if is_rel else "EXECUTION",
                "prompt_text": f"First {v1} Mara into Vorn, then {v2} Elara.",
                "initial_obs": [-1, final_ev0[1], final_ev0[2], 0] if is_ambig else list(final_ev0),
                "target_relation": {"handle": 2, "sym": int(expected_w[2])} if is_rel else None,
                "parsed_hint_d1_spans": [[6, 10]],
                "parsed_hint_d2_handles": [0, 2],
                "parsed_hint_d3_ast": None,
            },
            "evaluator_only": {
                "hidden_mapping": {v1: "COPY", v2: "CLEAR"},
                "hidden_composite_def": None,
                "expected_world_states": expected_worlds,
                "expected_relational_label": ("UNKNOWN" if is_ambig else "ENTAILED") if is_rel else None,
                "is_identifiable": not is_ambig,
                "is_ambiguous_reference": is_ambig,
                "multiworld_probes": [],
            },
        }
        episodes.append(ep)
    return episodes


def test_vocab_and_custody_guard() -> None:
    vocab = AE01Vocabulary()
    v_velk = vocab.token_id("velk", mode="D0_RAW")
    v_zorf = vocab.token_id("zorf", mode="D0_RAW")
    assert v_velk != vocab.UNK and v_zorf != vocab.UNK, "Nonce verbs must not collapse to UNK"
    assert v_velk >= vocab.nonce_hash_base and v_zorf >= vocab.nonce_hash_base
    assert v_velk != v_zorf
    # D0_RAW must NOT emit D4 primitive action tokens even if known_meanings is passed
    assert vocab.token_id("velk", mode="D0_RAW", known_meanings={"velk": "COPY"}) == v_velk
    assert vocab.token_id("velk", mode="D4_KNOWN_MEANINGS", known_meanings={"velk": "COPY"}) == vocab.token_to_id["d4_copy"]

    ep = make_synthetic_episodes(1)[0]
    enc_d0 = encode_episode(ep, vocab=vocab, mode="D0_RAW")
    assert all(x == 0 for x in enc_d0["support_events"][0]["d1_span_tags"]), "D0_RAW must zero D1 spans"
    assert all(x == 0 for x in enc_d0["support_events"][0]["d2_handles"]), "D0_RAW must zero D2 handles"
    assert all(x == 0 for x in enc_d0["support_events"][0]["ast_mask"]), "D0_RAW must mask D3 AST"

    enc_d3 = encode_episode(ep, vocab=vocab, mode="D3_TYPED_AST")
    assert any(x > 0 for x in enc_d3["support_events"][0]["d1_span_tags"])
    assert any(x > 0 for x in enc_d3["support_events"][0]["d2_handles"])
    assert sum(enc_d3["support_events"][0]["ast_mask"]) > 0

    blocked = False
    try:
        assert_non_confirm_path(r"D:\Kinetic-Kammi\Research-Banks\AE-01\populations\confirm_custody\test.json")
    except PermissionError:
        blocked = True
    assert blocked, "confirm_custody path guard failed to block"


def test_parameter_census_and_controls() -> List[Dict[str, Any]]:
    specs = [
        ("S1_MLP", "STANDARD", "soft_sink", "none"),
        ("S1_GRU", "STANDARD", "soft_sink", "none"),
        ("S2_CMM", "STANDARD", "soft_sink", "none"),
        ("S2_CMM", "STANDARD", "explicit_noop", "none"),
        ("S2_CMM", "S2-MDISABLED", "soft_sink", "none"),
        ("S2_CMM", "S2-FIXED", "soft_sink", "none"),
        ("S3_FPI", "S3-ADAPTIVE", "soft_sink", "none"),
        ("S3_FPI", "S3-GUARDED", "soft_sink", "none"),
        ("S3_FPI", "S3-FIXED", "soft_sink", "none"),
        ("S3_FPI", "S3-ZERO", "soft_sink", "none"),
        ("S3_SEAM", "S3-ADAPTIVE", "soft_sink", "none"),
        ("S3_SEAM", "S3-GUARDED", "soft_sink", "none"),
        ("S4_PLASTIC_CTM", "S4-ADAPTIVE", "soft_sink", "none"),
        ("S4_PLASTIC_CTM", "S4-GUARDED", "soft_sink", "none"),
        ("S4_PLASTIC_CTM", "S4-FIXED", "soft_sink", "none"),
        ("S4_PLASTIC_CTM", "S4-NOSYNC", "soft_sink", "none"),
        ("S2_CMM", "STANDARD", "soft_sink", "typed_role_slots"),
        ("S3_FPI", "S3-GUARDED", "soft_sink", "bilinear_interaction"),
        ("S4_PLASTIC_CTM", "S4-GUARDED", "soft_sink", "tp_binding"),
    ]
    census: List[Dict[str, Any]] = []
    for width in (32, 64):
        for family, control, sink_mode, struct_mode in specs:
            cfg = SpecimenConfig(
                family=family,
                control=control,
                width=width,
                T_ticks=2,
                sink_mode=sink_mode,
                structural_mode=struct_mode,
            )
            m = build_specimen(cfg)
            st = m.inspect_state()
            census.append(
                {
                    "family": family,
                    "control": control,
                    "width": width,
                    "sink_mode": sink_mode,
                    "structural_mode": struct_mode,
                    "total_params": st["total_params"],
                    "trainable_params": st["trainable_params"],
                    "active_state_bytes": st["active_state_bytes"],
                }
            )
    return census


def test_gpu_and_cpu_forward_backward(episodes: List[Dict[str, Any]]) -> Dict[str, Any]:
    devices = ["cpu"]
    if torch.cuda.is_available():
        devices.append("cuda")

    results: Dict[str, Any] = {}
    families_to_test = [
        ("S1_MLP", "STANDARD"),
        ("S1_GRU", "STANDARD"),
        ("S2_CMM", "STANDARD"),
        ("S3_FPI", "S3-GUARDED"),
        ("S3_SEAM", "S3-ADAPTIVE"),
        ("S4_PLASTIC_CTM", "S4-GUARDED"),
    ]

    for dev in devices:
        dev_res = {}
        for fam, ctrl in families_to_test:
            cfg = SpecimenConfig(family=fam, control=ctrl, width=32, T_ticks=2)
            spec = build_specimen(cfg)
            stats = train_specimen(
                spec,
                episodes,
                TrainConfig(epochs=2, batch_size=8, lr=2e-3, device=dev, seed=17),
            )
            batch = collate_episode_batch(episodes, vocab=spec.vocab, device=dev)
            spec.eval()
            with torch.no_grad():
                preds = spec(batch)
            metrics, exact_vec = compute_batch_metrics(preds, batch)
            assert all(torch.isfinite(v).all() for v in (preds["world_logits"], preds["rel_logits"], preds["abstain_logit"]))
            assert stats.peak_rss_mib < 2048.0, f"RAM exceeded 2.0 GiB: {stats.peak_rss_mib:.1f} MiB"
            assert stats.peak_vram_mib < 4096.0, f"VRAM exceeded 4.0 GiB: {stats.peak_vram_mib:.1f} MiB"
            dev_res[f"{fam}:{ctrl}"] = {
                "final_loss": round(stats.final_loss, 4),
                "wall_s": round(stats.wall_time_s, 4),
                "peak_vram_mib": round(stats.peak_vram_mib, 2),
                "peak_rss_mib": round(stats.peak_rss_mib, 2),
                "world_exact": round(metrics.world_exact_match, 4),
                "n_eps": metrics.n_episodes,
                "exact_vec": exact_vec,
            }
        results[dev] = dev_res

    # Verify paired_episode_bootstrap >= 2000 resamples
    first_dev = "cuda" if "cuda" in results else "cpu"
    vec_a = results[first_dev]["S3_FPI:S3-GUARDED"]["exact_vec"]
    vec_b = results[first_dev]["S1_GRU:STANDARD"]["exact_vec"]
    boot = paired_episode_bootstrap(vec_a, vec_b, n_resamples=2000, seed=7)
    assert boot["n_resamples"] == 2000.0
    results["bootstrap_sample"] = boot
    return results


def test_seam_invariance_and_special_controls(episodes: List[Dict[str, Any]]) -> Dict[str, Any]:
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    ep = episodes[1]  # identifiable episode with immediate feedback

    # 1. S3-SEAM Q(e, x) invariance under arbitrary d-perturbation
    seam = build_specimen(SpecimenConfig(family="S3_SEAM", control="S3-ADAPTIVE", width=32, T_ticks=4)).to(dev)
    seam.eval()
    seam.acquire(ep)
    out_before = seam.execute(ep["query"])

    # Strongly perturb developmental state d
    for k in list(seam._runtime_d.keys()):
        seam._runtime_d[k] = seam._runtime_d[k] + 1000.0 * torch.randn_like(seam._runtime_d[k])
    out_after = seam.execute(ep["query"])

    max_diff_world = float((out_before["world_logits"] - out_after["world_logits"]).abs().max().item())
    max_diff_rel = float((out_before["rel_logits"] - out_after["rel_logits"]).abs().max().item())
    max_diff_abs = float((out_before["abstain_logit"] - out_after["abstain_logit"]).abs().max().item())
    seam_max_diff = max(max_diff_world, max_diff_rel, max_diff_abs)
    assert seam_max_diff <= 1e-6, f"S3-SEAM Q(e, x) violated d-invariance: {seam_max_diff}"

    # 2. S3-ZERO == zero fast-weight contribution
    s3_zero = build_specimen(SpecimenConfig(family="S3_FPI", control="S3-ZERO", width=32, T_ticks=2)).to(dev)
    s3_zero.eval()
    s3_zero.acquire(ep)
    p_fast_max = float(s3_zero._runtime_e["p_fast"].abs().max().item())
    assert p_fast_max == 0.0, f"S3-ZERO fast weights must stay identically zero, got {p_fast_max}"

    # 3. Clock-I exact replay & conflict rejection
    ledger_before = copy.deepcopy(seam._runtime_e["p_fast"])
    replay_status = seam.observe(ep["support_events"][0], n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
    assert replay_status == "REPLAY_SKIPPED", f"Expected REPLAY_SKIPPED, got {replay_status}"
    assert float((seam._runtime_e["p_fast"] - ledger_before).abs().max().item()) == 0.0

    tampered_ev = copy.deepcopy(ep["support_events"][0])
    tampered_ev["prompt_text"] = "Mutated prompt text causing conflict."
    conflict_status = seam.observe(tampered_ev, n_containers=ep["n_containers"], containers_meta=ep["containers_meta"])
    assert conflict_status == "CONFLICT_REJECTED", f"Expected CONFLICT_REJECTED, got {conflict_status}"
    assert float((seam._runtime_e["p_fast"] - ledger_before).abs().max().item()) == 0.0

    # 4. S4 Clock-II tick evolution without extra Clock-I replay
    s4 = build_specimen(SpecimenConfig(family="S4_PLASTIC_CTM", control="S4-GUARDED", width=32, T_ticks=4)).to(dev)
    s4.eval()
    s4.acquire(ep)
    cursor_before = s4.ledger.continuation_cursor
    alpha_before = s4._runtime_d["alpha"].clone()
    wp_before = s4._runtime_e["w_plastic"].clone()

    s4.execute(ep["query"], mutate_runtime=True)
    cursor_after = s4.ledger.continuation_cursor
    assert cursor_after == cursor_before, "Clock-II ticks must NOT fabricate Clock-I events"
    assert s4.ledger.clock_ii_ticks_total == 4
    alpha_delta = float((s4._runtime_d["alpha"] - alpha_before).abs().max().item())
    wp_delta = float((s4._runtime_e["w_plastic"] - wp_before).abs().max().item())
    assert alpha_delta > 0.0 and wp_delta > 0.0, "S4 Clock-II ticks must evolve sync state (alpha, w_plastic)"

    # 5. T_ticks in {1, 2, 4, 8} sweep + S4-NOSYNC check
    tick_checks = {}
    for ticks in (1, 2, 4, 8):
        m_t = build_specimen(SpecimenConfig(family="S4_PLASTIC_CTM", control="S4-ADAPTIVE", width=32, T_ticks=ticks)).to(dev)
        m_t.eval()
        m_t.acquire(ep)
        out_t = m_t.execute(ep["query"], mutate_runtime=True)
        assert torch.isfinite(out_t["world_logits"]).all()
        tick_checks[str(ticks)] = m_t.ledger.clock_ii_ticks_total

    s4_nosync = build_specimen(SpecimenConfig(family="S4_PLASTIC_CTM", control="S4-NOSYNC", width=32, T_ticks=4)).to(dev)
    s4_nosync.eval()
    s4_nosync.acquire(ep)
    assert float(s4_nosync._runtime_e["w_plastic"].abs().max().item()) == 0.0

    return {
        "seam_d_perturb_max_diff": seam_max_diff,
        "s3_zero_p_fast_max": p_fast_max,
        "replay_status": replay_status,
        "conflict_status": conflict_status,
        "s4_clock_i_cursor_unchanged": (cursor_before == cursor_after),
        "s4_clock_ii_alpha_delta": round(alpha_delta, 6),
        "s4_clock_ii_wp_delta": round(wp_delta, 6),
        "s4_tick_sweep": tick_checks,
        "s4_nosync_wp_max": float(s4_nosync._runtime_e["w_plastic"].abs().max().item()),
    }


def test_capsule_abi_roundtrip_and_rejections(episodes: List[Dict[str, Any]]) -> Dict[str, Any]:
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    ep = episodes[1]
    spec = build_specimen(SpecimenConfig(family="S3_SEAM", control="S3-GUARDED", width=32, T_ticks=4)).to(dev)
    spec.eval()
    spec.acquire(ep)
    orig_preds = spec.execute(ep["query"])

    cap_bytes = spec.extract_capsule(capability_id="ae01.s3_seam.smoke", parent_gen="gen_smoke_0")

    with tempfile.TemporaryDirectory() as tmpdir:
        cap_path = Path(tmpdir) / "smoke.aecap"
        write_capsule_file(cap_path, cap_bytes)

        # Cold load in same process
        restored, decoded = restore_capsule_from_path(
            cap_path, expected_parent_gen="gen_smoke_0", device=dev
        )
        restored.eval()
        rest_preds = restored.execute(ep["query"])
        max_parity_diff = max(
            float((orig_preds["world_logits"] - rest_preds["world_logits"]).abs().max().item()),
            float((orig_preds["rel_logits"] - rest_preds["rel_logits"]).abs().max().item()),
            float((orig_preds["abstain_logit"] - rest_preds["abstain_logit"]).abs().max().item()),
        )
        assert max_parity_diff <= 1e-6, f"Capsule restore parity failed: {max_parity_diff}"

        # CR1_EXEC_ONLY restore parity on S3-SEAM
        cr1_spec, _ = restore_capsule_from_path(
            cap_path, expected_parent_gen="gen_smoke_0", device=dev, restore_mode="CR1_EXEC_ONLY"
        )
        cr1_preds = cr1_spec.execute(ep["query"])
        cr1_diff = float((orig_preds["world_logits"] - cr1_preds["world_logits"]).abs().max().item())
        assert cr1_diff <= 1e-6, f"CR1_EXEC_ONLY restore broke SEAM Q(e,x): {cr1_diff}"

        # Cold subprocess verification
        sub_res = cold_restore_subprocess_check(cap_path, expected_parent_gen="gen_smoke_0", device="cpu")
        assert sub_res["ok"] is True

    # Fail-closed rejections
    def must_reject(fn, label: str) -> None:
        try:
            fn()
        except CapsuleValidationError:
            return
        raise AssertionError(f"Expected CapsuleValidationError for {label}")

    # 1. Tampered byte in payload
    tampered = bytearray(cap_bytes)
    tampered[FIXED_HEADER_BYTES + 10] ^= 0xFF
    must_reject(lambda: decode_capsule(bytes(tampered)), "tampered_payload")

    # 2. Truncated blob
    must_reject(lambda: decode_capsule(cap_bytes[:-10]), "truncated_capsule")

    # 3. Trailing garbage byte
    must_reject(lambda: decode_capsule(cap_bytes + b"\x00"), "trailing_garbage")

    # 4. Wrong HMAC key
    must_reject(lambda: decode_capsule(cap_bytes, hmac_key=b"wrong-key"), "wrong_hmac")

    # 5. Wrong parent generation
    must_reject(lambda: decode_capsule(cap_bytes, expected_parent_gen="wrong_gen"), "wrong_parent_gen")

    # 6. NaN injection
    must_reject(
        lambda: encode_capsule(
            capability_id="bad",
            parent_gen="g0",
            schema_id=DEFAULT_SCHEMA_ID,
            exec_op="Q",
            upd_op="U",
            manifest_id="m0",
            execution_payload={"bad_val": float("nan")},
            development_payload={},
            authority_payload={"generation_authority": "PROPOSED_RESEARCH_HOLD", "expected_parent_gen": "g0"},
        ),
        "nan_injection",
    )

    # 7. Atomic rollback check: failing restore_capsule must leave existing state intact
    state_before = spec.inspect_state()["e_norm"]
    try:
        spec.restore_capsule(bytes(tampered))
    except CapsuleValidationError:
        pass
    assert spec.inspect_state()["e_norm"] == state_before, "Failed restore mutated active state!"

    return {
        "capsule_bytes": len(cap_bytes),
        "payload_sha256": decoded.payload_sha256[:16],
        "full_restore_max_diff": max_parity_diff,
        "cr1_restore_max_diff": cr1_diff,
        "cold_subprocess_ok": sub_res["ok"],
        "rejections_passed": 7,
    }


def main() -> None:
    episodes = make_synthetic_episodes(16)
    test_vocab_and_custody_guard()
    census = test_parameter_census_and_controls()
    train_res = test_gpu_and_cpu_forward_backward(episodes)
    invariants = test_seam_invariance_and_special_controls(episodes)
    capsule_res = test_capsule_abi_roundtrip_and_rejections(episodes)

    # Strip exact_vec from JSON summary for concise output
    for dev_key in ("cpu", "cuda"):
        if dev_key in train_res:
            for k in train_res[dev_key]:
                train_res[dev_key][k].pop("exact_vec", None)

    report = {
        "status": "PASS",
        "torch_version": torch.__version__,
        "cuda_available": torch.cuda.is_available(),
        "gpu_name": torch.cuda.get_device_name(0) if torch.cuda.is_available() else None,
        "peak_rss_mib": round(get_peak_rss_mib(), 2),
        "census_count": len(census),
        "census_sample": census[:6] + census[-4:],
        "train_eval": train_res,
        "invariants": invariants,
        "capsule_abi": capsule_res,
    }
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
