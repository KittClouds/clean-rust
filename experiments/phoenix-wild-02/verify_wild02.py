#!/usr/bin/env python3
"""Independent verification & integrity audit for Phoenix WILD-02: The False Witness."""

from __future__ import annotations

import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
REPO_ROOT = ROOT.parent.parent
ART = ROOT / "artifacts"


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_contract(workload: dict, witnesses: dict) -> None:
    assert workload["contract"] == "phoenix.qps.residual-workload/v1"
    assert witnesses["contract"] == "phoenix.qps.residual-witnesses/v1"
    assert workload["snapshot"] == witnesses["snapshot"]
    assert workload["depths"] == [24, 32]
    assert workload["primary_depth"] == 32
    assert workload["item_budget"] == 24
    assert workload["byte_budget"] == 32768
    assert workload["shortlist_cap"] == 12

    passages = {p["id"]: p for p in workload["passages"]}
    assert len(passages) == len(workload["passages"])
    queries = {q["id"]: q for q in workload["queries"]}
    assert len(queries) == len(workload["queries"])

    for q in workload["queries"]:
        if q.get("hints", {}).get("as_of_ms") is not None:
            assert q["shape"] == "single_state", f"as_of_ms on non-single_state query {q['id']}"

    judgments = {j["query_id"]: j for j in witnesses["judgments"]}
    assert set(judgments.keys()) == set(queries.keys())

    for qid, j in judgments.items():
        if j["outcome"] == "insufficient":
            assert j["alternatives"] == [], f"insufficient query {qid} has non-empty alternatives"
        else:
            assert len(j["alternatives"]) >= 1, f"answerable query {qid} missing alternatives"
            accepted = set()
            for alt in j["alternatives"]:
                assert len(alt) >= 1
                for span in alt:
                    p = passages[span["passage_id"]]
                    start = span["start_byte"] - p["locator"]["start_byte"]
                    end = span["end_byte"] - p["locator"]["start_byte"]
                    text_bytes = p["text"].encode("utf-8")
                    assert 0 <= start < end <= len(text_bytes), f"bad span in {qid}"
                    text_bytes[start:end].decode("utf-8")
                    if span.get("requires_attachment", False):
                        assert p["attachment_bytes"] > 0
                    accepted.add(span["passage_id"])
            for f in j.get("semantic_foils", []):
                assert f["passage_id"] in passages
                assert f["passage_id"] not in accepted, f"foil overlaps accepted witness in {qid}"


def collect_split_sets(workload: dict) -> tuple[set[str], set[str], set[str]]:
    fams = {q["family"] for q in workload["queries"]}
    srcs = {p["locator"]["source"] for p in workload["passages"]}
    ents: set[str] = set()
    for p in workload["passages"]:
        ents.update(p.get("runtime", {}).get("entities", []))
        ents.update(p.get("development", {}).get("entities", []))
    return fams, srcs, ents


def verify_splits_and_manifest() -> None:
    manifest = json.loads((ART / "split_manifest.json").read_text(encoding="utf-8"))
    assert manifest["contract"] == "phoenix.wild02.split-manifest/v1"
    assert manifest["disjointness_verified"] is True
    assert manifest["family_overlaps"] == 0
    assert manifest["entity_overlaps"] == 0
    assert manifest["source_overlaps"] == 0
    assert manifest["template_overlaps"] == 0

    expected_counts = {
        "train_wild": (200, 80, 120),
        "dev_wild": (200, 80, 120),
        "terminal_wild": (270, 120, 150),
    }

    splits_data = {}
    for entry in manifest["splits"]:
        sp = entry["split"]
        prefix = {"train_wild": "train", "dev_wild": "dev", "terminal_wild": "terminal"}[sp]
        assert (entry["queries"], entry["ordinary_queries"], entry["adversarial_queries"]) == expected_counts[sp]
        wl_path = ART / f"{prefix}_workload.json"
        wt_path = ART / f"{prefix}_witnesses.json"
        assert sha256_file(wl_path) == entry["workload_sha256"], f"SHA mismatch {wl_path}"
        assert sha256_file(wt_path) == entry["witnesses_sha256"], f"SHA mismatch {wt_path}"
        wl = json.loads(wl_path.read_text(encoding="utf-8"))
        wt = json.loads(wt_path.read_text(encoding="utf-8"))
        check_contract(wl, wt)
        assert len(wl["queries"]) == entry["queries"]
        splits_data[sp] = collect_split_sets(wl)

    names = list(splits_data.keys())
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            f1, s1, e1 = splits_data[names[i]]
            f2, s2, e2 = splits_data[names[j]]
            assert len(f1 & f2) == 0, f"family overlap between {names[i]} and {names[j]}"
            assert len(s1 & s2) == 0, f"source overlap between {names[i]} and {names[j]}"
            assert len(e1 & e2) == 0, f"entity overlap between {names[i]} and {names[j]}"


