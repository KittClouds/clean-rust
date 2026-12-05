"""Frozen-head causal diagnostics on the already-open V04 CONFIRM partition."""
from __future__ import annotations

import json
import os
from pathlib import Path
import time

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np
import torch

import factorized_readers as fr


def summarize(report):
    return {"ordered_address_correct": report["ordered_address"]["correct"],
        "ordered_address_denominator": report["ordered_address"]["denominator"],
        "complete_families_correct": report["complete_families_correct"],
        "complete_families_denominator": report["complete_four_variant_families"],
        "full_record_correct": report["full_record_correct"],
        "false_resolutions": sum(v["false_resolution"] for v in report["unresolved"].values()),
        "unresolved": report["unresolved"]}


def components(model, features, menus, labels):
    independent, joint, margin, target_mask = [], [], [], []
    for lo in range(0, len(features), 32):
        hi = min(len(features), lo + 32)
        x = torch.from_numpy(np.asarray(features[lo:hi]).copy())
        counts = [len(row["candidates"]) for row in menus[lo:hi]]
        with torch.no_grad():
            _, aux = model(x, counts)
        independent.extend(aux["independent_pair_score"].numpy().tolist())
        joint.extend(aux["joint_score"].numpy().tolist())
        margin.extend(aux["orientation_margin"].numpy().tolist())
        for i in range(lo, hi):
            gold_rank = labels[i]["gold_pair_rank"]
            target_mask.append([bool(labels[i]["role_scorable"] and gold_rank == c["rank"])
                for c in menus[i]["candidates"]])
    ind_values, joint_values, margin_values, is_target = [], [], [], []
    for row_i, (iv, jv, mv, mask) in enumerate(zip(independent, joint, margin, target_mask, strict=True)):
        for rank in range(5):
            if rank >= len(menus[row_i]["candidates"]):
                continue
            ind_values.append(iv[rank]); joint_values.append(jv[rank]); margin_values.append(mv[rank])
            is_target.append(mask[rank])
    ind = np.asarray(ind_values, dtype=np.float64)
    jnt = np.asarray(joint_values, dtype=np.float64)
    target = np.asarray(is_target, dtype=bool)
    correlation = None
    if np.std(ind) > 0 and np.std(jnt) > 0:
        correlation = float(np.corrcoef(ind, jnt)[0, 1])
    def moments(values):
        return {"n": int(len(values)), "mean": float(np.mean(values)) if len(values) else None,
            "std": float(np.std(values)) if len(values) else None}
    rank_report = None
    if model.arm != "E0":
        first = model.joint[0].weight.detach().cpu().numpy().astype(np.float64)
        singular = np.linalg.svd(first, compute_uv=False)
        normalized = singular / max(singular.sum(), 1e-12)
        entropy = -np.sum(normalized * np.log(np.maximum(normalized, 1e-12)))
        rank_report = {"joint_first_layer_singular_values": singular.tolist(),
            "joint_first_layer_effective_rank_entropy": float(np.exp(entropy)),
            "joint_first_layer_matrix_shape": list(first.shape)}
    return {"candidate_instances": len(ind), "independent_joint_score_pearson": correlation,
        "independent_pair_score": {"all": moments(ind), "gold_candidate": moments(ind[target]),
            "non_gold_candidates": moments(ind[~target])},
        "joint_score": {"all": moments(jnt), "gold_candidate": moments(jnt[target]),
            "non_gold_candidates": moments(jnt[~target])},
        "orientation_margin": moments(np.asarray(margin_values, dtype=np.float64)),
        "interaction_weight_geometry": rank_report}


def run():
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    cpu_start = time.process_time()
    rss_base = fr.ProcessMemory.working_set()
    rss_peak = rss_base
    result = fr.read_json(fr.OUT / "THIRD-PASS-MATCHED-RESULTS-V01-ATTEMPT03.json")
    v03 = fr.read_json(fr.RUN / "second-pass-v03.json")
    reports, component_reports = {}, {}
    for seed in fr.SEEDS:
        seed_result = v03["seed_results"][str(seed)]
        block = seed_result["splits"]["DEV_B_CONFIRM"]
        cache = np.memmap(block["files"]["features"], dtype=np.float16, mode="r",
            shape=tuple(block["feature_shape"]))
        labels = fr.read_jsonl(Path(block["files"]["labels"]))
        menus = fr.read_jsonl(Path(block["files"]["menu"]))
        for arm in fr.ARMS:
            path = fr.OUT / f"{arm}-seed{seed}-step512-attempt03.pt"
            model = fr.FactorizedReader(arm)
            model.load_state_dict(torch.load(path, map_location="cpu", weights_only=True))
            model.eval()
            key = f"{seed}/{arm}"
            base = result["results"][f"{seed}/{arm}/DEV_B_CONFIRM"]
            interventions = {"intact_saved": summarize(base)}
            for name, kwargs in (
                ("independent_removed", {"intervention": "no_independent"}),
                ("joint_removed", {"intervention": "no_joint"}),
                ("orientation_reversed", {"intervention": "reverse_orientation"}),
                ("matched_magnitude_sham", {"sham_seed": seed ^ (0xA51 + len(arm))}),
                ("candidate_order_permuted", {"permute_candidates": True}),
            ):
                report = fr.evaluate_arm(model, cache, labels, menus, seed_result,
                    "DEV_B_CONFIRM", arm, seed, **kwargs)
                interventions[name] = summarize(report)
            reports[key] = interventions
            component_reports[key] = components(model, cache, menus, labels)
            del model
            rss_peak = max(rss_peak, fr.ProcessMemory.working_set())
            if time.process_time() - cpu_start > fr.CPU_LIMIT_SECONDS:
                raise TimeoutError("third-pass cumulative CPU ceiling reached during interventions")
            if rss_peak - rss_base > fr.RSS_INCREMENT_LIMIT:
                raise MemoryError("third-pass incremental RSS ceiling reached during interventions")
        del cache, labels, menus
    output = {"identity": "FPI_BINDING_THIRD_PASS_DEV_V01_INTERVENTIONS",
        "classification": "fixed-checkpoint interventions on opened V04 development CONFIRM; diagnostic only",
        "results": reports, "component_anatomy": component_reports,
        "resource": {"cpu_seconds": time.process_time() - cpu_start,
            "incremental_peak_working_set_bytes": max(0, rss_peak - rss_base),
            "cuda_initialized": torch.cuda.is_initialized()},
        "limitations": ["No lexical renaming was run because that would require forbidden new frozen-backbone feature extraction.",
            "Candidate-order permutation tests the row-wise scorer interface, not language invariance.",
            "Magnitude-sham orientation destroys learned sign while preserving each candidate's absolute margin.",
            "Opened development interventions are descriptive and are not qualification."]}
    path = fr.OUT / "RELATIONAL-INTERVENTIONS-V01.json"
    with path.open("x", encoding="utf-8") as stream:
        json.dump(output, stream, indent=2, ensure_ascii=False)
        stream.write("\n")
    print(json.dumps({"path": str(path), **output["resource"]}, indent=2))


if __name__ == "__main__":
    run()
