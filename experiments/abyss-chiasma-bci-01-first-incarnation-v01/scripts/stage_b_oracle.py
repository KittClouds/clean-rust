from __future__ import annotations
import hashlib
import itertools
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
POP_REL = Path("data/FROZEN-EXPLICIT-MODELS-V01.json")
RUN_DIR = ROOT / "results" / "stage-b-a001"
RUN_RECEIPT = RUN_DIR / "STAGE-B-CANDIDATE-RECEIPT-V01.json"
ORACLE_RECEIPT = RUN_DIR / "STAGE-B-INDEPENDENT-ORACLE-RECEIPT-V01.json"
EXPECTED_POP_SHA = "523c546dd196bdac3522d9963d5b95bd09fc2f9627788d94a8f4a9f7da1e1ea7"


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def output(cell: frozenset[int], verdict: list[int]) -> int:
    value = 0
    for world in cell:
        value |= 1 << verdict[world]
    return value


def successor(cell: frozenset[int], model: dict, operation: str, receipt: int) -> frozenset[int]:
    spec = model["operations"][operation]
    return frozenset(spec["next"][world] for world in cell if spec["receipt"][world] == receipt)


def cell_from_mask(mask: int, n: int) -> frozenset[int]:
    return frozenset(i for i in range(n) if mask & (1 << i))


def mask_from_cell(cell: frozenset[int]) -> int:
    out = 0
    for world in cell:
        out |= 1 << world
    return out


def partition_reference(model: dict) -> list[int]:
    n = model["world_count"]
    cells = [cell_from_mask(i, n) for i in range(1 << n)]
    labels = [output(cell, model["verdict"]) for cell in cells]
    by_label: dict[int, int] = {}
    part = []
    for label in labels:
        part.append(by_label.setdefault(label, len(by_label)))
    while True:
        signatures = []
        for index, cell in enumerate(cells):
            targets = []
            for operation in ("a", "b"):
                for receipt in (0, 1):
                    target = successor(cell, model, operation, receipt)
                    targets.append(part[mask_from_cell(target)])
            signatures.append((labels[index], tuple(targets)))
        table: dict[tuple, int] = {}
        refined = [table.setdefault(signature, len(table)) for signature in signatures]
        same_relation = all((part[i] == part[j]) == (refined[i] == refined[j])
                            for i in range(len(cells)) for j in range(i))
        if same_relation:
            return refined
        part = refined


def pair_index(a: int, b: int, count: int) -> int:
    if a > b:
        a, b = b, a
    assert a < b
    return a * (2 * count - a - 1) // 2 + (b - a - 1)


def witness_labels(packet: dict, obstruction: dict) -> None:
    state_a = packet["cell_to_state"][obstruction["left_cell"]]
    state_b = packet["cell_to_state"][obstruction["right_cell"]]
    assert state_a == obstruction["left_state"]
    assert state_b == obstruction["right_state"]
    assert state_a != state_b
    for label in obstruction["labels"]:
        state_a = packet["transitions"][state_a][label]
        state_b = packet["transitions"][state_b][label]
    assert packet["readouts"][state_a] != packet["readouts"][state_b]


def verify_witness_table(packet: dict, raw: bytes) -> int:
    count = packet["quotient_states"]
    expected = count * (count - 1) // 2
    assert packet["witness_records"] == expected
    assert len(raw) == expected * 8
    records = [struct.unpack_from("<HBBI", raw, offset) for offset in range(0, len(raw), 8)]
    assert all(pad == 0 for _, _, pad, _ in records)
    index = 0
    for a in range(count):
        for b in range(a + 1, count):
            distance, label, _, next_pair = records[index]
            if distance == 0:
                assert packet["readouts"][a] != packet["readouts"][b]
                assert label == 255 and next_pair == 0xFFFFFFFF
            else:
                assert label < 4
                x, y = packet["transitions"][a][label], packet["transitions"][b][label]
                assert x != y
                target = pair_index(x, y, count)
                assert next_pair == target
                assert records[target][0] + 1 == distance
            index += 1
    return expected


