"""usage: make_page.py theseus.wasm. Puts the compiled machine and the text of the rule into page.html and writes theseus.html."""
import base64
import json
import pathlib
import sys

here = pathlib.Path(__file__).resolve().parent
page = (here / "page.html").read_text(encoding="utf-8")
rule = (here.parent / "rules/healer.rule").read_text(encoding="utf-8")
page = page.replace("@WASM@", base64.b64encode(pathlib.Path(sys.argv[1]).read_bytes()).decode()).replace("@RULE@", json.dumps(rule))
(here / "theseus.html").write_text(page, encoding="utf-8", newline="\n")
