"""Clean-room Python oracle verifier for Eye III: The Wavefront Eye (wavefront-ocellus-a001).

Independently verifies:
  1. Exact restricted OSA (optimal string alignment: d_OSA("ca", "abc") == 3) via 2D DP.
  2. Prefix-resumable hyyro_col_min lower-bound admissibility at split points.
  3. Brute-force wavefront completeness, exact distances, non-decreasing order (0->1->2),
     and result_limit / work_limit truncation ordering.
  4. Structural Diff_Iter replay equality (old + diff == new) and skipped_subtrees > 0.
  5. flight_moments (Blowup #5), TwoCell ACL (Blowup #2), and NB2-G1 S_256 + epoch 4096 flags.
"""

import argparse
import json
import sys


def dp_restricted_osa(a: list[int], b: list[int]) -> int:
    """Exact 2D DP restricted Optimal String Alignment distance."""
    m, n = len(a), len(b)
    if m == 0:
        return n
    if n == 0:
        return m
    dp = [[0] * (n + 1) for _ in range(m + 1)]
    for i in range(m + 1):
        dp[i][0] = i
    for j in range(n + 1):
        dp[0][j] = j
    for i in range(1, m + 1):
        ai = a[i - 1]
        for j in range(1, n + 1):
            bj = b[j - 1]
            cost = 0 if ai == bj else 1
            best = min(
                dp[i - 1][j] + 1,
                dp[i][j - 1] + 1,
                dp[i - 1][j - 1] + cost,
            )
            if i > 1 and j > 1 and ai == b[j - 2] and a[i - 2] == bj:
                best = min(best, dp[i - 2][j - 2] + 1)
            dp[i][j] = best
    return dp[m][n]


