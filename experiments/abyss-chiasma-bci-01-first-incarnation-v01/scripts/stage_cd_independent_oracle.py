from __future__ import annotations

import argparse
import hashlib
import itertools
import json
import time
from fractions import Fraction
from pathlib import Path

P = 3


def rref(rows, width):
    a = [list(x) for x in rows if len(x) == width and any(x)]
    rank = 0
    for col in range(width):
        found = next((i for i in range(rank, len(a)) if a[i][col] % P), None)
        if found is None:
            continue
        a[rank], a[found] = a[found], a[rank]
        inv = pow(a[rank][col] % P, -1, P)
        a[rank] = [(x * inv) % P for x in a[rank]]
        for i in range(len(a)):
            if i != rank and a[i][col] % P:
                k = a[i][col] % P
                a[i] = [(x - k * y) % P for x, y in zip(a[i], a[rank])]
        rank += 1
        if rank == len(a):
            break
    return tuple(tuple(x % P for x in row) for row in a[:rank])


def dot(a, b):
    return sum(x * y for x, y in zip(a, b)) % P


def mv(matrix, x):
    return tuple(dot(row, x) for row in matrix)


def row_mul(x, matrix):
    return tuple(sum(x[i] * matrix[i][j] for i in range(len(x))) % P for j in range(len(x)))


def coord(row, basis):
    residual = list(row)
    coeff = []
    for b in basis:
        pivot = next(i for i, x in enumerate(b) if x)
        k = residual[pivot] % P
        coeff.append(k)
        residual = [(x - k * y) % P for x, y in zip(residual, b)]
    if any(residual):
        raise AssertionError("row escaped invariant span")
    return tuple(coeff)


def canonical(origin, vectors):
    basis = rref(vectors, len(origin))
    origin = list(origin)
    for b in basis:
        pivot = next(i for i, x in enumerate(b) if x)
        k = origin[pivot]
        origin = [(x - k * y) % P for x, y in zip(origin, b)]
    return tuple(origin), basis


def affine_cells():
    points = list(itertools.product(range(P), repeat=3))
    spaces = {tuple()}
    while True:
        expanded = set(spaces)
        for basis in spaces:
            for x in points:
                expanded.add(rref((*basis, x), 3))
        if expanded == spaces:
            break
        spaces = expanded
    cells = {canonical(x, basis) for basis in spaces for x in points}
    return [None, *sorted(cells)]


def affine_points(cell):
    if cell is None:
        return set()
    origin, basis = cell
    points = {origin}
    for b in basis:
        points = {tuple((x + k * y) % P for x, y in zip(v, b)) for v in points for k in range(P)}
    return points


def project(cell, basis):
    if cell is None:
        return None
    origin, vectors = cell
    return canonical(tuple(dot(b, origin) for b in basis), [tuple(dot(b, v) for b in basis) for v in vectors])


def condition(cell, coeff, receipt):
    if cell is None:
        return None
    origin, basis = cell
    remainder = (receipt - dot(coeff, origin)) % P
    selected = next((i for i, b in enumerate(basis) if dot(coeff, b)), None)
    if selected is None:
        return cell if remainder == 0 else None
    vector = basis[selected]
    inv = pow(dot(coeff, vector), -1, P)
    shift = remainder * inv % P
    new_origin = tuple((x + shift * y) % P for x, y in zip(origin, vector))
    new_basis = [tuple((w - dot(coeff, b) * inv * v) % P for w, v in zip(b, vector))
                 for i, b in enumerate(basis) if i != selected]
    return canonical(new_origin, new_basis)


def affine_advance(cell, op, receipt):
    reduced = condition(cell, op["receipt_coeff"], receipt)
    if reduced is None:
        return None
    origin, basis = reduced
    new_origin = tuple((x + y) % P for x, y in zip(mv(op["matrix"], origin), op["offset"]))
    return canonical(new_origin, [mv(op["matrix"], b) for b in basis])


