"""Model-free tests for label-blind native observer feature construction."""
from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src" / "v02"))
sys.path.insert(0, str(ROOT / "src" / "engine_v01"))

from observer_inputs import build_menu_specs, feature_abi_hash, transform_form
from population import make_state


class ObserverInputTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.aliases = json.loads(Path(
            "C:/phoenix-target-overgraph/ff-ub-53-20261018-v02/ALIAS-SELECTION.json"
        ).read_text(encoding="utf-8"))
        cls.source_map = json.loads((ROOT / "SOURCE-MAP-v01.json").read_text(encoding="utf-8"))
        cls.abi = feature_abi_hash(cls.source_map)

    def test_u0_fixed_and_u1_standalone(self) -> None:
        public, _ = make_state("DEV-A", "MULTIPLE_APPLICABLE", 4, 36, self.aliases)
        menus, texts = build_menu_specs(public, self.aliases, self.abi)
        self.assertEqual([menu["candidate_count"] for menu in menus], [12, 24, 36])
        self.assertEqual(len({menu["neutral_goal_u0"] for menu in menus}), 1)
        self.assertEqual(len({menu["menu_id"] for menu in menus}), 3)
        self.assertGreater(len(texts), 0)
        for menu in menus:
            visible_aliases = {
                int(value)
                for candidate in public["candidates"][:menu["candidate_count"]]
                for value in __import__("re").findall(r"Entity([0-9]+)", candidate["fact"])
            }
            visible_aliases.add(int(public["current"][6:]))
            visible_aliases.add(int(public["goal"][6:]))
            self.assertNotIn(menu["neutral_goal_u1"], visible_aliases)
            self.assertEqual(menu["inventory_complete"], menu["candidate_count"] == 36)

    def test_all_registered_voices_preserve_relation_direction(self) -> None:
        packet = {"fact": "Entity22 immediately contains Entity17.",
                  "question": "Which premise gives the immediate container of Entity17? The goal is Entity1."}
        expected = {
            "original": "Entity17 is immediately inside Entity22.",
            "contains": "Entity22 immediately contains Entity17.",
            "passive": "Entity17 is immediately contained by Entity22.",
        }
        for form, fact in expected.items():
            self.assertEqual(transform_form(packet, form)["fact"], fact)

    def test_public_order_identity_and_feature_cache(self) -> None:
        public, _ = make_state("DEV-B", "UNIQUE_APPLICABLE", 9, 41, self.aliases)
        menus, texts = build_menu_specs(public, self.aliases, self.abi)
        self.assertEqual(menus[0]["candidate_order"], [c["occurrence_id"] for c in public["candidates"][:12]])
        self.assertEqual(menus[2]["candidate_order"], [c["occurrence_id"] for c in public["candidates"]])
        self.assertEqual(len({key for key in texts}), len(texts))
        self.assertTrue(all(len(packet["text"]) > 20 for packet in texts.values()))


if __name__ == "__main__":
    unittest.main(verbosity=2)
