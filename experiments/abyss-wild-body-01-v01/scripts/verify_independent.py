"""Independent standard-library parity checks for the Wild Body bounded evidence."""
from __future__ import annotations

import hashlib
import itertools
import json
from functools import lru_cache
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def parse_pack(path: Path):
    image = path.read_bytes()
    entries = []
    cursor = 0
    while cursor < len(image):
        end = image.find(b"\n", cursor)
        if end < 0:
            raise ValueError("header terminator missing")
        header = json.loads(image[cursor:end])
        payload_start = end + 1
        payload_end = payload_start + header["payload_bytes"]
        if payload_end > len(image):
            raise ValueError("payload exceeds image")
        entries.append({"header_offset": cursor, "payload_offset": payload_start,
                        "payload_end": payload_end, "header": header,
                        "payload": image[payload_start:payload_end]})
        cursor = payload_end
    return image, entries


def verify_merkle(report, entries):
    auth = report["authentication"]
    generation = auth["generation"].encode("utf-8")
    witnesses = auth["proofs"]
    if len(witnesses) != len(entries):
        raise AssertionError("proof witness count mismatch")
    leaves = []
    for i, (witness, entry) in enumerate(zip(witnesses, entries)):
        h = entry["header"]
        if witness["local_id"] != h["local_id"] or witness["revision_id"] != h["revision_id"]:
            raise AssertionError("proof identity mismatch")
        payload_digest = sha(entry["payload"])
        if payload_digest != h["payload_sha256"] or payload_digest != witness["payload_sha256"]:
            raise AssertionError("payload digest mismatch")
        fields = [witness["local_id"].encode(), witness["revision_id"].encode(), payload_digest.encode()]
        leaf_material = b"\x00" + generation + i.to_bytes(8, "little")
        for field in fields:
            leaf_material += len(field).to_bytes(8, "little") + field
        current = hashlib.sha256(leaf_material).digest()
        leaves.append(current)
        proof = witness["proof"]
        if proof["index"] != i or proof["leaf_count"] != len(entries) or proof["generation"] != auth["generation"]:
            raise AssertionError("proof coordinates/generation mismatch")
        index = i
        width = len(entries)
        for sibling_hex in proof["siblings"]:
            sibling = bytes.fromhex(sibling_hex)
            left, right = (sibling, current) if index & 1 else (current, sibling)
            current = hashlib.sha256(b"\x01" + left + right).digest()
            index //= 2
            width = (width + 1) // 2
        if width != 1 or current.hex() != auth["root_sha256"]:
            raise AssertionError(f"selected proof failed for {witness['local_id']}")
    level = leaves
    while len(level) > 1:
        nxt = []
        for i in range(0, len(level), 2):
            left = level[i]
            right = level[i + 1] if i + 1 < len(level) else left
            nxt.append(hashlib.sha256(b"\x01" + left + right).digest())
        level = nxt
    if level[0].hex() != auth["root_sha256"]:
        raise AssertionError("independent root mismatch")
    return len(witnesses)


def exact_gap_frontier(ranges, setup):
    n = len(ranges)
    dp = [0] + [10**30] * n
    previous = [-1] * (n + 1)
    for j in range(1, n + 1):
        for i in range(j):
            extent = ranges[j - 1][1] - ranges[i][0]
            value = dp[i] + extent + setup
            if value < dp[j]:
                dp[j], previous[j] = value, i
    groups = []
    j = n
    while j:
        i = previous[j]
        groups.append((i, j))
        j = i
    groups.reverse()
    acquired = sum(ranges[j - 1][1] - ranges[i][0] for i, j in groups)
    requested = sum(b - a for a, b in ranges)
    return {"cost_units": dp[n], "acquisitions": len(groups), "materialized_bytes": acquired,
            "added_gap_bytes": acquired - requested}


def conditional_oracle(answer_fn, layout, costs=(1, 1)):
    worlds = [(x, y, z) for x in (0, 1) for y in (0, 1) for z in (0, 1)]
    answers = [answer_fn(w) for w in worlds]
    @lru_cache(None)
    def solve(mask, acquired):
        ids = [i for i in range(len(worlds)) if mask & (1 << i)]
        if len({answers[i] for i in ids}) == 1:
            return 0
        best = 10**30
        for block in (0, 1):
            if acquired & (1 << block):
                continue
            obs = [i for i, b in enumerate(layout) if b == block]
            groups = {}
            for wi in ids:
                key = tuple(worlds[wi][o] for o in obs)
                groups.setdefault(key, 0)
                groups[key] |= 1 << wi
            branch_cost = sum(solve(child, acquired | (1 << block)) for child in groups.values())
            best = min(best, len(ids) * costs[block] + branch_cost)
        return best
    return solve((1 << len(worlds)) - 1, 0)