def verify_frozen_config() -> None:
    frozen = json.loads((ART / "frozen_wild02_config.json").read_text(encoding="utf-8"))
    assert frozen["contract"] == "phoenix.wild02.frozen-config/v1"
    assert sha256_file(ART / "edge_verifier_weights.json") == frozen["edge_verifier_weights_sha256"]
    assert sha256_file(ART / "terminal_workload.json") == frozen["terminal_workload_sha256"]
    assert sha256_file(ART / "terminal_witnesses.json") == frozen["terminal_witnesses_sha256"]


def verify_denominators_and_pareto() -> None:
    leaderboard = json.loads((ROOT / "leaderboard.json").read_text(encoding="utf-8"))
    anatomy = json.loads((ROOT / "error_anatomy.json").read_text(encoding="utf-8"))
    pareto = json.loads((ROOT / "pareto.json").read_text(encoding="utf-8"))

    lb_32 = {(r["split"], r["track"], r["system_id"]): r for r in leaderboard if r["depth"] == 32}

    expected_split_totals = {
        "dev": {
            "all": (200, 138, 62),
            "ordinary": (80, 70, 10),
            "adversarial": (120, 68, 52),
        },
        "terminal": {
            "all": (270, 190, 80),
            "ordinary": (120, 105, 15),
            "adversarial": (150, 85, 65),
        },
    }

    for split_key, split_name in [("dev", "dev_wild"), ("terminal", "terminal_wild")]:
        for sys_id, all_recs in anatomy[split_key].items():
            for track_name, (exp_tot, exp_ans, exp_ins) in expected_split_totals[split_key].items():
                recs = (
                    all_recs
                    if track_name == "all"
                    else [r for r in all_recs if r["track"] == track_name]
                )
                assert len(recs) == exp_tot, f"total count mismatch {split_key}/{track_name}/{sys_id}"
                ans_recs = [r for r in recs if r["outcome"] != "insufficient"]
                ins_recs = [r for r in recs if r["outcome"] == "insufficient"]
                assert len(ans_recs) == exp_ans, f"ans count mismatch {split_key}/{track_name}/{sys_id}"
                assert len(ins_recs) == exp_ins, f"insuff count mismatch {split_key}/{track_name}/{sys_id}"

                row = lb_32[(split_name, track_name, sys_id)]
                comp_packed = sum(1 for r in ans_recs if r["complete_packed"])
                comp_std = sum(1 for r in ans_recs if r["complete_std_proxy"])
                false_suff = sum(1 for r in recs if r["false_sufficiency"])
                assert abs(row["complete_delivery_packed"] - comp_packed / exp_ans) < 1e-9
                assert abs(row["complete_delivery_std_proxy"] - comp_std / exp_ans) < 1e-9
                assert row["false_sufficiency_count"] == false_suff
                assert abs(row["false_sufficiency_rate_queries"] - false_suff / exp_tot) < 1e-9

    for sp in ["dev_wild", "terminal_wild"]:
        for tr in ["all", "ordinary", "adversarial"]:
            for dp in [24, 32]:
                pts = [p for p in pareto if p["split"] == sp and p["track"] == tr and p["depth"] == dp]
                assert any(p["is_pareto_optimal"] for p in pts), f"no pareto points for {sp}/{tr}/d={dp}"
                for i, pi in enumerate(pts):
                    if not pi["is_pareto_optimal"]:
                        continue
                    for j, pj in enumerate(pts):
                        if i == j:
                            continue
                        dom = (
                            pj["complete_delivery_packed"] >= pi["complete_delivery_packed"]
                            and pj["false_sufficiency_rate_queries"] <= pi["false_sufficiency_rate_queries"]
                            and pj["sufficiency_offer_rate"] >= pi["sufficiency_offer_rate"]
                            and pj["mean_latency_us"] <= pi["mean_latency_us"]
                            and (
                                pj["complete_delivery_packed"] > pi["complete_delivery_packed"] + 1e-9
                                or pj["false_sufficiency_rate_queries"] + 1e-9 < pi["false_sufficiency_rate_queries"]
                                or pj["sufficiency_offer_rate"] > pi["sufficiency_offer_rate"] + 1e-9
                                or pj["mean_latency_us"] + 0.5 < pi["mean_latency_us"]
                            )
                        )
                        assert not dom, f"Pareto violation ({sp}/{tr}/d={dp}): {pj['system_id']} dominates {pi['system_id']}"


