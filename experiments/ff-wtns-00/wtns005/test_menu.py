import hashlib
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from evidence_menu import (
    REGION_LIMIT, TOKEN_LIMIT, lexical_adapter, read_sources, select, windows,
)


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def pin(raw, side="before"):
    return {"source_id": "development", "version_id": side, "sha256": digest(raw)}


def fragments(raw, rows):
    for span in rows:
        lo, hi = span["byte_start"], span["byte_end"]
        assert 0 <= lo < hi <= len(raw)
        chunk = raw[lo:hi]
        assert digest(raw) == span["source_sha256"]
        assert digest(chunk) == span["span_sha256"]
        yield chunk.decode("utf8")


class MenuTests(unittest.TestCase):
    def test_crlf_unicode_retains_heading_and_command_explanation(self):
        raw = (
            "# Décisions 🧪\r\n\r\n"
            "The launch command now requires café-mode.\r\n"
            "This wrapped line qualifies the launch.\r\n\r\n"
            "~~~shell\r\nlaunch écu\r\n~~~\r\n"
            "Use the fallback only offline.\r\n"
        ).encode()
        rows, omitted = windows(raw, pin(raw), "before")
        self.assertEqual(omitted, [])
        combined = next(r for r in rows if all(
            term in r["text"] for term in ("café-mode", "launch écu", "only offline")
        ))
        self.assertEqual(combined["presentation"], "technical_context")
        text, heading = fragments(raw, [combined["evidence"], *combined["context"]])
        self.assertIn("mode.\r\nThis wrapped", text)
        self.assertEqual(heading, "# Décisions 🧪\r\n")

    def test_table_splits_retain_pinned_column_context(self):
        raw = ("# Versions\r\n| Edition | Status |\r\n| :--- | ---: |\r\n"
               + "".join(f"| V{i} | opération retirée |\r\n" for i in range(100))).encode()
        rows, deferred = windows(raw, pin(raw), "before")
        self.assertFalse(deferred)
        target = next(row for row in rows if "V99" in row["text"] and "V0 " not in row["text"])
        self.assertIn("| Edition | Status |\r\n| :--- | ---: |\r\n",
                      list(fragments(raw, target["context"])))
        self.assertIn("V99", next(fragments(raw, [target["evidence"]])))

    def test_unclosed_fence_and_oversize_line_are_visible_deferrals(self):
        raw = ("# Intro\n" + "漢" * 1000 + "\n\nCurrent V3.\n\n"
               + "~~~~shell\nlaunch v4\n~~~\nStay inside the malformed block.\n").encode()
        rows, deferred = windows(raw, pin(raw), "before")
        self.assertTrue(any("Current V3" in r["text"] for r in rows))
        self.assertFalse(any("launch v4" in r["text"] for r in rows))
        self.assertEqual([r["reason"] for r in deferred],
                         ["unit_exceeds_region_budget", "unresolved_fence"])
        self.assertTrue(all(fragments(raw, [r["evidence"] for r in deferred])))

    def test_caps_pins_and_adapter(self):
        sources = {
            side: "".join(f"## Decision {i}\n\nDeployment API {side} {i} denied.\n\n"
                          for i in range(40)).encode()
            for side in ("before", "after")
        }
        case = {"subject":"Deployment", "question":"Which Deployment API was denied?",
                **{side:pin(data, side) for side,data in sources.items()}}
        for budget in (96, TOKEN_LIMIT):
            rows, trace = select(case, sources, token_limit=budget)
            self.assertEqual((rows, trace), select(case, sources, token_limit=budget))
            self.assertEqual(set(trace["regions_by_side"]), set(sources))
            self.assertLessEqual(len(rows), REGION_LIMIT)
            self.assertLessEqual(sum(row["cost"] for row in rows), budget)
            for row in rows:
                self.assertTrue(all(fragments(sources[row["side"]], [row["evidence"], *row["context"]])))
                self.assertEqual(set(lexical_adapter(row)),
                                 {"text","side","heading","presentation","role","evidence","score","facet"})
        with self.assertRaisesRegex(ValueError, "source pin"):
            select(case, {**sources, "before": b"wrong"})
        malformed = b"a\xffb"
        with self.assertRaises(UnicodeDecodeError):
            select({**case, "after":pin(malformed, "after")}, {**sources, "after":malformed})

    def test_source_paths_stay_in_request_directory(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp)
            (path / "a").write_bytes(b"A")
            pins = {"before":{"path":"a"}, "after":{"path":"a"}}
            self.assertEqual(read_sources(pins, path), {"before":b"A", "after":b"A"})
            with self.assertRaisesRegex(ValueError, "outside packet"):
                read_sources({**pins, "after":{"path":"../other"}}, path)


if __name__ == "__main__":
    unittest.main()
