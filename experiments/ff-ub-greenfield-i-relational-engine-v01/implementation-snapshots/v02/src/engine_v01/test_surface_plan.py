"""Model-free tests for the frozen one-factor stress plan."""
from __future__ import annotations

import json
import re
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src" / "v02"))
sys.path.insert(0, str(ROOT / "src" / "engine_v01"))

from observer_inputs import feature_abi_hash
from policy_core import parse_fact
from population import make_state
from surface_plan import build_state_views, duplicate_occurrence, identity_substitution, permuted_order


class SurfacePlanTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.selection = json.loads(Path(
            "C:/phoenix-target-overgraph/ff-ub-53-20261018-v02/ALIAS-SELECTION.json"
        ).read_text(encoding="utf-8"))
        cls.source_map = json.loads((ROOT / "SOURCE-MAP-v01.json").read_text(encoding="utf-8"))
        cls.abi = feature_abi_hash(cls.source_map)
        cls.public, _ = make_state("DEV-A", "MULTIPLE_APPLICABLE", 4, 36, cls.selection)

    def test_bijection_and_surface_stability(self) -> None:
        mapped, mapped_selection = identity_substitution(self.public, self.selection)
        names = [int(value) for value in re.findall(r"Entity([0-9]+)", self.public["question"])]
        mapped_names = [int(value) for value in re.findall(r"Entity([0-9]+)", mapped["question"])]
        self.assertEqual(len(set(mapped_names)), len(set(names)))
        self.assertNotEqual(self.public["question"], mapped["question"])
        self.assertEqual(len(set(mapped_selection["currents"])), len(mapped_selection["currents"]))
        self.assertEqual({c["occurrence_id"] for c in mapped["candidates"]},
                         {c["occurrence_id"] for c in self.public["candidates"]})

    def test_permutation_and_duplicate_keep_action_identity_semantics(self) -> None:
        shuffled = permuted_order(self.public)
        self.assertNotEqual([c["occurrence_id"] for c in shuffled["candidates"]],
                            [c["occurrence_id"] for c in self.public["candidates"]])
        self.assertEqual({c["occurrence_id"] for c in shuffled["candidates"]},
                         {c["occurrence_id"] for c in self.public["candidates"]})
        duplicate = duplicate_occurrence(self.public)
        source = next(c for c in duplicate["candidates"][:-1]
                      if c["text"] == duplicate["candidates"][-1]["text"])
        self.assertNotEqual(source["occurrence_id"], duplicate["candidates"][-1]["occurrence_id"])
        self.assertEqual(source["text"], duplicate["candidates"][-1]["text"])

    def test_one_factor_views_preserve_direction_and_mark_incomplete_menus(self) -> None:
        views, packets = build_state_views(self.public, self.selection, self.abi)
        arms = {view["surface_arm"] for view in views}
        self.assertEqual(arms, {"BASE_MIXED", "PERMUTED_MIXED", "IDENTITY_SUBSTITUTED_MIXED",
                               "FORM_ORIGINAL", "FORM_CONTAINS", "FORM_PASSIVE",
                               "DUPLICATE_OCCURRENCE"})
        base = [view for view in views if view["surface_arm"] == "BASE_MIXED"]
        self.assertEqual([len(view["candidates"]) for view in base], [12, 24, 36])
        self.assertEqual([view["inventory_complete"] for view in base], [False, False, True])
        for form in ("FORM_ORIGINAL", "FORM_CONTAINS", "FORM_PASSIVE"):
            view = next(item for item in views if item["surface_arm"] == form)
            parsed = [parse_fact(candidate["fact"]) for candidate in view["candidates"]]
            self.assertTrue(all(edge is not None for edge in parsed))
        duplicate_view = next(item for item in views if item["surface_arm"] == "DUPLICATE_OCCURRENCE")
        self.assertEqual(len(duplicate_view["candidates"]), 37)
        self.assertEqual(len(packets), len(set(packets)))
        forbidden = {"root", "family_id", "construction_cell", "semantic_edges", "truth"}
        self.assertTrue(forbidden.isdisjoint(duplicate_view))
        self.assertTrue(all(forbidden.isdisjoint(candidate) for candidate in duplicate_view["candidates"]))


if __name__ == "__main__":
    unittest.main(verbosity=2)