def main():
    report_path = ROOT / "results/WB-PE-01-TO-05-NATIVE-RECEIPT-V04.json"
    report = json.loads(report_path.read_text(encoding="utf-8"))
    image, entries = parse_pack(ROOT / "data/physical-mirror-v01.pack")
    if sha(image) != report["pack"]["pack_sha256"]:
        raise AssertionError("packed image digest mismatch")
    if sum(len(e["payload"]) for e in entries) != report["population_payload_bytes"]:
        raise AssertionError("packed payload length mismatch")
    population = json.loads((ROOT / "WB-01-POPULATION-MANIFEST-V01.json").read_text(encoding="utf-8"))
    by_id = {e["header"]["local_id"]: e for e in entries}
    linear_answers = []
    indexed_answers = {}
    for task in population["tasks"]:
        query = task["target_local_id"] if task["kind"] == "exact_record_identity" else task["query_title"]
        found = None
        for entry in entries:
            key = entry["header"]["local_id"] if task["kind"] == "exact_record_identity" else entry["header"]["title"]
            if key == query and entry["header"]["local_id"] == task["target_local_id"]:
                found = entry
                break
        idx = by_id.get(task["target_local_id"])
        if found is None or idx is None or found is not idx:
            raise AssertionError(f"independent identity lookup mismatch: {task['task_id']}")
        h = idx["header"]
        ans = {"task_id": task["task_id"], "local_id": h["local_id"], "revision_id": h["revision_id"],
               "payload_sha256": h["payload_sha256"], "payload_bytes": h["payload_bytes"],
               "payload_offset": idx["payload_offset"]}
        linear_answers.append(ans)
        indexed_answers[task["task_id"]] = ans
    if linear_answers != report["task_answers"] or len(indexed_answers) != report["parity"]["matches"]:
        raise AssertionError("independent task output parity mismatch")
    proof_count = verify_merkle(report, entries)
    for control in report["authentication"]["controls"]:
        if control["expected"] != control["observed"]:
            raise AssertionError(f"Rust authentication control failure: {control['case']}")
    ranges = [(e["payload_offset"], e["payload_end"]) for e in entries]
    block_checks = []
    for expected in report["block_frontier"]:
        size = expected["block_size"]
        blocks = set()
        for start, end in ranges:
            blocks.update(range(start // size, (end - 1) // size + 1))
        actual = {"distinct_blocks": len(blocks), "requested_unique_payload_bytes": sum(b - a for a, b in ranges),
                  "materialized_bytes": len(blocks) * size}
        for key, value in actual.items():
            if expected[key] != value:
                raise AssertionError(f"block parity mismatch: {size=} {key=}")
        block_checks.append(actual)
    gap_checks = []
    for expected in report["gap_frontier"]:
        actual = exact_gap_frontier(ranges, expected["setup_equivalent_bytes"])
        for key in ("acquisitions", "materialized_bytes", "added_gap_bytes"):
            if expected[key] != actual[key]:
                raise AssertionError(f"gap parity mismatch: {expected=} {actual=}")
        gap_checks.append(actual)

    layouts = [(0, 0, 1), (0, 1, 1), (0, 0, 1)]
    answer_fns = [lambda w: w[1] if w[0] == 0 else 2 + w[2],
                  lambda w: w[1] if w[0] == 0 else 2 + w[2],
                  lambda w: w[0] ^ w[1] ^ w[2]]
    conditional_checks = []
    for row, layout, answer_fn in zip(report["conditional_demo"], layouts, answer_fns):
        weighted = conditional_oracle(answer_fn, layout)
        if row["weighted_adaptive_cost"] != weighted:
            raise AssertionError(f"conditional policy parity mismatch: {row=}, {weighted=}")
        conditional_checks.append({"layout": layout, "weighted_adaptive_cost": weighted,
                                   "full_fixed_cost": row["full_fixed_cost"]})

    # Independent exact balanced partition check for the small Rust placement unit fixture.
    requests = [(1, (0, 1)), (1, (2, 3))]
    costs = []
    feasible = 0
    for tail in itertools.product((0, 1), repeat=3):
        assignment = (0,) + tail
        loads = [assignment.count(b) for b in (0, 1)]
        if max(loads) > 2 or min(loads) == 0:
            continue
        feasible += 1
        cost = sum(weight * len({assignment[i] for i in items}) for weight, items in requests)
        costs.append(cost)
    if feasible != 3 or min(costs) != 2:
        raise AssertionError("small exact placement oracle mismatch")

    source_manifest = json.loads((ROOT / "WB-00-SOURCE-MANIFEST-V01.json").read_text(encoding="utf-8"))
    verified_sources = 0
    for row in source_manifest["population_records"]:
        raw = (ROOT / row["path"]).read_bytes()
        if len(raw) != row["payload_bytes"] or sha(raw) != row["payload_sha256"]:
            raise AssertionError(f"population source mismatch: {row['local_id']}")
        verified_sources += 1
    for row in source_manifest["inheritance_pins"]:
        name = row["local_id"] + ".txt"
        raw = (ROOT / "data/inheritance" / name).read_bytes()
        if len(raw) != row["payload_bytes"] or sha(raw) != row["payload_sha256"]:
            raise AssertionError(f"inheritance source mismatch: {row['local_id']}")
        verified_sources += 1
    old_env = json.loads((ROOT / "data/revisions/WB-04-OLDER-REVISION-EXACT-READBACK-V01.json").read_text(encoding="utf-8"))
    old_bytes = (ROOT / "data/revisions/abyss-dynamic-eye-de01-evidence-index-v01-A001.txt").read_bytes()
    if len(old_bytes) != old_env["payload_bytes"] or sha(old_bytes) != old_env["payload_sha256"]:
        raise AssertionError("older historical revision parity mismatch")
    replacement_image, replacement_entries = parse_pack(ROOT / "data/physical-mirror-generation-02-synthetic.pack")
    lifecycle = report["lifecycle"]
    if sha(image) != lifecycle["predecessor_sha256"] or sha(replacement_image) != lifecycle["successor_sha256"]:
        raise AssertionError("generation replacement digest mismatch")
    if len(replacement_entries) != len(entries) or sum(len(e["payload"]) for e in replacement_entries) != sum(len(e["payload"]) for e in entries):
        raise AssertionError("generation replacement reconstruction dimensions mismatch")
    changed = [i for i, (a, b) in enumerate(zip(entries, replacement_entries))
               if a["header"]["payload_sha256"] != b["header"]["payload_sha256"]]
    if len(changed) != 1 or lifecycle["changed_records"] != 1 or lifecycle["changed_payload_bytes"] != 1:
        raise AssertionError("synthetic mutation change set mismatch")
    changed_bytes = sum(x != y for x, y in zip(entries[changed[0]]["payload"], replacement_entries[changed[0]]["payload"]))
    if changed_bytes != 1:
        raise AssertionError("synthetic mutation changed more or fewer than one payload byte")
    if any(entries[i]["payload"] != replacement_entries[i]["payload"] for i in range(len(entries)) if i not in changed):
        raise AssertionError("synthetic generation modified an unrelated payload")
    next_witnesses = lifecycle["successor_proofs"]
    if len(next_witnesses) != len(replacement_entries):
        raise AssertionError("successor proof count mismatch")
    next_level = []
    next_generation = lifecycle["successor_generation"].encode()
    for i, (witness, entry) in enumerate(zip(next_witnesses, replacement_entries)):
        h = entry["header"]
        digest = sha(entry["payload"])
        if witness["local_id"] != h["local_id"] or witness["revision_id"] != h["revision_id"] or digest != witness["payload_sha256"] or digest != h["payload_sha256"]:
            raise AssertionError("successor proof source binding mismatch")
        fields = [witness["local_id"].encode(), witness["revision_id"].encode(), digest.encode()]
        leaf_data = b"\x00" + next_generation + i.to_bytes(8, "little")
        for field in fields:
            leaf_data += len(field).to_bytes(8, "little") + field
        current = hashlib.sha256(leaf_data).digest()
        next_level.append(current)
        index = i
        width = len(replacement_entries)
        for sibling_hex in witness["proof"]["siblings"]:
            sibling = bytes.fromhex(sibling_hex)
            left, right = (sibling, current) if index & 1 else (current, sibling)
            current = hashlib.sha256(b"\x01" + left + right).digest()
            index //= 2
            width = (width + 1) // 2
        if width != 1 or current.hex() != lifecycle["successor_authentication_root"]:
            raise AssertionError("successor Merkle proof mismatch")
    while len(next_level) > 1:
        next_level = [hashlib.sha256(b"\x01" + next_level[i] + (next_level[i + 1] if i + 1 < len(next_level) else next_level[i])).digest()
                      for i in range(0, len(next_level), 2)]
    if next_level[0].hex() != lifecycle["successor_authentication_root"]:
        raise AssertionError("successor Merkle root mismatch")

    receipt = {
        "schema": "abyss.wild_body.independent_parity.v1",
        "campaign": "abyss-wild-body-01-v01",
        "status": "PASS_BOUNDED_CONTROLS",
        "independent_implementation": "Python 3 standard library; separate from Rust candidate and proof constructor",
        "checks": {"source_records": verified_sources, "historical_revision": 1, "task_answers": len(linear_answers), "selected_merkle_proofs": proof_count,
                   "block_sizes": len(block_checks), "coalescer_settings": len(gap_checks),
                   "conditional_layouts": len(conditional_checks), "balanced_partitions": feasible, "mutation_generations": 2,
                   "balanced_placement_minimum_cost": min(costs)},
        "conditional_reference": conditional_checks,
        "gap_reference": gap_checks,
        "limitations": ["Independent parity covers only the frozen 24-record local mirror and stated synthetic controls.",
                        "The finite-world policy oracle is bounded to three binary observations and eight worlds.",
                        "The balanced placement reference is the four-item, two-block unit fixture; it is not a scale result."]
    }
    (ROOT / "results/WB-05-INDEPENDENT-PARITY-RECEIPT-V04.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
