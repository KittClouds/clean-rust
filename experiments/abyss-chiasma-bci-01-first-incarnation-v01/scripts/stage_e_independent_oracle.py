from __future__ import annotations

import argparse
import hashlib
import json
import struct
import time
from pathlib import Path

POP_SHA = "523c546dd196bdac3522d9963d5b95bd09fc2f9627788d94a8f4a9f7da1e1ea7"
PREFIX = b"CHIASMA-BCI01-EXPLICIT-RUNTIME-CONTRACT-V01\0"


def digest_model(model, pop_sha):
    ordered = {
        "id": model["id"],
        "stratum": model["stratum"],
        "world_count": model["world_count"],
        "verdict": model["verdict"],
        "operations": {
            key: {"next": model["operations"][key]["next"], "receipt": model["operations"][key]["receipt"]}
            for key in sorted(model["operations"])
        },
    }
    encoded = json.dumps(ordered, ensure_ascii=False, separators=(",", ":")).encode()
    return hashlib.sha256(PREFIX + pop_sha.encode() + b"\0" + encoded).digest()


def output_mask(model, cell):
    out = 0
    for world, bit in enumerate(model["verdict"]):
        if cell & (1 << world):
            out |= 1 << bit
    return out


def successor(model, cell, operation, receipt):
    op = model["operations"]["ab"[operation]]
    result = 0
    for world in range(model["world_count"]):
        if cell & (1 << world) and op["receipt"][world] == receipt:
            result |= 1 << op["next"][world]
    return result


def decode_body(data, expected_digest, model):
    if len(data) < 41 or data[:4] != b"CHX1":
        raise AssertionError("bad CHX1 header")
    world_count = data[4]
    digest = data[5:37]
    states, cells = struct.unpack_from("<HH", data, 37)
    if world_count != model["world_count"] or digest != expected_digest or cells != 1 << world_count:
        raise AssertionError("CHX1 identity or dimensions mismatch")
    expected_len = 41 + cells * 2 + states + states * 8
    if len(data) != expected_len or not 0 < states <= cells:
        raise AssertionError("CHX1 payload dimensions invalid")
    offset = 41
    cell_to_state = list(struct.unpack_from(f"<{cells}H", data, offset))
    offset += cells * 2
    readouts = list(data[offset:offset + states])
    offset += states
    transitions = []
    for _ in range(states):
        transitions.append(list(struct.unpack_from("<4H", data, offset)))
        offset += 8
    if max(cell_to_state, default=states) >= states or any(x >= states for row in transitions for x in row):
        raise AssertionError("CHX1 target outside state domain")
    return cell_to_state, readouts, transitions


def verify_model(model, row, body_path, pop_sha):
    data = body_path.read_bytes()
    assert hashlib.sha256(data).hexdigest() == row["body_sha256"]
    assert len(data) == row["encoded_body_bytes"]
    mapping, readouts, transitions = decode_body(data, digest_model(model, pop_sha), model)
    for cell, state in enumerate(mapping):
        assert readouts[state] == output_mask(model, cell)
        for operation in range(2):
            for receipt in range(2):
                target_cell = successor(model, cell, operation, receipt)
                target_state = transitions[state][operation * 2 + receipt]
                assert target_state == mapping[target_cell]
                assert readouts[target_state] == output_mask(model, target_cell)
    return mapping, readouts, transitions


