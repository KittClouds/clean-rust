"""Puts a00's engine.js, a01's nest.js and oracles/dream.js into demo/page.html. The result is one single file, demo/the-gel-that-dreams.html."""
import pathlib
here = pathlib.Path(__file__).resolve().parent
page = (here / 'page.html').read_text(encoding='utf8')
engine = ''.join((here.parents[1] / p).read_text(encoding='utf8') for p in ('bc-goldentimegel-a00/oracles/engine.js', 'bc-goldentimegel-a01/oracles/nest.js', 'bc-goldentimegel-a02/oracles/dream.js'))
a, b = '/*ENGINE*/\n', '/*END OF ENGINE*/'
assert page.count(a + b) == 1 and '</script' not in engine
(here / 'the-gel-that-dreams.html').write_text(page.replace(a + b, a + engine + b), encoding='utf8', newline='\n')
