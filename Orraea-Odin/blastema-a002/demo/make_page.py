"""Puts the grown genomes into the page. usage: python -I make_page.py"""
import json
from pathlib import Path

here = Path(__file__).resolve().parent
files = {f.stem: f.read_text() for f in sorted((here.parent / "genomes").glob("*.txt"))}
names = json.loads((here / "names.json").read_text(encoding="utf8"))
page = (here / "page.html").read_text(encoding="utf8")
page = page.replace("@GENOMES@", json.dumps({f: files[f] for f, _ in names["cells"]})).replace("@NAMES@", json.dumps(names)).replace("@NOTE@", names["note"])
(here / "blastema.html").write_text(page, encoding="utf8", newline="\n")