def run(root, run_dir):
    started = time.perf_counter_ns()
    population_path = root / "data/FROZEN-EXPLICIT-MODELS-V01.json"
    population_bytes = population_path.read_bytes()
    assert hashlib.sha256(population_bytes).hexdigest() == POP_SHA
    pop = json.loads(population_bytes)
    models = pop["models"]
    receipts = json.loads((run_dir / "EXPLICIT-MODEL-RECEIPTS-V01.json").read_text())
    stage = json.loads((run_dir / "STAGE-E-LIFECYCLE-RECEIPT-V01.json").read_text())
    assert len(models) == len(receipts) == 64
    assert stage["runtime_trajectories"] == 128 and stage["runtime_trajectory_steps"] == 4096
    assert stage["invalid_modeled_evidence_steps"] == 128
    economics = stage["matched_warm_economics"]
    assert len(economics["direct_ns"]) == len(economics["compiled_ns"]) == 64
    assert economics["rounds"] == 64 and economics["untimed_warmup_rounds_per_arm"] == 4
    assert [row["order"] for row in economics["raw_round_receipts"]] == [
        "direct_then_compiled" if i % 2 == 0 else "compiled_then_direct" for i in range(64)
    ]
    assert all(row["events_per_round_per_arm"] == 4096 for row in [economics])
    savings = max(0, economics["direct_p50_ns"] - economics["compiled_p50_ns"])
    expected_break_even = ((economics["construction_plus_full_verification_ns"] + savings - 1) // savings) if savings else None
    assert economics["break_even_4096_event_queries_at_p50"] == expected_break_even
    bodies = []
    for model, row in zip(models, receipts):
        assert row["model_id"] == model["id"] and row["round_trip"]
        assert row["source_contract_sha256"] == digest_model(model, POP_SHA).hex()
        bodies.append(verify_model(model, row, run_dir / row["body_path"], POP_SHA))

    invalid = established = unknown = steps = 0
    for model_index, model in enumerate(models):
        mapping, readouts, transitions = bodies[model_index]
        for local in range(2):
            trajectory = model_index * 2 + local
            initial = 1 << ((trajectory * 73 + 19) % model["world_count"])
            ref_cell = initial
            state = mapping[initial]
            for step in range(32):
                operation = (trajectory + step) % 2
                op = model["operations"]["ab"[operation]]
                available = [r for r in range(2) if any(ref_cell & (1 << w) and op["receipt"][w] == r for w in range(model["world_count"]))]
                if step == 31 and available:
                    receipt = 1 - available[0]
                elif not available:
                    receipt = (trajectory + step) % 2
                else:
                    receipt = available[(trajectory + step) % len(available)]
                ref_cell = successor(model, ref_cell, operation, receipt)
                state = transitions[state][operation * 2 + receipt]
                assert state == mapping[ref_cell]
                mask = readouts[state]
                assert mask == output_mask(model, ref_cell)
                invalid += mask == 0
                established += mask in (1, 2)
                unknown += mask == 3
                steps += 1
    assert (invalid, established, unknown, steps) == (128, 3968, 0, 4096)

    checkpoint = json.loads((run_dir / "EXPLICIT-CHECKPOINT-V01.json").read_text())
    model = next(x for x in models if x["id"] == checkpoint["model_id"])
    assert checkpoint["population_generation_sha256"] == POP_SHA
    assert checkpoint["contract_sha256"] == digest_model(model, POP_SHA).hex()
    data = bytes(checkpoint["body_bytes"])
    assert hashlib.sha256((run_dir / "EXPLICIT-CHECKPOINT-V01.json").read_bytes()).hexdigest() == stage["checkpoint_sha256"]
    mapping, readouts, transitions = decode_body(data, digest_model(model, POP_SHA), model)
    state = mapping[checkpoint["initial_cell"]]
    for event in checkpoint["history"]:
        state = transitions[state][event["operation"] * 2 + event["receipt"]]
    assert state == checkpoint["expected_state"] and checkpoint["cursor"] == len(checkpoint["history"])
    restore = stage["fresh_process_restore"]
    assert restore["status"] == "RESTORED_AND_VERIFIED" and restore["state_id"] == state
    assert restore["source_generation_sha256"] == POP_SHA

    output = {
        "schema": "CHIASMA-BCI01-STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01",
        "reference": "Python direct finite-set evaluator and independent CHX1 binary parser",
        "population_sha256": POP_SHA,
        "models": len(models),
        "compiled_binary_bodies_checked": len(bodies),
        "compiled_body_bytes": economics["body_bytes_for_all_models"],
        "authoritative_population_bytes_retained": economics["authoritative_population_bytes_retained"],
        "authoritative_plus_candidate_bytes": economics["authoritative_plus_candidate_bytes"],
        "direct_cell_checks": sum(1 << m["world_count"] for m in models),
        "direct_transition_checks": sum((1 << m["world_count"]) * 4 for m in models),
        "trajectory_steps": steps,
        "invalid_modeled_evidence_steps": invalid,
        "established_steps": established,
        "unknown_steps": unknown,
        "warm_direct_p50_ns": economics["direct_p50_ns"],
        "warm_compiled_p50_ns": economics["compiled_p50_ns"],
        "break_even_4096_event_queries": expected_break_even,
        "oracle_elapsed_ns": time.perf_counter_ns() - started,
        "checkpoint_fresh_process_readback_parity": True,
        "mismatches": 0,
    }
    path = run_dir / "STAGE-E-INDEPENDENT-ORACLE-RECEIPT-V01.json"
    path.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(output, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--run", type=Path, required=True)
    args = parser.parse_args()
    run(args.root, args.run)
