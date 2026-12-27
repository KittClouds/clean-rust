"""Puts a00's engine.js and oracles/homes.js into demo/page.html. The result is one single file, demo/mobile-homes.html."""
import pathlib
here = pathlib.Path(__file__).resolve().parent
page = (here / 'page.html').read_text(encoding='utf8')
engine = ''.join((here.parents[1] / p).read_text(encoding='utf8') for p in ('bc-goldentimegel-a00/oracles/engine.js', 'bc-goldentimegel-a03/oracles/homes.js'))
a, b = '/*ENGINE*/\n', '/*END OF ENGINE*/'
assert page.count(a + b) == 1 and '</script' not in engine
(here / 'mobile-homes.html').write_text(page.replace(a + b, a + engine + b), encoding='utf8', newline='\n')
