"""Synthetic, model-free Greenfield I composition and population tests."""
from __future__ import annotations

import itertools
import unittest

from policy_core import (
    Action,
    Binding,
    PublicWitness,
    compose_legacy,
    compose_typed,
    native_choices,
    parse_fact,
    public_text_relational,
    public_witness,
)
from population import CELLS, ROOTS, make_state, root_seed, request_id
from reference import legacy_reference, native_reference, typed_reference


def binding(order: tuple[str, ...] = ("a", "b")) -> Binding:
    return Binding("run", "req", 0, "state", "menu", "menuhash", order, "observer", "abi")


def witness(status: str, *, valid: bool = True, contradiction: bool = False) -> PublicWitness:
    return PublicWitness(status, "req", 0, "state", "menu", "menuhash", "state", "verifier", valid,
                         contradiction=contradiction)


class CompositionTests(unittest.TestCase):
    def test_legacy_exhaustive_small_domain(self) -> None:
        menu = ("a", "b", "c")
        actions = [None, Action.stop(), *(Action.candidate(x) for x in ("a", "b", "c", "stale"))]
        for q, n in itertools.product(actions, repeat=2):
            actual = compose_legacy(q, n, binding(menu))
            qref = None if q is None else (q.kind, q.occurrence_id)
            nref = None if n is None else (n.kind, n.occurrence_id)
            expected = legacy_reference(qref, nref, menu)
            self.assertEqual((actual.kind, actual.occurrence_id), expected)

    def test_typed_exhaustive_small_domain(self) -> None:
        menu = ("a", "b", "c")
        actions = [None, Action.stop(), *(Action.candidate(x) for x in ("a", "b", "c", "stale"))]
        witnesses = [None, ("GOAL_REACHED", True, False),
                     ("NO_APPLICABLE_CONTINUATION", True, False),
                     ("UNKNOWN", False, False), ("GOAL_REACHED", True, True)]
        for q, n, w in itertools.product(actions, actions, witnesses):
            actual = compose_typed(q, n, binding(menu), binding(menu),
                                   None if w is None else witness(w[0], valid=w[1], contradiction=w[2]))
            qref = None if q is None else (q.kind, q.occurrence_id)
            nref = None if n is None else (n.kind, n.occurrence_id)
            expected = typed_reference(qref, nref, True, menu, w)
            self.assertEqual((actual.kind, actual.occurrence_id or actual.reason), expected)

    def test_binding_mismatch_and_terminal_semantics(self) -> None:
        b = binding()
        stale = Binding("run", "other", 0, "state", "menu", "menuhash", b.candidate_order, "observer", "abi")
        self.assertEqual(compose_typed(Action.candidate("a"), Action.candidate("a"), b, stale, None).reason,
                         "STALE_OR_INCOMPATIBLE_OBSERVER_BINDING")
        self.assertEqual(compose_typed(Action.stop(), Action.stop(), b, b, witness("GOAL_REACHED")).kind,
                         "COMPLETE")
        self.assertEqual(compose_typed(Action.stop(), Action.stop(), b, b,
                                       witness("NO_APPLICABLE_CONTINUATION")).kind, "BLOCKED")
        self.assertEqual(compose_typed(Action.stop(), Action.stop(), b, b, None).reason,
                         "STOP_WITHOUT_TERMINAL_WITNESS")
        self.assertEqual(compose_typed(Action.candidate("a"), Action.candidate("a"), b, b,
                                       witness("GOAL_REACHED", contradiction=True)).reason,
                         "CONTRADICTORY_TERMINAL_WITNESS")

    def test_native_score_reference_exhaustive(self) -> None:
        values = (-1.0, 0.0, 0.25, 1.0)
        for raw in itertools.product(values, repeat=3):
            for stop in values:
                for eligible in itertools.product((False, True), repeat=3):
                    q = (None, -0.1, 0.5)
                    n = (0.3, 0.3, None)
                    expected = native_reference(raw, stop, q, n, eligible)
                    actual = native_choices(list(raw), stop, list(q), list(n), list(eligible))
                    self.assertEqual((actual["R_NATIVE"], actual["Q_NATIVE"], actual["N_PUBLIC"],
                                      actual["R_INCIDENCE_MASKED"]), expected)


