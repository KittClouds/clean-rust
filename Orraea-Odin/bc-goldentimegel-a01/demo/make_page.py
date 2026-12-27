"""Puts base camp's engine.js and oracles/nest.js into demo/page.html. The result is one single file, demo/gels-inside-gels.html."""
import pathlib
here = pathlib.Path(__file__).resolve().parent
page = (here / 'page.html').read_text(encoding='utf8')
engine = (here.parents[1] / 'bc-goldentimegel-a00/oracles/engine.js').read_text(encoding='utf8') + (here.parent / 'oracles/nest.js').read_text(encoding='utf8')
a, b = '/*ENGINE*/\n', '/*END OF ENGINE*/'
assert page.count(a + b) == 1 and '</script' not in engine
(here / 'gels-inside-gels.html').write_text(page.replace(a + b, a + engine + b), encoding='utf8', newline='\n')