def verify_autopsy_regression_and_audit() -> None:
    autopsy = json.loads((ART / "wild01_four_false_offers_autopsy.json").read_text(encoding="utf-8"))
    assert autopsy["wild01_dev_false_offers_reproduced"] == 4
    assert len(autopsy["wild01_dev_query_ids"]) == 4
    assert len(autopsy["traces"]) == 4
    assert autopsy["minimal_counterexample_w1_false_offer"] is True

    reg = json.loads((ART / "wild01_regression.json").read_text(encoding="utf-8"))
    reg_map = {(r["wild01_split"], r["system_id"]): r for r in reg}
    assert reg_map[("wild01_dev", "W1_Full_Omega")]["false_sufficiency_count"] == 4
    assert reg_map[("wild01_dev", "PCW_Omega_v2")]["false_sufficiency_count"] == 0
    assert reg_map[("wild01_dev", "PCW_Omega_v2")]["complete_delivery_packed"] == 1.0
    assert reg_map[("wild01_terminal", "PCW_Omega_v2")]["false_sufficiency_count"] == 0
    assert reg_map[("wild01_terminal", "PCW_Omega_v2")]["complete_delivery_packed"] == 1.0

    audit = json.loads((ROOT / "graph_edge_audit.json").read_text(encoding="utf-8"))
    audit_map = {(a["split"], a["system_id"]): a for a in audit["audits"]}
    assert audit_map[("terminal_wild02", "W1_UntypedCodeGraph")]["spurious_rejected"] == 0
    assert audit_map[("terminal_wild02", "PCW_TypedProofGraph")]["valid_acceptance_rate"] == 1.0
    assert audit_map[("terminal_wild02", "PCW_TypedProofGraph")]["spurious_rejected"] == 70


def verify_read_only_isolation() -> None:
    git_pn = subprocess.run(
        ["git", "-C", str(REPO_ROOT), "status", "--porcelain", "--", "phoenix-native"],
        capture_output=True,
        text=True,
        check=True,
    )
    bad_pn = [
        ln
        for ln in git_pn.stdout.splitlines()
        if not any(ok in ln for ok in ("QPS_HISTORY_2026-11-17.md", "qps_residual_map", "fixtures/"))
    ]
    assert not bad_pn, f"Unexpected changes in phoenix-native: {bad_pn}"

    git_diff = subprocess.run(
        [
            "git",
            "-C",
            str(REPO_ROOT),
            "diff",
            "--name-only",
            "--",
            "phoenix-native",
            "experiments/phoenix-wild-01",
            "experiments/fabrique-runtime-00",
            "experiments/ff-lfm3-09",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    assert not git_diff.stdout.strip(), f"Tracked files modified in read-only dependencies: {git_diff.stdout}"

    wild02_start = (ROOT / "Cargo.toml").stat().st_mtime
    for ro_dir in [
        REPO_ROOT / "experiments" / "phoenix-wild-01",
        REPO_ROOT / "experiments" / "fabrique-runtime-00",
        REPO_ROOT / "experiments" / "ff-lfm3-09",
    ]:
        for p in ro_dir.rglob("*"):
            if p.is_file():
                assert p.stat().st_mtime <= wild02_start + 1.0, (
                    f"Read-only file touched after WILD-02 start: {p}"
                )


def main() -> int:
    verify_splits_and_manifest()
    verify_frozen_config()
    verify_denominators_and_pareto()
    verify_autopsy_regression_and_audit()
    verify_read_only_isolation()
    print(
        "PASS: WILD-02 independent audit verified contracts, disjointness, hashes, "
        "denominators, Pareto frontier, WILD-01 autopsy/regression, and read-only isolation."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