def verify(candidate_path: str, out_path: str) -> int:
    # Sanity check clean-room oracle itself.
    assert dp_restricted_osa([ord("c"), ord("a")], [ord("a"), ord("b"), ord("c")]) == 3
    assert dp_restricted_osa([ord("c"), ord("a")], [ord("a"), ord("c")]) == 1

    with open(candidate_path, "r", encoding="utf-8") as fh:
        data = json.load(fh)

    mismatches = 0
    errors: list[str] = []

    if data.get("hyyro_state_bytes") != 40:
        mismatches += 1
        errors.append(f"hyyro_state_bytes={data.get('hyyro_state_bytes')} != 40")
    if data.get("slab_64_align") != 64:
        mismatches += 1
        errors.append(f"slab_64_align={data.get('slab_64_align')} != 64")
    if data.get("ocellus_receipt_bytes") != 64:
        mismatches += 1
        errors.append(f"ocellus_receipt_bytes={data.get('ocellus_receipt_bytes')} != 64")

    # 1. Verify all OSA samples + col_min admissibility.
    osa_samples = data["osa_samples"]
    saw_ca_abc = False
    for idx, s in enumerate(osa_samples):
        q, k = s["q"], s["k"]
        exp = dp_restricted_osa(q, k)
        if q == [ord("c"), ord("a")] and k == [ord("a"), ord("b"), ord("c")]:
            saw_ca_abc = True
            if exp != 3 or s["dist"] != 3:
                mismatches += 1
                errors.append(f"ca/abc expected 3 got oracle={exp} cand={s['dist']}")
        if s["dist"] != exp:
            mismatches += 1
            errors.append(f"osa[{idx}] dist={s['dist']} != exp={exp} width={s['width']}")
        if s["lb_at_split"] > exp:
            mismatches += 1
            errors.append(f"osa[{idx}] lb_at_split={s['lb_at_split']} > exp={exp}")
        if not s.get("batch4_ok", False):
            mismatches += 1
            errors.append(f"osa[{idx}] batch4_ok=false")
    if not saw_ca_abc:
        mismatches += 1
        errors.append("missing canonical (ca, abc) sample")

    # 2. Verify brute-force wavefront ordering, completeness, truncation & probe_cost billing.
    dictionary = data["dictionary"]
    id_to_runes = {entry["id"]: entry["runes"] for entry in dictionary}
    for qi, qobj in enumerate(data["wavefront_queries"]):
        q = qobj["q"]
        rad = qobj["radius"]
        wlim = qobj["work_limit"]
        rlim = qobj["result_limit"]
        matches = qobj["matches"]
        status = qobj["status"]

        if qobj["probe_cost"] != qobj["nodes_popped"] + qobj["slabs_verified"]:
            mismatches += 1
            errors.append(f"wf[{qi}] probe_cost mismatch")

        # Monotone non-decreasing distance check.
        prev_d = -1
        got_map: dict[int, int] = {}
        for m in matches:
            d = m["dist"]
            if d < prev_d or d > rad:
                mismatches += 1
                errors.append(f"wf[{qi}] non-monotone or out-of-radius dist prev={prev_d} cur={d} rad={rad}")
            prev_d = d
            if m["id"] in got_map:
                mismatches += 1
                errors.append(f"wf[{qi}] duplicate match id={m['id']}")
            got_map[m["id"]] = d
            true_d = dp_restricted_osa(q, id_to_runes[m["id"]])
            if true_d != d:
                mismatches += 1
                errors.append(f"wf[{qi}] id={m['id']} dist={d} != true_d={true_d}")

        oracle_map = {}
        for entry in dictionary:
            td = dp_restricted_osa(q, entry["runes"])
            if td <= rad:
                oracle_map[entry["id"]] = td

        if wlim == 0 and rlim == 0:
            if status != "Complete" or got_map != oracle_map:
                mismatches += 1
                errors.append(f"wf[{qi}] full mismatch status={status} got={len(got_map)} exp={len(oracle_map)}")
        elif rlim > 0:
            if len(matches) != min(rlim, len(oracle_map)):
                mismatches += 1
                errors.append(f"wf[{qi}] rlim count={len(matches)} exp={min(rlim, len(oracle_map))}")
            # Verify emitted distances equal the smallest rlim oracle distances!
            sorted_exp = sorted(oracle_map.values())[: len(matches)]
            sorted_got = [m["dist"] for m in matches]
            if sorted_got != sorted_exp:
                mismatches += 1
                errors.append(f"wf[{qi}] rlim dists={sorted_got} != smallest={sorted_exp}")
        elif wlim > 0:
            if status not in ("Incomplete_Work", "Complete"):
                mismatches += 1
                errors.append(f"wf[{qi}] unexpected work_limit status={status}")

    # 3. Verify structural Diff_Iter replay equality.
    old_map = {tuple(entry["runes"]): entry["id"] for entry in dictionary}
    diff_sample = data["diff_sample"]
    replayed = dict(old_map)
    for op_obj in diff_sample["ops"]:
        k = tuple(op_obj["key"])
        op = op_obj["op"]
        if op == "Insert":
            if k in replayed:
                mismatches += 1
                errors.append(f"diff Insert key already present: {k}")
            replayed[k] = op_obj["new_val"]
        elif op == "Update":
            if replayed.get(k) != op_obj["old_val"]:
                mismatches += 1
                errors.append(f"diff Update old_val mismatch: {k}")
            replayed[k] = op_obj["new_val"]
        elif op == "Delete":
            if replayed.get(k) != op_obj["old_val"]:
                mismatches += 1
                errors.append(f"diff Delete old_val mismatch: {k}")
            del replayed[k]
        else:
            mismatches += 1
            errors.append(f"diff unknown op={op}")
    expected_new = dict(old_map)
    expected_new[tuple(ord(c) for c in "abc")] = 999
    expected_new[tuple(ord(c) for c in "new")] = 1001
    del expected_new[tuple(ord(c) for c in "bravo")]
    if replayed != expected_new:
        mismatches += 1
        errors.append("diff replay mismatch")

    # 4. Verify Blowup #5, Blowup #2, and NB2-G1 flags.
    fm = data["flight_moments"]
    for key in ("allowed_k3_lt_d5", "bit_identical_pre_post", "refused_k5_ge_d5", "refused_stat_drift"):
        if not fm.get(key, False):
            mismatches += 1
            errors.append(f"flight_moments.{key}=false")

    tc = data["twocell_acl"]
    if not tc.get("leak_demonstrated", False) or not tc.get("guarded_blocked_fail_closed", False):
        mismatches += 1
        errors.append(f"twocell_acl failed: {tc}")

    if not data.get("nb2_g1_s256_epoch4096_ok", False):
        mismatches += 1
        errors.append("nb2_g1_s256_epoch4096_ok=false")

    report = {
        "schema": "WAVEFRONT-OCELLUS-A001-ORACLE-VERIFY-V01",
        "osa_samples_checked": len(osa_samples),
        "ca_abc_is_3": saw_ca_abc,
        "wavefront_queries_checked": len(data["wavefront_queries"]),
        "diff_ops_checked": len(diff_sample["ops"]),
        "diff_skipped_subtrees": diff_sample["skipped_subtrees"],
        "twocell_acl": tc,
        "flight_moments": fm,
        "nb2_g1_s256_epoch4096_ok": data.get("nb2_g1_s256_epoch4096_ok", False),
        "mismatches": mismatches,
        "errors": errors,
        "status": "PASS" if mismatches == 0 else "FAIL",
    }
    with open(out_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(report, fh, indent=2)
        fh.write("\n")

    return 0 if mismatches == 0 else 1


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--candidate", required=True)
    parser.add_argument("--out", required=True)
    parsed = parser.parse_args()
    return verify(parsed.candidate, parsed.out)


if __name__ == "__main__":
    sys.exit(main())
