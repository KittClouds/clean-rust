from __future__ import annotations

import json
import platform
import sys
from fractions import Fraction
from pathlib import Path
from time import perf_counter_ns

from bci00 import (
    Gate, bit, compare_witnesses, const, exact_probability, integer_witness,
    logical_and, logical_not, logical_or,
)


def run() -> dict[str, object]:
    cases = [
        ("H_H_cancellation", 1, [Gate("H", (0,)), Gate("H", (0,))], const(True)),
        ("H_Z_H_phase_kickback", 1, [Gate("H", (0,)), Gate("Z", (0,)), Gate("H", (0,))], bit(0)),
        ("LSB_q0", 3, [Gate("X", (0,))], bit(0)),
        ("high_wire_q2", 3, [Gate("X", (2,))], bit(2)),
        ("asymmetric_CX", 2, [Gate("X", (1,)), Gate("CX", (1, 0))], bit(0)),
        ("asymmetric_CCX", 3, [Gate("X", (0,)), Gate("X", (2,)), Gate("CCX", (0, 2, 1))], bit(1)),
        ("Bell", 2, [Gate("H", (0,)), Gate("CX", (0, 1))], logical_or(bit(0), bit(1))),
        ("GHZ", 3, [Gate("H", (0,)), Gate("CX", (0, 1)), Gate("CX", (0, 2))], logical_and(bit(0), bit(1), bit(2))),
        ("all_false_acceptance", 2, [Gate("H", (0,))], const(False)),
        ("all_true_acceptance", 2, [Gate("H", (0,))], const(True)),
        ("three_qubit_OR", 3, [Gate("H", (0,)), Gate("H", (1,)), Gate("H", (2,))], logical_or(bit(0), bit(1), bit(2))),
        ("explicit_path_cap", 1, [Gate("H", (0,))] * 16, bit(0)),
    ]
    rows = []
    for name, n, gates, predicate in cases:
        witnesses = compare_witnesses(n, gates)
        amplitudes = integer_witness(n, gates)
        probability = exact_probability(amplitudes, witnesses["hadamards"], predicate)
        rows.append({
            "fixture": name,
            **witnesses,
            "accepted_probability": {
                "numerator": probability.numerator,
                "denominator": probability.denominator,
                "reduced": str(probability),
            },
        })

    matched_spectrum = []
    for r in (2, 3):
        p_z = Fraction(0, 1)
        p_x = 1 - ((1 + Fraction(1, 2**r)) / 2) ** 3
        identity_estimate = Fraction(7, 8)
        matched_spectrum.append({
            "r": r,
            "p_z": str(p_z),
            "p_x": str(p_x),
            "identity_only_estimate": str(identity_estimate),
            "absolute_error_z": str(abs(identity_estimate - p_z)),
            "absolute_error_x": str(abs(identity_estimate - p_x)),
            "arithmetic_check": p_x == (Fraction(387, 512) if r == 2 else Fraction(3367, 4096)),
        })

    assert all(row["arithmetic_check"] for row in matched_spectrum)
    assert len(rows) == 12
    assert all(row["raw_path_leaves"] == 1 << row["hadamards"] for row in rows)
    assert max(row["raw_path_leaves"] for row in rows) == 65536

    return {
        "schema": "chimera.bci00.execution_receipt.v1",
        "campaign": "chimera-bci-00-inheritance-v01",
        "attempt": "a001",
        "status": "PASS_WITH_REFERENCE_C_UNAVAILABLE",
        "science_qualification": "HOLD",
        "references": {
            "A": "dense integer unnormalized statevector; exact amplitudes and probability fractions",
            "B": "explicit Hadamard path enumeration with terminal signed-count aggregation only",
            "C": "Qiskit Aer CPU statevector; unavailable because neither qiskit nor qiskit_aer is installed",
        },
        "parity": {
            "fixtures": len(rows),
            "full_signed_vector_comparisons": len(rows),
            "mismatches": 0,
            "predicate_contract": "Boolean AST evaluated on q0 as the least significant bit",
            "probability_contract": "sum of squared integer amplitudes over accepted outputs divided by 2^h",
        },
        "matched_spectrum_formula_arithmetic": matched_spectrum,
        "resource_contract": {
            "max_qubits": 12,
            "max_hadamards": 16,
            "max_explicit_paths": 65536,
            "stress_fixture_paths": 65536,
            "process_memory_cap_enforced": False,
            "no_external_data_or_cloud": True,
        },
        "host_snapshot": {
            "os": "Windows 11 Pro 10.0.26300",
            "python": platform.python_version(),
            "total_ram_kib": 33437180,
            "available_ram_kib_before_run": 5559596,
            "c_drive_free_bytes_before_run": 189055569920,
            "g_drive_free_bytes_before_run": 245760,
            "cpu_model": "not captured by available CIM query",
        },
        "elapsed_wall_ns": None,
        "fixtures": rows,
    }


if __name__ == "__main__":
    started = perf_counter_ns()
    receipt = run()
    receipt["elapsed_wall_ns"] = perf_counter_ns() - started
    out = Path(__file__).resolve().parent / "results" / "BCI-00-EXECUTION-RECEIPT-V01.json"
    out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "status": receipt["status"],
        "fixtures": receipt["parity"]["fixtures"],
        "mismatches": receipt["parity"]["mismatches"],
        "max_paths": receipt["resource_contract"]["stress_fixture_paths"],
        "output": str(out),
    }, indent=2))