def incompatibility(model: dict) -> set[tuple[int, int]]:
    n = model["world_count"]
    bad = {(a, b) for a in range(n) for b in range(a + 1, n)
           if model["verdict"][a] != model["verdict"][b]}
    changed = True
    while changed:
        changed = False
        for a in range(n):
            for b in range(a + 1, n):
                if (a, b) in bad:
                    continue
                for operation in ("a", "b"):
                    spec = model["operations"][operation]
                    if spec["receipt"][a] == spec["receipt"][b]:
                        x, y = spec["next"][a], spec["next"][b]
                        pair = (min(x, y), max(x, y))
                        if x != y and pair in bad:
                            bad.add((a, b))
                            changed = True
                            break
    return bad


def compatible(cell: frozenset[int], bad: set[tuple[int, int]]) -> bool:
    return all((min(a, b), max(a, b)) not in bad for a, b in itertools.combinations(cell, 2))


def maximal_regions(model: dict, bad: set[tuple[int, int]]) -> tuple[list[int], int]:
    n = model["world_count"]
    all_cells = [cell_from_mask(mask, n) for mask in range(1 << n)]
    valid = [compatible(cell, bad) for cell in all_cells]
    regions = []
    for mask, cell in enumerate(all_cells):
        if not valid[mask]:
            continue
        if all((mask & (1 << world)) or not valid[mask | (1 << world)] for world in range(n)):
            regions.append(mask)
    return regions, sum(valid)


def post_mask(mask: int, model: dict, operation: str, receipt: int) -> int:
    return mask_from_cell(successor(cell_from_mask(mask, model["world_count"]), model, operation, receipt))


def verify_cover(packet: dict, model: dict) -> int:
    bad = incompatibility(model)
    regions, compatible_count = maximal_regions(model, bad)
    cover = packet["compatible_cover"]
    assert cover["world_pairs"] == model["world_count"] * (model["world_count"] - 1) // 2
    assert cover["incompatible_world_pairs"] == len(bad)
    assert cover["compatible_cells"] == compatible_count
    assert cover["maximal_regions"] == regions
    covered = sum(1 for mask in range(1 << model["world_count"])
                  if compatible(cell_from_mask(mask, model["world_count"]), bad)
                  and any(mask & ~region == 0 for region in regions))
    assert covered == compatible_count == cover["compatible_cells_covered"]
    successor_checks = 0
    for region in regions:
        for operation in ("a", "b"):
            for receipt in (0, 1):
                after = post_mask(region, model, operation, receipt)
                assert compatible(cell_from_mask(after, model["world_count"]), bad)
                assert any(after & ~larger == 0 for larger in regions)
                successor_checks += 1
    assert successor_checks == cover["maximal_region_successors_checked"]
    assert cover["coverage_holds"] and cover["successor_closure_holds"]
    return successor_checks


def factor_signature(cell: frozenset[int], menu: int, dimensions: int) -> tuple[int, ...]:
    values = []
    for axis in range(dimensions):
        if not menu & (1 << axis):
            continue
        seen = 0
        for world in cell:
            seen |= 1 << ((world >> axis) & 1)
        values.append(seen)
    return tuple(values)


def factor_reconstruction(signature: tuple[int, ...], menu: int, n: int, dimensions: int) -> frozenset[int]:
    result = set()
    for world in range(n):
        index = 0
        keep = True
        for axis in range(dimensions):
            if not menu & (1 << axis):
                continue
            if not signature[index] & (1 << ((world >> axis) & 1)):
                keep = False
                break
            index += 1
        if keep:
            result.add(world)
    return frozenset(result)


def obstruction_matches(packet: dict, obstruction: dict | None) -> None:
    if obstruction is not None:
        witness_labels(packet, obstruction)


def verify_hull(packet: dict, model: dict) -> tuple[int, int, int, int]:
    n = model["world_count"]
    cells = 1 << n
    q = packet["cell_to_state"]
    def hull(mask: int) -> int:
        state = q[mask]
        out = 0
        for other in range(cells):
            if q[other] == state:
                out |= other
        return out
    extensive = idempotent = monotone = forward = 0
    for cell in range(cells):
        h = hull(cell)
        assert cell & ~h == 0
        extensive += 1
        assert hull(h) == h
        idempotent += 1
        for larger in range(cells):
            if cell & ~larger == 0:
                assert h & ~hull(larger) == 0
                monotone += 1
        for operation in ("a", "b"):
            for receipt in (0, 1):
                left = hull(post_mask(h, model, operation, receipt))
                right = hull(post_mask(cell, model, operation, receipt))
                assert left == right
                forward += 1
    summary = packet["ocular_hull"]
    assert summary["extensive_checks"] == extensive
    assert summary["idempotence_checks"] == idempotent
    assert summary["monotonicity_checks"] == monotone
    assert summary["forward_completeness_checks"] == forward
    assert summary["all_laws_hold"]
    return extensive, idempotent, monotone, forward


