import unittest
from common import *
from spans import spans,WORLD_FIELDS
class SpanControls(unittest.TestCase):
    def test_all_input_fields_and_candidates(self):
        b=next(batches('TRAIN','effects'))
        for v in b['views']:
            s=spans(v)
            self.assertEqual(len(s['candidate']),len(v['actions']))
            for (a,z),action in zip(s['candidate'],v['actions']):self.assertEqual(json.loads(v['input_text'][a:z]),action)
            self.assertEqual(json.loads(v['input_text'][s['goal'][0]:s['goal'][1]]),v['goal'])
            self.assertEqual(len(s['bindings']),len(v['bindings']))
            self.assertEqual({k for k,_,_ in s['world']},set(k for k in WORLD_FIELDS if not isinstance(v[k],list) or v[k]))
    def test_every_renderer_roundtrip(self):
        from render import render,FAMILIES
        v=next(batches('TRAIN','consequence'))['views'][0];raw={k:x for k,x in v.items() if k!='input_text'}
        for family in FAMILIES:
            rendered=render(raw,family);s=spans(rendered)
            self.assertEqual(len(s['candidate']),len(v['actions']))
            for (a,z),action in zip(s['candidate'],v['actions']):self.assertEqual(json.loads(rendered['input_text'][a:z]),action)
    def test_dropped_semantic_field_rejected(self):
        v=copy.deepcopy(next(batches('TRAIN','effects'))['views'][0]);v['input_text']='\n'.join(x for x in v['input_text'].splitlines() if not x.startswith('transition_actions'))
        with self.assertRaises(ValueError):spans(v)
if __name__=='__main__':
    r=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(SpanControls))
    receipt(OUT/'span-tests-v01.json',{'status':'PASS' if r.wasSuccessful() else 'FAIL','tests':r.testsRun,'errors':len(r.errors),'failures':len(r.failures)})
    sys.exit(not r.wasSuccessful())