def symbolic_oracle(root, rust):
    ref = json.loads((root / "data/FROZEN-SYMBOLIC-REFERENCE-POPULATION-V01.json").read_text())
    fresh = json.loads((root / "data/FROZEN-SYMBOLIC-FRESH-POPULATION-V01.json").read_text())
    cells = affine_cells()
    assert len(cells) == 185
    models = ref["models"] + fresh["models"]
    output_rows = rust["model_results"]
    assert len(models) == len(output_rows) == 96
    total = [0, 0, 0, 0, 0]
    for mi, (model, row) in enumerate(zip(models, output_rows)):
        basis = rref([model["task"], *(op["receipt"] for op in model["operations"])], 3)
        rounds = 0
        while True:
            expanded = list(basis)
            expanded += [row_mul(b, op["matrix"]) for b in basis for op in model["operations"]]
            nxt = rref(expanded, 3)
            if nxt == basis:
                break
            basis = nxt
            rounds += 1
        task_coeff = coord(model["task"], basis)
        compiled = []
        for operation in model["operations"]:
            cmat = tuple(coord(row_mul(b, operation["matrix"]), basis) for b in basis)
            compiled.append({
                "matrix": cmat,
                "offset": tuple(dot(b, operation["offset"]) for b in basis),
                "receipt_coeff": coord(operation["receipt"], basis),
            })
        expected_compiled = [
            {"matrix": [list(x) for x in op["matrix"]], "offset": list(op["offset"]),
             "receipt_coefficients": list(op["receipt_coeff"])} for op in compiled
        ]
        assert row["invariant_basis"] == [list(x) for x in basis]
        assert row["task_coefficients"] == list(task_coeff)
        assert row["compiled_operations"] == expected_compiled
        projected_checks = verdict_checks = transition_checks = 0
        for cell in cells:
            direct = affine_points(cell)
            projected = project(cell, basis)
            target = {tuple(dot(b, x) for b in basis) for x in direct}
            assert affine_points(projected) == target
            projected_checks += 1
            direct_output = {dot(model["task"], x) for x in direct}
            projected_output = {dot(task_coeff, x) for x in affine_points(projected)}
            assert direct_output == projected_output
            verdict_checks += 1
            for operation, coperation in zip(model["operations"], compiled):
                for receipt in range(P):
                    next_direct = {
                        tuple((x + d) % P for x, d in zip(mv(operation["matrix"], state), operation["offset"]))
                        for state in direct if dot(operation["receipt"], state) == receipt
                    }
                    expected = {tuple(dot(b, x) for b in basis) for x in next_direct}
                    assert affine_points(affine_advance(projected, coperation, receipt)) == expected
                    transition_checks += 1
        assert row["projected_state_checks"] == projected_checks == 185
        assert row["verdict_set_checks"] == verdict_checks == 185
        assert row["transition_checks"] == transition_checks == 1110
        assert row["invariant_dimension"] == len(basis)
        assert row["closure_strict_increases"] == rounds
        trajectory_steps = trajectory_empty = 0
        for trajectory in range(16):
            cell = cells[1 + (mi * 37 + trajectory * 11) % (len(cells) - 1)]
            projected = project(cell, basis)
            direct = affine_points(cell)
            for step in range(32):
                op_index = (mi + trajectory + step) % 2
                operation = model["operations"][op_index]
                present = sorted({dot(operation["receipt"], x) for x in direct})
                if step == 31:
                    receipt = next((r for r in range(P) if r not in present), (mi + trajectory) % P)
                elif not present:
                    receipt = (mi + trajectory + step) % P
                else:
                    receipt = present[(mi + trajectory + step) % len(present)]
                projected = affine_advance(projected, compiled[op_index], receipt)
                direct = {
                    tuple((x + d) % P for x, d in zip(mv(operation["matrix"], state), operation["offset"]))
                    for state in direct if dot(operation["receipt"], state) == receipt
                }
                expected = {tuple(dot(b, x) for b in basis) for x in direct}
                assert affine_points(projected) == expected
                assert {dot(task_coeff, x) for x in affine_points(projected)} == {
                    dot(model["task"], x) for x in direct
                }
                trajectory_empty += projected is None
                trajectory_steps += 1
        assert row["trajectory_steps"] == trajectory_steps == 512
        assert row["trajectory_empty_steps"] == trajectory_empty
        total[0] += projected_checks
        total[1] += verdict_checks
        total[2] += transition_checks
        total[3] += row["trajectory_steps"]
        total[4] += row["trajectory_empty_steps"]
    assert rust["mismatches"] == 0 and total[:4] == [17760, 17760, 106560, 49152]
    return {"models": 96, "cells_per_model": 185, "projected_checks": total[0],
            "verdict_checks": total[1], "transition_checks": total[2],
            "trajectory_steps": total[3], "trajectory_empty_steps": total[4], "mismatches": 0}


def parse_q(s):
    return Fraction(s)


def vertices(constraints):
    found = set()
    for i, a in enumerate(constraints):
        for b in constraints[i + 1:]:
            det = a[0] * b[1] - a[1] * b[0]
            if det == 0:
                continue
            point = (Fraction(a[2] * b[1] - a[1] * b[2], det),
                     Fraction(a[0] * b[2] - a[2] * b[0], det))
            if all(c[0] * point[0] + c[1] * point[1] <= c[2] for c in constraints):
                found.add(point)
    return found


