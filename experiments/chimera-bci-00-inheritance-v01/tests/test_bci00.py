import random
import unittest
from fractions import Fraction
from itertools import product

from bci00 import (
    Gate, bit, compare_witnesses, const, exact_probability, integer_witness,
    logical_and, logical_not, logical_or, logical_xor, path_witness, require_equal_witnesses,
    validate_circuit,
)


class Bci00Tests(unittest.TestCase):
    def parity(self, n, gates):
        receipt = compare_witnesses(n, gates)
        self.assertEqual(receipt["raw_path_leaves"], 1 << receipt["hadamards"])
        return integer_witness(n, gates)

    def test_hadamard_cancellation_and_phase_kickback(self):
        self.assertEqual(self.parity(1, [Gate("H", (0,)), Gate("H", (0,))]), (2, 0))
        self.assertEqual(self.parity(1, [Gate("H", (0,)), Gate("Z", (0,)), Gate("H", (0,))]), (0, 2))

    def test_lsb_wire_order_and_untouched_wires(self):
        self.assertEqual(self.parity(3, [Gate("X", (0,))]), (0, 1, 0, 0, 0, 0, 0, 0))
        self.assertEqual(self.parity(3, [Gate("X", (2,))]), (0, 0, 0, 0, 1, 0, 0, 0))
        state = self.parity(3, [Gate("H", (1,))])
        self.assertEqual(state, (1, 0, 1, 0, 0, 0, 0, 0))

    def test_asymmetric_cx_and_ccx(self):
        forward = self.parity(2, [Gate("X", (1,)), Gate("CX", (1, 0))])
        reverse = self.parity(2, [Gate("X", (1,)), Gate("CX", (0, 1))])
        self.assertEqual(forward, (0, 0, 0, 1))
        self.assertEqual(reverse, (0, 0, 1, 0))
        for basis in range(8):
            prep = [Gate("X", (q,)) for q in range(3) if (basis >> q) & 1]
            out = self.parity(3, prep + [Gate("CCX", (0, 2, 1))])
            target = basis ^ (2 if ((basis & 1) and (basis & 4)) else 0)
            expected = tuple(1 if i == target else 0 for i in range(8))
            self.assertEqual(out, expected)

    def test_bell_and_ghz(self):
        bell = self.parity(2, [Gate("H", (0,)), Gate("CX", (0, 1))])
        self.assertEqual(bell, (1, 0, 0, 1))
        ghz = self.parity(3, [Gate("H", (0,)), Gate("CX", (0, 1)), Gate("CX", (0, 2))])
        self.assertEqual(ghz, (1, 0, 0, 0, 0, 0, 0, 1))

    def test_predicate_truth_tables(self):
        p_or = logical_or(bit(0), bit(1), bit(2))
        p_and = logical_and(bit(0), bit(1), bit(2))
        p_not = logical_not(bit(1))
        p_xor = logical_xor(bit(0), bit(1), bit(2))
        for values in product((False, True), repeat=3):
            self.assertEqual(p_or.evaluate(values), any(values))
            self.assertEqual(p_and.evaluate(values), all(values))
            self.assertEqual(p_not.evaluate(values), not values[1])
            self.assertEqual(p_xor.evaluate(values), sum(values) % 2 == 1)
        for pred in (p_or, p_and, p_not, p_xor):
            pred.validate(3)

    def test_exact_probability_and_zero_unity_acceptance(self):
        bell = [Gate("H", (0,)), Gate("CX", (0, 1))]
        amps = integer_witness(2, bell)
        self.assertEqual(exact_probability(amps, 1, const(False)), Fraction(0, 1))
        self.assertEqual(exact_probability(amps, 1, const(True)), Fraction(1, 1))
        self.assertEqual(exact_probability(amps, 1, logical_or(bit(0), bit(1))), Fraction(1, 2))
        self.assertEqual(exact_probability(self.parity(3, [Gate("H", (1,))]), 1, bit(1)), Fraction(1, 2))

    def test_deterministic_mixed_circuits_and_inverse_round_trip(self):
        rng = random.Random(20261214)
        for _ in range(36):
            n = rng.randint(1, 4)
            gates = []
            for _ in range(rng.randint(1, 13)):
                op = rng.choice(("H", "X", "Z", "CX", "CCX"))
                if op in ("H", "X", "Z"):
                    wires = (rng.randrange(n),)
                elif op == "CX":
                    if n < 2:
                        continue
                    wires = tuple(rng.sample(range(n), 2))
                else:
                    if n < 3:
                        continue
                    wires = tuple(rng.sample(range(n), 3))
                if op == "H" and sum(g.op == "H" for g in gates) == 7:
                    op = "X"
                    wires = (rng.randrange(n),)
                gates.append(Gate(op, wires))
            self.parity(n, gates)
            expected = tuple([(1 << sum(g.op == "H" for g in gates))] + [0] * ((1 << n) - 1))
            self.assertEqual(self.parity(n, gates + list(reversed(gates))), expected)

    def test_adversarial_corruption_is_detected(self):
        gates = [Gate("H", (0,)), Gate("Z", (0,)), Gate("H", (0,))]
        exact = integer_witness(1, gates)
        path, _ = path_witness(1, gates)
        corrupted = list(path)
        corrupted[0] += 1
        with self.assertRaises(AssertionError):
            require_equal_witnesses(exact, tuple(corrupted))

    def test_maximum_path_budget_and_refusal(self):
        gates = [Gate("H", (0,))] * 16
        result = compare_witnesses(1, gates)
        self.assertEqual(result["raw_path_leaves"], 65536)
        with self.assertRaises(ValueError):
            validate_circuit(1, [Gate("H", (0,))] * 17)

    def test_malformed_ir_fails_closed(self):
        invalid = [
            (2, [Gate("CX", (0, 0))]),
            (2, [Gate("CCX", (0, 1, 1))]),
            (2, [Gate("H", (2,))]),
            (2, [Gate("T", (0,))]),
        ]
        for n, gates in invalid:
            with self.assertRaises(ValueError):
                validate_circuit(n, gates)
        with self.assertRaises(ValueError):
            validate_circuit(0, [])

    def test_wrong_predicate_arity_fails_closed(self):
        with self.assertRaises(ValueError):
            logical_and().validate(2)


if __name__ == "__main__":
    unittest.main()



