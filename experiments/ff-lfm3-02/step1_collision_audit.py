"""Step 1 Diagnostic: Semantic-collision and split-diversity audit on FF-LFM3-01 inputs."""
from collections import Counter, defaultdict

from common02 import ARTIFACTS_DIR, ensure_02_dirs, write_json
import run_01
import worlds_00ab as w00
import worlds_01 as w01

LABELS = w00.LABELS


def _neural_head_target(row: dict) -> int:
    """Ground-truth target that the neural head itself must predict (before UB-07 NOT inversion)."""
    y = int(row["label"])
    if row.get("operator_id") == "NOT":
        return 1 if y == 0 else (0 if y == 1 else 2)
    return y


def audit_mode(rows_by_split: dict[str, list[dict]], mode: str) -> dict:
    by_prompt = defaultdict(list)
    split_unique = {}

    for split_name, rows in rows_by_split.items():
        prompts_in_split = set()
        for r in rows:
            obs, q = r["observation_text"], r["question"]
            if mode == "role_only":
                n_obs, n_q = w01.normalize_roles(obs, q, strip_non_holds=False)
            elif mode == "item_only":
                n_obs, n_q = w01.select_item_conditioned(obs, q), q
            elif mode == "composed":
                n_obs, n_q = w01.normalize_roles(obs, q, strip_non_holds=True)
            else:
                raise ValueError(mode)
            prompt = w00.make_prompt_formats(n_obs, n_q)["E_first_text"]
            prompts_in_split.add(prompt)
            by_prompt[prompt].append(
                {
                    "split": split_name,
                    "view": r["view"],
                    "family_id": r["family_id"],
                    "neural_target": _neural_head_target(r),
                    "final_label": int(r["label"]),
                    "completeness_bit": int(r["completeness_bit"]),
                    "operator_id": r.get("operator_id", "IDENTITY"),
                }
            )
        split_unique[split_name] = {
            "rows": len(rows),
            "unique_prompts": len(prompts_in_split),
            "diversity_ratio": len(prompts_in_split) / len(rows),
            "prompts": prompts_in_split,
        }

    # Check label collisions and meaning/completeness collisions per distinct prompt.
    label_collisions = []
    completeness_collisions = []
    freq_rows = []
    for prompt, recs in by_prompt.items():
        targets = sorted({x["neural_target"] for x in recs})
        comps = sorted({x["completeness_bit"] for x in recs})
        views = sorted({x["view"] for x in recs})
        splits = sorted({x["split"] for x in recs})
        if len(targets) > 1:
            label_collisions.append(
                {
                    "prompt": prompt,
                    "neural_targets": [LABELS[t] for t in targets],
                    "views": views,
                    "splits": splits,
                    "count": len(recs),
                }
            )
        if len(comps) > 1:
            completeness_collisions.append(
                {
                    "prompt": prompt,
                    "completeness_bits": comps,
                    "views": views,
                    "count": len(recs),
                }
            )
        freq_rows.append(
            {
                "count": len(recs),
                "neural_targets": [LABELS[t] for t in targets],
                "splits": splits,
                "views": views,
                "prompt": prompt,
            }
        )

    freq_rows.sort(key=lambda x: -x["count"])

    # Exact string overlap between TRAIN and EVAL splits.
    p_01_tr = split_unique["01-TRAIN"]["prompts"]
    p_00_tr = split_unique["00-TRAIN"]["prompts"]
    p_01_ev = split_unique["01-EVAL"]["prompts"]

    ev01_view_overlap_with_01_tr = {}
    for r in rows_by_split["01-EVAL"]:
        obs, q = r["observation_text"], r["question"]
        if mode == "role_only":
            n_obs, n_q = w01.normalize_roles(obs, q, strip_non_holds=False)
        elif mode == "item_only":
            n_obs, n_q = w01.select_item_conditioned(obs, q), q
        else:
            n_obs, n_q = w01.normalize_roles(obs, q, strip_non_holds=True)
        prompt = w00.make_prompt_formats(n_obs, n_q)["E_first_text"]
        ev01_view_overlap_with_01_tr.setdefault(r["view"], [0, 0])
        ev01_view_overlap_with_01_tr[r["view"]][1] += 1
        if prompt in p_01_tr:
            ev01_view_overlap_with_01_tr[r["view"]][0] += 1

    split_summary = {
        k: {kk: vv for kk, vv in v.items() if kk != "prompts"}
        for k, v in split_unique.items()
    }
    return {
        "total_rows": sum(len(v) for v in rows_by_split.values()),
        "total_unique_prompts": len(by_prompt),
        "split_diversity": split_summary,
        "overlap_01_eval_in_01_train_by_view": {
            k: {"matched_in_01_train": v[0], "total": v[1], "rate": v[0] / v[1]}
            for k, v in sorted(ev01_view_overlap_with_01_tr.items())
        },
        "overlap_01_eval_unique_in_00_train": len(p_01_ev & p_00_tr),
        "overlap_01_eval_unique_in_01_train": len(p_01_ev & p_01_tr),
        "neural_target_collision_count": len(label_collisions),
        "neural_target_collisions": label_collisions[:10],
        "completeness_collision_count": len(completeness_collisions),
        "top_10_most_frequent_prompts": freq_rows[:10],
    }


def main():
    ensure_02_dirs()
    tr00, ev00, tr01, ev01 = run_01._build_all_splits()
    rows_by_split = {
        "00-TRAIN": tr00,
        "00-EVAL": ev00,
        "01-TRAIN": tr01,
        "01-EVAL": ev01,
    }
    report = {
        mode: audit_mode(rows_by_split, mode)
        for mode in ("role_only", "item_only", "composed")
    }
    write_json(ARTIFACTS_DIR / "collision_audit.json", report)

    for mode, m in report.items():
        print(f"\n=== COLLISION AUDIT: {mode} ===")
        print(
            f"  total_unique={m['total_unique_prompts']} / {m['total_rows']} "
            f"| target_collisions={m['neural_target_collision_count']} "
            f"| completeness_collisions={m['completeness_collision_count']}"
        )
        for sname, s in m["split_diversity"].items():
            print(f"  {sname:9s}: rows={s['rows']:4d} unique={s['unique_prompts']:4d} ratio={s['diversity_ratio']:.3f}")
        print("  01-EVAL exact match in 01-TRAIN:", {k: round(v["rate"], 3) for k, v in m["overlap_01_eval_in_01_train_by_view"].items()})
        print("  Top 3 prompts:", [(x["count"], x["neural_targets"], x["views"]) for x in m["top_10_most_frequent_prompts"][:3]])


if __name__ == "__main__":
    main()