def verify_seams(packet: dict, model: dict) -> tuple[int, int]:
    n = model["world_count"]
    dimensions = (n - 1).bit_length()
    report = packet["factor_seams"]
    assert report["factor_dimension"] == dimensions
    assert report["initialization_population"] == "full_powerset"
    assert len(report["menus"]) == 1 << dimensions
    exact_sum = sufficient_menus = acquisition_obstructions = 0
    for menu_report in report["menus"]:
        menu = menu_report["menu_mask"]
        cells = range(1 << n)
        first_for_view: dict[tuple[int, ...], tuple[int, int]] = {}
        seam_obstruction = view_obstruction = None
        exact_count = 0
        forbidden_checks = forbidden_excluded = 0
        first_unexcluded = None
        q = packet["cell_to_state"]
        def hull(mask: int) -> int:
            state = q[mask]
            result = 0
            for other in range(1 << n):
                if q[other] == state:
                    result |= other
            return result
        reconstruction_ok = view_ok = True
        for mask in cells:
            cell = cell_from_mask(mask, n)
            signature = factor_signature(cell, menu, dimensions)
            cell_hull = hull(mask)
            for world in range(n):
                bit = 1 << world
                if not mask & bit and not cell_hull & bit:
                    forbidden_checks += 1
                    position = 0
                    excluded = False
                    for axis in range(dimensions):
                        if not menu & (1 << axis):
                            continue
                        value = (world >> axis) & 1
                        if not signature[position] & (1 << value):
                            excluded = True
                            break
                        position += 1
                    if excluded:
                        forbidden_excluded += 1
                    elif first_unexcluded is None:
                        first_unexcluded = world
            reconstructed = factor_reconstruction(signature, menu, n, dimensions)
            reconstructed_mask = mask_from_cell(reconstructed)
            if reconstructed_mask == mask:
                exact_count += 1
            if packet["cell_to_state"][reconstructed_mask] != packet["cell_to_state"][mask]:
                reconstruction_ok = False
                if seam_obstruction is None:
                    seam_obstruction = {"left_cell": mask, "right_cell": reconstructed_mask,
                                        "left_state": packet["cell_to_state"][mask],
                                        "right_state": packet["cell_to_state"][reconstructed_mask],
                                        "labels": []}
            state = packet["cell_to_state"][mask]
            prior = first_for_view.get(signature)
            if prior is None:
                first_for_view[signature] = (mask, state)
            elif prior[1] != state:
                view_ok = False
                if view_obstruction is None:
                    view_obstruction = {"left_cell": prior[0], "right_cell": mask,
                                        "left_state": prior[1], "right_state": state,
                                        "labels": []}
        # Candidate obstruction words are checked separately; compare their endpoints and law status here.
        seam_reported = menu_report["first_seam_obstruction"]
        view_reported = menu_report["first_view_obstruction"]
        for expected, actual in ((seam_obstruction, seam_reported), (view_obstruction, view_reported)):
            if expected is None:
                assert actual is None
            else:
                assert actual is not None
                for key in ("left_cell", "right_cell", "left_state", "right_state"):
                    assert actual[key] == expected[key]
                obstruction_matches(packet, actual)
        assert reconstruction_ok == menu_report["reconstruction_language_sufficient"]
        assert view_ok == menu_report["view_language_sufficient"]
        assert reconstruction_ok == view_ok
        assert exact_count == menu_report["exact_reconstruction_cells"]
        assert len(first_for_view) == menu_report["view_signature_classes"]
        assert forbidden_checks == menu_report["forbidden_world_checks"]
        assert forbidden_excluded == menu_report["forbidden_worlds_excluded"]
        assert (forbidden_checks == forbidden_excluded) == menu_report["candidate_exclusion_complete"]
        assert menu_report["candidate_exclusion_complete"] == reconstruction_ok
        assert first_unexcluded == menu_report["first_unexcluded_world"]
        exact_sum += exact_count
        acquisition_obstructions += int(not view_ok)
        sufficient_menus += int(view_ok)
    assert sufficient_menus == sum(bool(row["view_language_sufficient"]) for row in report["menus"])
    assert acquisition_obstructions == report["acquisition_obstruction_count"]
    return exact_sum, sufficient_menus


