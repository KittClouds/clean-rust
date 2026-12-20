#!/usr/bin/env python3
"""Independent verification & integrity audit for Phoenix WILD-01."""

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
            assert j["alternatives"] == []
        else:
            assert len(j["alternatives"]) >= 1
            accepted = set()
            for alt in j["alternatives"]:
                assert len(alt) >= 1
                for span in alt:
                    p = passages[span["passage_id"]]
                    start = span["start_byte"] - p["locator"]["start_byte"]
                    end = span["end_byte"] - p["locator"]["start_byte"]
                    text_bytes = p["text"].encode("utf-8")
                    assert 0 <= start < end <= len(text_bytes), f"bad span in {qid}"
                    # Verify valid UTF-8 boundary slice
                    text_bytes[start:end].decode("utf-8")
                    if span.get("requires_attachment", False):
                        assert p["attachment_bytes"] > 0
                    accepted.add(span["passage_id"])
            for f in j.get("semantic_foils", []):
                assert f["passage_id"] in passages
                assert f["passage_id"] not in accepted


def collect_split_sets(workload: dict) -> tuple[set[str], set[str], set[str]]:
    fams = {q["family"] for q in workload["queries"]}
    srcs = {p["locator"]["source"] for p in workload["passages"]}
    ents: set[str] = set()
    for p in workload["passages"]:
        ents.update(p.get("runtime", {}).get("entities", []))
        ents.update(p.get("development", {}).get("entities", []))
    return fams, srcs, ents


def main() -> int:
    manifest = json.loads((ART / "split_manifest.json").read_text(encoding="utf-8"))
    assert manifest["disjointness_verified"] is True
    assert manifest["family_overlaps"] == 0
    assert manifest["entity_overlaps"] == 0
    assert manifest["source_overlaps"] == 0
    assert manifest["template_overlaps"] == 0

    splits_data = {}
    for entry in manifest["splits"]:
        sp = entry["split"]
        prefix = {"train_wild": "train", "dev_wild": "dev", "terminal_wild": "terminal"}[sp]
        wl_path = ART / f"{prefix}_workload.json"
        wt_path = ART / f"{prefix}_witnesses.json"
        assert sha256_file(wl_path) == entry["workload_sha256"], f"SHA mismatch {wl_path}"
        assert sha256_file(wt_path) == entry["witnesses_sha256"], f"SHA mismatch {wt_path}"
        wl = json.loads(wl_path.read_text(encoding="utf-8"))
        wt = json.loads(wt_path.read_text(encoding="utf-8"))
        check_contract(wl, wt)
        splits_data[sp] = collect_split_sets(wl)

    names = list(splits_data.keys())
    for i in range(len(names)):
        for j in range(i + 1, len(names)):
            f1, s1, e1 = splits_data[names[i]]
            f2, s2, e2 = splits_data[names[j]]
            assert len(f1 & f2) == 0, f"family overlap between {names[i]} and {names[j]}"
            assert len(s1 & s2) == 0, f"source overlap between {names[i]} and {names[j]}"
            assert len(e1 & e2) == 0, f"entity overlap between {names[i]} and {names[j]}"

    frozen = json.loads((ART / "frozen_wild01_config.json").read_text(encoding="utf-8"))
    assert sha256_file(ART / "role_head_weights.json") == frozen["role_head_weights_sha256"]
    assert sha256_file(ART / "terminal_workload.json") == frozen["terminal_workload_sha256"]
    assert sha256_file(ART / "terminal_witnesses.json") == frozen["terminal_witnesses_sha256"]

    leaderboard = json.loads((ROOT / "leaderboard.json").read_text(encoding="utf-8"))
    anatomy = json.loads((ROOT / "error_anatomy.json").read_text(encoding="utf-8"))
    pareto = json.loads((ROOT / "pareto.json").read_text(encoding="utf-8"))

    # Reconcile depth=32 leaderboard denominators against error_anatomy.json
    lb_32 = {(r["split"], r["system_id"]): r for r in leaderboard if r["depth"] == 32}
    for split_key, split_name in [("dev", "dev_wild"), ("terminal", "terminal_wild")]:
        expected_ans = 160 if split_key == "dev" else 200
        expected_insuff = 20 if split_key == "dev" else 25
        for sys_id, recs in anatomy[split_key].items():
            row = lb_32[(split_name, sys_id)]
            ans_recs = [r for r in recs if r["outcome"] != "insufficient"]
            ins_recs = [r for r in recs if r["outcome"] == "insufficient"]
            assert len(ans_recs) == expected_ans
            assert len(ins_recs) == expected_insuff
            comp_packed = sum(1 for r in ans_recs if r["complete_packed"])
            comp_std = sum(1 for r in ans_recs if r["complete_std_proxy"])
            false_suff = sum(1 for r in recs if r["false_sufficiency"])
            assert abs(row["complete_delivery_packed"] - comp_packed / expected_ans) < 1e-9
            assert abs(row["complete_delivery_std_proxy"] - comp_std / expected_ans) < 1e-9
            assert row["false_sufficiency_count"] == false_suff

    # Verify Pareto dominance integrity
    for sp in ["dev_wild", "terminal_wild"]:
        for dp in [24, 32]:
            pts = [p for p in pareto if p["split"] == sp and p["depth"] == dp]
            assert any(p["is_pareto_optimal"] for p in pts), f"no pareto points for {sp} d={dp}"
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
                    assert not dom, f"Pareto violation: {pj['system_id']} dominates {pi['system_id']}"

    # Verify read-only repo paths were untouched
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
        ["git", "-C", str(REPO_ROOT), "diff", "--name-only", "--", "phoenix-native", "experiments/fabrique-runtime-00", "experiments/ff-lfm3-09"],
        capture_output=True,
        text=True,
        check=True,
    )
    assert not git_diff.stdout.strip(), f"Tracked files modified in read-only dependencies: {git_diff.stdout}"

    wild_start = (ROOT / "Cargo.toml").stat().st_mtime
    for ro_dir in [REPO_ROOT / "experiments" / "fabrique-runtime-00", REPO_ROOT / "experiments" / "ff-lfm3-09"]:
        for p in ro_dir.rglob("*"):
            if p.is_file():
                assert p.stat().st_mtime <= wild_start + 1.0, f"Read-only file touched after WILD-01 start: {p}"

    print("PASS: WILD-01 independent audit verified contracts, disjointness, hashes, denominators, Pareto frontier, and isolation.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
