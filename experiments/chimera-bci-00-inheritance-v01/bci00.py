from __future__ import annotations

from dataclasses import dataclass
from fractions import Fraction
from math import isqrt
from typing import Iterable, Sequence


MAX_QUBITS = 12
MAX_HADAMARDS = 16
MAX_PATHS = 1 << MAX_HADAMARDS


@dataclass(frozen=True)
class Gate:
    op: str
    wires: tuple[int, ...]


@dataclass(frozen=True)
class Predicate:
    op: str
    index: int | None = None
    value: bool | None = None
    children: tuple["Predicate", ...] = ()

    def validate(self, n: int) -> None:
        if self.op == "const":
            if self.value is None or self.index is not None or self.children:
                raise ValueError("malformed const predicate")
            return
        if self.op == "bit":
            if self.index is None or not 0 <= self.index < n or self.children or self.value is not None:
                raise ValueError("malformed bit predicate")
            return
        arity = {"not": 1, "and": -1, "or": -1, "xor": -1}.get(self.op)
        if arity is None:
            raise ValueError(f"unknown predicate operation: {self.op}")
        if self.index is not None or self.value is not None:
            raise ValueError("composite predicate has leaf fields")
        if (arity == 1 and len(self.children) != 1) or (arity == -1 and not self.children):
            raise ValueError(f"wrong child count for {self.op}")
        for child in self.children:
            child.validate(n)

    def evaluate(self, bits_lsb_first: Sequence[bool]) -> bool:
        if self.op == "const":
            return bool(self.value)
        if self.op == "bit":
            assert self.index is not None
            return bool(bits_lsb_first[self.index])
        values = [child.evaluate(bits_lsb_first) for child in self.children]
        if self.op == "not":
            return not values[0]
        if self.op == "and":
            return all(values)
        if self.op == "or":
            return any(values)
        if self.op == "xor":
            return sum(values) % 2 == 1
        raise ValueError(f"unknown predicate operation: {self.op}")


def bit(index: int) -> Predicate:
    return Predicate("bit", index=index)


def const(value: bool) -> Predicate:
    return Predicate("const", value=value)


def logical_not(child: Predicate) -> Predicate:
    return Predicate("not", children=(child,))


def logical_and(*children: Predicate) -> Predicate:
    return Predicate("and", children=tuple(children))


def logical_or(*children: Predicate) -> Predicate:
    return Predicate("or", children=tuple(children))


def logical_xor(*children: Predicate) -> Predicate:
    return Predicate("xor", children=tuple(children))


def validate_circuit(n: int, gates: Iterable[Gate]) -> tuple[Gate, ...]:
    if not 1 <= n <= MAX_QUBITS:
        raise ValueError(f"qubit count must be in 1..={MAX_QUBITS}")
    result = tuple(gates)
    hadamards = 0
    arities = {"H": 1, "X": 1, "Z": 1, "CX": 2, "CCX": 3}
    for gate in result:
        expected = arities.get(gate.op)
        if expected is None or len(gate.wires) != expected:
            raise ValueError(f"malformed gate: {gate}")
        if len(set(gate.wires)) != len(gate.wires):
            raise ValueError(f"gate operands must be distinct: {gate}")
        if any(not 0 <= q < n for q in gate.wires):
            raise ValueError(f"gate operand outside circuit: {gate}")
        hadamards += gate.op == "H"
    if hadamards > MAX_HADAMARDS:
        raise ValueError(f"Hadamard cap exceeded: {hadamards}>{MAX_HADAMARDS}")
    return result


def _destination(index: int, gate: Gate) -> int:
    """Integer-basis permutation used only by reference A."""
    if gate.op == "X":
        q = gate.wires[0]
        return index ^ (1 << q)
    if gate.op == "CX":
        control, target = gate.wires
        return index ^ ((1 << target) if ((index >> control) & 1) else 0)
    if gate.op == "CCX":
        c0, c1, target = gate.wires
        active = ((index >> c0) & 1) and ((index >> c1) & 1)
        return index ^ ((1 << target) if active else 0)
    raise ValueError(f"not a reversible permutation: {gate.op}")


