import importlib.util
import unittest
from pathlib import Path


SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "build_omega_book_v02.py"
SPEC = importlib.util.spec_from_file_location("omega_v02", SCRIPT)
omega = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(omega)


class OmegaV02ExtractionTests(unittest.TestCase):
    def test_python_docs_main_body_drops_navigation(self):
        html = b'<html><nav>navigation phrase</nav><div class="body" role="main"><h1>Heading</h1><p>main text here</p><div class="related">next topic</div></div><footer>footer phrase</footer></html>'
        value = omega.python_docs_text(html)
        self.assertIn("main text here", value)
        self.assertNotIn("navigation phrase", value)
        self.assertNotIn("footer phrase", value)
        self.assertNotIn("next topic", value)

    def test_wikipedia_markup_removal_preserves_plaintext(self):
        value = omega.wiki_plaintext("Lead text. {{template|x=y}}\n[[Target|display]] and <ref>citation</ref>.")
        self.assertIn("Lead text", value)
        self.assertIn("display", value)
        self.assertNotIn("template", value)
        self.assertNotIn("citation", value)

    def test_gutenberg_body_requires_markers(self):
        self.assertEqual(omega.clean_gutenberg(b"*** START OF THE PROJECT GUTENBERG EBOOK x ***\nBody text.\n*** END OF THE PROJECT GUTENBERG EBOOK x ***"), "Body text.")
        with self.assertRaises(ValueError):
            omega.clean_gutenberg(b"unmarked source text")

    def test_cnxml_excludes_nonprose_structures(self):
        xml = b'<document xmlns="urn:test"><title>Unit</title><para>Keep this prose.</para><table><para>drop table text</para></table><exercise><para>drop exercise</para></exercise></document>'
        title, text = omega.cnxml_extract(xml)
        self.assertEqual(title, "Unit")
        self.assertIn("Keep this prose", text)
        self.assertNotIn("drop table", text)
        self.assertNotIn("drop exercise", text)

    def test_tatoeba_split_is_stable_and_binary(self):
        for owner in ("alpha", "beta", "gamma"):
            self.assertEqual(omega.owner_split(owner), omega.owner_split(owner))
            self.assertIn(omega.owner_split(owner), {"dev", "confirm"})

    def test_tokenization_uses_nfkc_casefold_and_excludes_underscore(self):
        self.assertEqual([x[0] for x in omega.token_iter("Ａ_B Straße")], ["a", "b", "strasse"])


if __name__ == "__main__":
    unittest.main()
