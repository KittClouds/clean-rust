"""Puts oracles/engine.js into demo/page.html. The result is one single file, demo/goldentimegel.html."""
import pathlib
here = pathlib.Path(__file__).resolve().parent
page, engine = (here / 'page.html').read_text(encoding='utf8'), (here.parent / 'oracles' / 'engine.js').read_text(encoding='utf8')
a, b = '/*ENGINE*/\n', '/*END OF ENGINE*/'
assert page.count(a + b) == 1 and '</script' not in engine
(here / 'goldentimegel.html').write_text(page.replace(a + b, a + engine + b), encoding='utf8', newline='\n')
