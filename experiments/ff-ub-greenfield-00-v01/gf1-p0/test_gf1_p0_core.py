import unittest

import gf1_p0_core as core
import gf1_p0_reference as reference


def render(child, parent, form):
    if form == "original":
        fact = f"Entity{child} is immediately inside Entity{parent}."
    elif form == "contains":
        fact = f"Entity{parent} immediately contains Entity{child}."
    elif form == "passive":
        fact = f"Entity{child} is immediately contained by Entity{parent}."
    else:
        raise ValueError(form)
    return {"fact": fact}


class CoreTests(unittest.TestCase):
    def test_native_fact_grammar_roundtrips(self):
        for child in range(40):
            for parent in range(40):
                if child == parent:
                    continue
                for form in core.FORMS:
                    self.assertEqual(core.parse_fact(render(child, parent, form)["fact"]), (child, parent))
        for malformed in ("Entity1 contains Entity2.", "Entity1 is inside Entity2.", "Entity1 is not immediately inside Entity2."):
            with self.assertRaises(ValueError):
                core.parse_fact(malformed)

    def test_population_is_deterministic_and_truth_is_separated(self):
        first = [core.generate_state(i, render) for i in range(32)]
        second = [core.generate_state(i, render) for i in range(32)]
        self.assertEqual(first, second)
        public = [item[0] for item in first]
        truth = [item[1] for item in first]
        self.assertEqual(len({row["request_id"] for row in public}), 32)
        self.assertTrue(all(len(row["candidates"]) == 36 for row in public))
        self.assertTrue(all(not ({"construction_cell", "within_cell_index", "valid_candidate_ids", "full_world_edges"} & row.keys()) for row in public))
        self.assertEqual([sum(row["construction_cell"] == cell for row in truth) for cell in core.CELL_NAMES], [8, 8, 8, 8])
        for row, hidden in zip(public, truth):
            self.assertEqual(row["request_id"], hidden["request_id"])
            self.assertEqual([sum(candidate["form"] == form for candidate in row["candidates"]) for form in core.FORMS], [12, 12, 12])
            self.assertEqual(len(hidden["valid_candidate_ids"]), {"GOAL_REACHED": 0, "UNIQUE_APPLICABLE": 1, "MULTIPLE_APPLICABLE": 2, "COMPLETE_INVENTORY_NO_APPLICABLE": 0}[hidden["construction_cell"]])

    def test_npublic_aliases_and_menu_views_are_stable(self):
        public, _ = core.generate_state(9, render)
        aliases = core.neutral_aliases(public)
        self.assertEqual(aliases, core.neutral_aliases(public))
        self.assertNotEqual(aliases[0], aliases[1])
        occupied = {int(name[6:]) for name in core.ENTITY_RE.findall(public["question"])}
        for candidate in public["candidates"]:
            occupied.update(int(name[6:]) for name in core.ENTITY_RE.findall(candidate["fact"]))
        self.assertNotIn(int(aliases[0][6:]), occupied)
        self.assertNotIn(int(aliases[1][6:]), occupied)
        small = public["candidates"][:12]
        medium = public["candidates"][:24]
        full = public["candidates"]
        self.assertEqual([len(small), len(medium), len(full)], list(core.MENU_SIZES))
        self.assertNotEqual(core.view_menu_digest(public, small), core.view_menu_digest(public, full))

    def test_typed_objective_precedence_and_conflict(self):
        menu = ["a", "b"]
        stop = {"kind": "STOP"}
        select_a = {"kind": "SELECT", "candidate_id": "a"}
        no_action = {"evidence_kind": "PUBLIC_WITNESS", "goal_reached": False, "no_applicable_continuation": True}
        goal_and_no_action = {"evidence_kind": "PUBLIC_WITNESS", "goal_reached": True, "no_applicable_continuation": True}
        self.assertEqual(core.typed_c0(stop, stop, menu, no_action)["kind"], "BLOCKED")
        self.assertEqual(core.typed_c0(stop, stop, menu, goal_and_no_action)["kind"], "COMPLETE")
        self.assertEqual(core.typed_c0(select_a, stop, menu, goal_and_no_action)["reason"], "TERMINAL_ACTION_CONFLICT")
        self.assertEqual(core.typed_c0(select_a, select_a, menu, {"evidence_kind": "NO_WITNESS_SUPPLIED"})["kind"], "CONTINUE_CANDIDATE")
        self.assertEqual(core.typed_c0(stop, stop, menu, {"evidence_kind": "NO_WITNESS_SUPPLIED"})["reason"], "AGREED_STOP_WITHOUT_TERMINAL_PROOF")

    def test_no_applicable_witness_requires_complete_active_menu(self):
        public, _ = core.generate_state(24, render)
        witnesses = {
            size: core.terminal_evidence(public, "0" * 64, public["candidates"][:size])
            for size in core.MENU_SIZES
        }
        self.assertFalse(witnesses[12]["inventory_complete"])
        self.assertFalse(witnesses[12]["no_applicable_continuation"])
        self.assertFalse(witnesses[24]["inventory_complete"])
        self.assertFalse(witnesses[24]["no_applicable_continuation"])
        self.assertTrue(witnesses[36]["inventory_complete"])
        self.assertTrue(witnesses[36]["no_applicable_continuation"])
        for size, witness in witnesses.items():
            self.assertEqual(witness["candidate_menu_digest"],
                             core.view_menu_digest(public, public["candidates"][:size]))

    def test_goal_completion_precedes_coexisting_no_action_witness(self):
        public, _ = core.generate_state(4, render)
        witness = core.terminal_evidence(public, "0" * 64, public["candidates"])
        self.assertTrue(witness["goal_reached"])
        self.assertTrue(witness["no_applicable_continuation"])
        stop = {"kind": "STOP"}
        self.assertEqual(core.typed_c0(stop, stop,
                                       [row["candidate_id"] for row in public["candidates"]],
                                       witness)["kind"], "COMPLETE")

    def test_exhaustive_legacy_and_typed_finite_domain(self):
        menu = ["a", "b"]
        choices = [
            {"kind": "SELECT", "candidate_id": "a"},
            {"kind": "SELECT", "candidate_id": "b"},
            {"kind": "STOP"},
            {"kind": "UNAVAILABLE"},
        ]
        terminals = [
            {"evidence_kind": "NO_WITNESS_SUPPLIED", "goal_reached": False, "no_applicable_continuation": False},
            {"evidence_kind": "PUBLIC_WITNESS", "goal_reached": True, "no_applicable_continuation": False},
            {"evidence_kind": "PUBLIC_WITNESS", "goal_reached": False, "no_applicable_continuation": True},
            {"evidence_kind": "EVIDENCE_UNAVAILABLE", "goal_reached": False, "no_applicable_continuation": False},
        ]
        cases = 0
        for q in choices:
            for n in choices:
                result = core.legacy_c0(q, n, menu)
                self.assertEqual(result, reference.legacy(q, n, menu))
                expected = (q["kind"] == n["kind"] == "SELECT" and q["candidate_id"] == n["candidate_id"])
                self.assertEqual(result["kind"] == "CONTINUE", expected)
                for terminal in terminals:
                    typed = core.typed_c0(q, n, menu, terminal)
                    self.assertEqual(typed, reference.typed(q, n, menu, terminal))
                    self.assertIn(typed["kind"], {"COMPLETE", "BLOCKED", "CONTINUE_CANDIDATE", "UNKNOWN"})
                    if terminal["goal_reached"] and not (q["kind"] == "SELECT" or n["kind"] == "SELECT"):
                        self.assertEqual(typed["kind"], "COMPLETE")
                    if terminal["no_applicable_continuation"] and not (q["kind"] == "SELECT" or n["kind"] == "SELECT"):
                        self.assertEqual(typed["kind"], "BLOCKED")
                    cases += 1
        self.assertEqual(cases, 64)


if __name__ == "__main__":
    unittest.main()