class PublicParserTests(unittest.TestCase):
    def test_all_registered_forms_preserve_direction(self) -> None:
        forms = (
            "Entity{} is immediately inside Entity{}.",
            "Entity{} immediately contains Entity{}.",
            "Entity{} is immediately contained by Entity{}.",
        )
        for child in range(128):
            for parent in range(128):
                if child == parent:
                    continue
                for index, form in enumerate(forms):
                    rendered = form.format(child, parent) if index != 1 else form.format(parent, child)
                    self.assertEqual(parse_fact(rendered), (str(child), str(parent)))
        self.assertIsNone(parse_fact("Entity2 contains Entity4."))
        self.assertIsNone(parse_fact("Entity2 is not immediately inside Entity4."))

    def test_relational_bfs_and_candidate_permutation(self) -> None:
        cands = [
            {"occurrence_id": "z", "fact": "Entity2 is immediately inside Entity3."},
            {"occurrence_id": "c", "fact": "Entity4 immediately contains Entity3."},
            {"occurrence_id": "a", "fact": "Entity2 is immediately inside Entity4."},
        ]
        public = {"current": "Entity2", "goal": "Entity4", "inventory_complete": True,
                  "candidates": cands}
        self.assertEqual(public_text_relational(public).occurrence_id, "a")
        public["candidates"] = list(reversed(cands))
        self.assertEqual(public_text_relational(public).occurrence_id, "a")
        public["inventory_complete"] = False
        self.assertEqual(public_text_relational(public).reason, "INVENTORY_INCOMPLETE")

    def test_public_terminal_witness_and_request_binding(self) -> None:
        public = {"request_id": "req", "state_revision": 0, "state_digest": "state",
                  "current": "Entity2", "goal": "Entity4", "inventory_complete": True,
                  "binding": {"menu_id": "menu", "menu_digest": "menuhash"},
                  "candidates": [{"occurrence_id": "a", "fact": "Entity2 is immediately inside Entity4."}]}
        evidence = public_witness(public, "verifier")
        self.assertTrue(evidence.matches(binding(("a",))))
        self.assertEqual(evidence.status, "GOAL_PATH_AVAILABLE")
        public["current"] = "Entity4"
        self.assertEqual(public_witness(public, "verifier").status, "GOAL_REACHED")


class PopulationTests(unittest.TestCase):
    def test_identity_derivation(self) -> None:
        seed = root_seed("DEV-A")
        self.assertEqual(len(seed), 32)
        self.assertEqual(request_id(seed, 3), request_id(seed, 3))
        self.assertNotEqual(request_id(seed, 3), request_id(seed, 4))
        self.assertNotEqual(seed, root_seed("DEV-B"))

    def test_all_cells_are_deterministic_and_publicly_clean(self) -> None:
        import json
        from pathlib import Path
        selection = json.loads(Path("C:/phoenix-target-overgraph/ff-ub-53-20261018-v02/ALIAS-SELECTION.json").read_text())
        for root in ROOTS:
            for cell_index, cell in enumerate(CELLS):
                counter = cell_index * 32 + 7
                a = make_state(root, cell, 7, counter, selection)
                b = make_state(root, cell, 7, counter, selection)
                self.assertEqual(a, b)
                public, truth = a
                self.assertEqual(len(public["candidates"]), 36)
                self.assertNotIn("root", public)
                self.assertNotIn("construction_cell", public)
                self.assertNotIn("family_id", public)
                self.assertNotIn("request_counter", public)
                self.assertNotIn("semantic_edges", public)
                for candidate in public["candidates"]:
                    self.assertNotIn("child", candidate)
                    self.assertNotIn("parent", candidate)
                if cell == "GOAL_REACHED":
                    self.assertEqual(truth["expected_terminal"], "COMPLETE")
                elif cell == "UNIQUE_APPLICABLE":
                    self.assertEqual(len(truth["valid_first_candidate_ids"]), 1)
                elif cell == "MULTIPLE_APPLICABLE":
                    self.assertEqual(len(truth["valid_first_candidate_ids"]), 2)
                else:
                    self.assertEqual(truth["expected_terminal"], "BLOCKED")


if __name__ == "__main__":
    unittest.main(verbosity=2)