def model_contract_digest(model: dict, generation: str, population_sha: str) -> str:
    canonical_model = {
        "id": model["id"],
        "stratum": model["stratum"],
        "world_count": model["world_count"],
        "verdict": model["verdict"],
        "operations": {name: model["operations"][name] for name in sorted(model["operations"])},
    }
    encoded = json.dumps(canonical_model, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    material = (b"CHIASMA-BCI01-MODEL-CONTRACT-V01\0" + generation.encode() + b"\0"
                + population_sha.encode() + b"\0"
                + b"complete-output-set-v01;empty=INVALID;unknown=possible-output-set\0"
                + encoded)
    return digest(material)


def verify_model(model: dict, run_row: dict, source_generation: str) -> dict:
    packet_path = RUN_DIR / run_row["packet_file"]
    packet_bytes = packet_path.read_bytes()
    assert digest(packet_bytes) == run_row["packet_sha256"]
    packet = json.loads(packet_bytes)
    assert packet["schema"] == "CHIASMA-BCI01-EXPLICIT-CANDIDATE-PACKET-V01"
    assert packet["model_id"] == model["id"] == run_row["model_id"]
    assert packet["world_count"] == model["world_count"]
    contract_sha = model_contract_digest(model, source_generation, EXPECTED_POP_SHA)
    assert packet["source_generation"] == source_generation
    assert packet["source_population_sha256"] == EXPECTED_POP_SHA
    assert packet["model_contract_sha256"] == run_row["model_contract_sha256"] == contract_sha
    assert packet["task_contract"] == "complete-output-set-v01; empty is INVALID; multi-output is UNKNOWN"
    assert packet["operation_menu"] == ["a/receipt-0", "a/receipt-1", "b/receipt-0", "b/receipt-1"]
    assert packet["initialization_contract"] == "any exact subset of frozen model world IDs, indexed by u8 mask"
    assert packet["arithmetic_model"].startswith("exact finite-set operations")

    n = model["world_count"]
    cells = 1 << n
    q = packet["cell_to_state"]
    assert len(q) == cells
    oracle = partition_reference(model)
    assert all((q[i] == q[j]) == (oracle[i] == oracle[j]) for i in range(cells) for j in range(i))
    assert len(set(q)) == packet["quotient_states"] == len(set(oracle))
    assert len(packet["representatives"]) == packet["quotient_states"]
    assert len(packet["readouts"]) == packet["quotient_states"]
    assert len(packet["transitions"]) == packet["quotient_states"]

    direct_transitions = 0
    for mask in range(cells):
        cell = cell_from_mask(mask, n)
        state = q[mask]
        assert packet["readouts"][state] == output(cell, model["verdict"])
        assert q[packet["representatives"][state]] == state
        for operation_index, operation in enumerate(("a", "b")):
            for receipt in (0, 1):
                after = mask_from_cell(successor(cell, model, operation, receipt))
                label = operation_index * 2 + receipt
                assert packet["transitions"][state][label] == q[after]
                direct_transitions += 1
    assert direct_transitions == n * 0 + cells * 4

    body_raw = (RUN_DIR / packet["runtime_body_file"]).read_bytes()
    assert digest(body_raw) == packet["runtime_body_sha256"] == run_row["runtime_body_sha256"]
    assert len(body_raw) == packet["runtime_body_bytes"] == run_row["runtime_body_bytes"]
    assert body_raw[:4] == b"CHX1" and body_raw[4] == n
    assert body_raw[5:37].hex() == contract_sha
    body_states, body_cells = struct.unpack_from("<HH", body_raw, 37)
    assert body_states == packet["quotient_states"] and body_cells == cells
    offset = 41
    body_q = list(struct.unpack_from(f"<{body_cells}H", body_raw, offset))
    offset += body_cells * 2
    body_readouts = list(body_raw[offset:offset + body_states])
    offset += body_states
    body_transitions = []
    for _ in range(body_states):
        body_transitions.append(list(struct.unpack_from("<4H", body_raw, offset)))
        offset += 8
    assert offset == len(body_raw)
    assert body_q == q and body_readouts == packet["readouts"] and body_transitions == packet["transitions"]
    witness_raw = (RUN_DIR / packet["witness_file"]).read_bytes()
    assert digest(witness_raw) == packet["witness_sha256"] == run_row["witness_sha256"]
    witness_count = verify_witness_table(packet, witness_raw)
    cover_checks = verify_cover(packet, model)
    hull_checks = verify_hull(packet, model)
    seam_count, sufficient_menus = verify_seams(packet, model)
    assert packet["independent_check"]["cells_checked"] == cells
    assert packet["independent_check"]["transitions_checked"] == cells * 4
    assert packet["independent_check"]["witness_pairs_checked"] == witness_count
    assert packet["compiled_runtime_check"]["initial_cells_checked"] == cells
    assert packet["compiled_runtime_check"]["transitions_checked"] == cells * 4
    assert run_row["runtime_transitions_checked"] == cells * 4
    assert run_row["retained_artifact_bytes"] == run_row["packet_bytes"] + run_row["runtime_body_bytes"] + run_row["witness_bytes"]
    assert run_row["cells_checked"] == cells
    assert run_row["transitions_checked"] == cells * 4
    return {"model_id": model["id"], "status": "exact-parity", "cells": cells,
            "transitions": direct_transitions, "quotient_states": packet["quotient_states"],
            "witness_pairs": witness_count, "cover_successor_checks": cover_checks,
            "hull_checks": {"extensive": hull_checks[0], "idempotence": hull_checks[1],
                            "monotonicity": hull_checks[2], "forward_completeness": hull_checks[3]},
            "factor_menus": len(packet["factor_seams"]["menus"]),
            "factor_menus_sufficient": sufficient_menus, "exact_reconstruction_cells_sum": seam_count}


def main() -> None:
    population_path = ROOT / POP_REL
    frozen_before = population_path.read_bytes()
    assert digest(frozen_before) == EXPECTED_POP_SHA
    population = json.loads(frozen_before)
    run = json.loads(RUN_RECEIPT.read_text(encoding="utf-8"))
    assert run["status"] == "completed" and run["qualification"] == "HOLD"
    assert run["frozen_population_sha256"] == EXPECTED_POP_SHA
    assert run["source_generation"] == population["generation"]
    assert run["model_count"] == 64
    assert run["runtime_transitions_checked"] == 65536
    by_id = {m["id"]: m for m in population["models"]}
    assert len(by_id) == 64 and len(run["model_runs"]) == 64
    rows = []
    for summary in run["model_runs"]:
        rows.append(verify_model(by_id[summary["model_id"]], summary, run["source_generation"]))
    assert sum(row["cells"] for row in rows) == 16384
    assert sum(row["transitions"] for row in rows) == 65536
    assert run["feasible_cells_checked"] == 16384
    assert run["transitions_checked"] == run["runtime_transitions_checked"] == 65536
    assert run["total_candidate_artifact_bytes"] == sum(x["retained_artifact_bytes"] for x in run["model_runs"])
    assert all(row["status"] == "exact-parity" for row in rows)
    assert population_path.read_bytes() == frozen_before
    receipt = {"schema": "CHIASMA-BCI01-STAGE-B-INDEPENDENT-ORACLE-RECEIPT-V01",
               "campaign": run["campaign"], "attempt": run["attempt"],
               "status": "verified", "qualification": "HOLD",
               "oracle": "independent Python stdlib set semantics and least-fixed-point refinement",
               "frozen_population_sha256": EXPECTED_POP_SHA,
               "model_count": len(rows), "cells_compared": sum(x["cells"] for x in rows),
               "transitions_compared": sum(x["transitions"] for x in rows),
               "mismatches": 0, "models": rows,
               "frozen_population_unchanged": True}
    encoded = (json.dumps(receipt, indent=2, sort_keys=True) + "\n").encode()
    with ORACLE_RECEIPT.open("xb") as f:
        f.write(encoded)
        f.flush()
    print(json.dumps({"status": "verified", "models": len(rows), "cells": receipt["cells_compared"],
                      "transitions": receipt["transitions_compared"], "mismatches": 0,
                      "receipt_sha256": digest(encoded)}, indent=2))


if __name__ == "__main__":
    main()