def integer_witness(n: int, gates: Iterable[Gate]) -> tuple[int, ...]:
    """Reference A: dense unnormalized integer statevector."""
    circuit = validate_circuit(n, gates)
    size = 1 << n
    amplitudes = [0] * size
    amplitudes[0] = 1
    hadamards = 0

    for gate in circuit:
        if gate.op == "H":
            q = gate.wires[0]
            stride = 1 << q
            width = stride << 1
            transformed = [0] * size
            for base in range(0, size, width):
                for offset in range(stride):
                    lo = base + offset
                    hi = lo + stride
                    a, b = amplitudes[lo], amplitudes[hi]
                    transformed[lo] = a + b
                    transformed[hi] = a - b
            amplitudes = transformed
            hadamards += 1
        elif gate.op == "Z":
            q = gate.wires[0]
            mask = 1 << q
            amplitudes = [(-a if index & mask else a) for index, a in enumerate(amplitudes)]
        else:
            transformed = [0] * size
            for source, amplitude in enumerate(amplitudes):
                transformed[_destination(source, gate)] = amplitude
            amplitudes = transformed

        expected_norm = 1 << hadamards
        if sum(a * a for a in amplitudes) != expected_norm:
            raise ArithmeticError("integer norm invariant failed")
        if max(map(abs, amplitudes), default=0) > isqrt(expected_norm):
            raise ArithmeticError("integer amplitude bound failed")

    return tuple(amplitudes)


def _path_step(bits: tuple[bool, ...], sign: int, gate: Gate) -> tuple[tuple[bool, ...], int]:
    """Path-local transition used only by reference B; bits are LSB-first."""
    changed = list(bits)
    factor = sign
    if gate.op == "X":
        q = gate.wires[0]
        changed[q] = not changed[q]
    elif gate.op == "CX":
        control, target = gate.wires
        if bits[control]:
            changed[target] = not changed[target]
    elif gate.op == "CCX":
        c0, c1, target = gate.wires
        if bits[c0] and bits[c1]:
            changed[target] = not changed[target]
    elif gate.op == "Z":
        if bits[gate.wires[0]]:
            factor = -factor
    else:
        raise ValueError(f"unsupported non-H path step: {gate.op}")
    return tuple(changed), factor


def path_witness(n: int, gates: Iterable[Gate]) -> tuple[tuple[int, ...], int]:
    """Reference B: explicit Hadamard paths; no intermediate path merging."""
    circuit = validate_circuit(n, gates)
    paths: list[tuple[tuple[bool, ...], int]] = [((False,) * n, 1)]
    hadamards = 0

    for gate in circuit:
        if gate.op == "H":
            hadamards += 1
            if (1 << hadamards) > MAX_PATHS:
                raise ValueError("explicit path budget exceeded")
            q = gate.wires[0]
            expanded: list[tuple[tuple[bool, ...], int]] = []
            for bits, sign in paths:
                old_bit = bits[q]
                for output_bit in (False, True):
                    next_bits = list(bits)
                    next_bits[q] = output_bit
                    next_sign = -sign if old_bit and output_bit else sign
                    expanded.append((tuple(next_bits), next_sign))
            paths = expanded
            if len(paths) != 1 << hadamards:
                raise ArithmeticError("explicit path count invariant failed")
        else:
            paths = [_path_step(bits, sign, gate) for bits, sign in paths]

    signed_counts = [0] * (1 << n)
    for bits, sign in paths:
        basis_index = sum((1 << q) for q, value in enumerate(bits) if value)
        signed_counts[basis_index] += sign
    return tuple(signed_counts), len(paths)


def exact_probability(amplitudes: Sequence[int], h_count: int, predicate: Predicate) -> Fraction:
    n = (len(amplitudes)).bit_length() - 1
    if len(amplitudes) != 1 << n:
        raise ValueError("amplitude vector length must be a power of two")
    predicate.validate(n)
    numerator = 0
    for index, amplitude in enumerate(amplitudes):
        bits = tuple(bool((index >> q) & 1) for q in range(n))
        if predicate.evaluate(bits):
            numerator += amplitude * amplitude
    return Fraction(numerator, 1 << h_count)


def require_equal_witnesses(a: Sequence[int], b: Sequence[int]) -> None:
    if len(a) != len(b):
        raise AssertionError(f"terminal vector length mismatch: {len(a)}!={len(b)}")
    mismatches = [(i, x, y) for i, (x, y) in enumerate(zip(a, b)) if x != y]
    if mismatches:
        raise AssertionError(f"full signed terminal vector mismatch: {mismatches[:8]}")


def compare_witnesses(n: int, gates: Iterable[Gate]) -> dict[str, object]:
    circuit = validate_circuit(n, gates)
    exact = integer_witness(n, circuit)
    path, leaves = path_witness(n, circuit)
    require_equal_witnesses(exact, path)

    return {
        "qubits": n,
        "hadamards": sum(g.op == "H" for g in circuit),
        "raw_path_leaves": leaves,
        "nonzero_terminal_states": sum(a != 0 for a in exact),
        "terminal_signed_vector": list(exact),
    }