def verify_geom_certificate(constraints, v, packet):
    try:
        lam = [parse_q(x) for x in packet["multipliers"]]
        if len(lam) != len(constraints) or any(x < 0 for x in lam):
            return False
        lx = sum((c[0] * x for c, x in zip(constraints, lam)), Fraction())
        ly = sum((c[1] * x for c, x in zip(constraints, lam)), Fraction())
        rhs = sum((c[2] * x for c, x in zip(constraints, lam)), Fraction())
        if packet["status"] == "EMPTY":
            return lx == ly == 0 and rhs < 0
        point = tuple(map(parse_q, packet["point"]))
        upper = parse_q(packet["upper"])
        return (all(c[0] * point[0] + c[1] * point[1] <= c[2] for c in constraints)
                and v[0] * point[0] + v[1] * point[1] == upper
                and (lx, ly, rhs) == (Fraction(v[0]), Fraction(v[1]), upper))
    except (KeyError, TypeError, ValueError, ZeroDivisionError):
        return False


def geometric_oracle(root, rust):
    population = json.loads((root / "data/FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json").read_text())
    assert len(population["models"]) == len(rust["model_results"]) == 192
    total_components = empty_components = 0
    for model, result in zip(population["models"], rust["model_results"]):
        m = model["matrix"]
        d = model["offset"]
        receipt = model["post_receipt"]
        u = model["direction"]
        pullback = [receipt[0] * m[0][j] + receipt[1] * m[1][j] for j in range(2)]
        pullback.append(receipt[2] - receipt[0] * d[0] - receipt[1] * d[1])
        v = [u[0] * m[0][j] + u[1] * m[1][j] for j in range(2)]
        constant = u[0] * d[0] + u[1] * d[1]
        assert len(result["components"]) == len(model["components"])
        union = []
        for comp, packet in zip(model["components"], result["components"]):
            constraints = comp["constraints"] + [pullback]
            cert = packet["certificate"]
            assert verify_geom_certificate(constraints, v, cert)
            vs = vertices(constraints)
            exact = max((v[0] * p[0] + v[1] * p[1] for p in vs), default=None)
            if exact is None:
                empty_components += 1
                assert cert["status"] == "EMPTY" and packet["source_support"] is None
            else:
                assert cert["status"] == "SUPPORT"
                assert parse_q(cert["upper"]) == exact
                assert parse_q(packet["source_support"]) == exact
                assert parse_q(packet["translated_support"]) == exact + constant
                union.append(exact + constant)
            total_components += 1
        expected_union = max(union) if union else None
        actual_union = None if result["union_empty"] else parse_q(result["union_support"])
        assert actual_union == expected_union
        assert result["mismatches"] == 0
        assert result["corruption_rejections"] == 2 * len(model["components"])
        corrupt = json.loads(json.dumps(cert))
        corrupt["multipliers"][0] = "-1"
        assert not verify_geom_certificate(constraints, v, corrupt)
        corrupt = json.loads(json.dumps(cert))
        if cert["status"] == "SUPPORT":
            corrupt["upper"] = "999999"
        else:
            corrupt["status"] = "SUPPORT"
        assert not verify_geom_certificate(constraints, v, corrupt)
    assert total_components == 380 and rust["mismatches"] == 0
    return {"models": 192, "components": total_components, "empty_components": empty_components,
            "corruption_rejections": 760, "mismatches": 0}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--run", type=Path, required=True)
    args = parser.parse_args()
    symbolic = json.loads((args.run / "SYMBOLIC-NATIVE-ATLAS-V01.json").read_text())
    geometric = json.loads((args.run / "GEOMETRIC-NATIVE-ATLAS-V01.json").read_text())
    started = time.perf_counter_ns()
    symbolic_result = symbolic_oracle(args.root, symbolic)
    symbolic_elapsed = time.perf_counter_ns() - started
    started = time.perf_counter_ns()
    geometric_result = geometric_oracle(args.root, geometric)
    geometric_elapsed = time.perf_counter_ns() - started
    output = {
        "schema": "CHIASMA-BCI01-STAGE-CD-INDEPENDENT-ORACLE-RECEIPT-V01",
        "reference_implementation": "separate Python standard-library implementation using finite sets and fractions.Fraction",
        "symbolic": symbolic_result,
        "geometric": geometric_result,
        "symbolic_oracle_elapsed_ns": symbolic_elapsed,
        "geometric_oracle_elapsed_ns": geometric_elapsed,
        "mismatches": 0,
    }
    encoded = (json.dumps(output, indent=2, sort_keys=True) + "\n").encode()
    out = args.run / "STAGE-CD-INDEPENDENT-ORACLE-RECEIPT-V01.json"
    with out.open("xb") as f:
        f.write(encoded)
    print(json.dumps(output, indent=2))


if __name__ == "__main__":
    main()
