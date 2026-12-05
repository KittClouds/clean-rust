import unittest,tempfile
from pathlib import Path
from qualification import failures,ROUTES,output_valid
from score import case
from semantic import graph,claim
from test_semantic import fixture

class QualificationTests(unittest.TestCase):
    def test_failed_route_never_becomes_safe_refusal_success(self):
        r=fixture('Nia consented.')
        g=graph(r,[claim('CONSENT',dict(agent='p7'),[0,len(r['text'])])])
        p=failures([r],'failure')[0];s=case(r,g,p)
        self.assertIsNotNone(s['invalid_prediction']);self.assertEqual(s['joint']['missed'],1)
        self.assertFalse(s['graph_exact'])
    def test_eight_unique_routes(self):
        self.assertEqual(len(ROUTES),8);self.assertEqual(len(set(ROUTES)),8)
    def test_malformed_output_becomes_failure_not_queue_exception(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'malformed.jsonl'
            from common import jsonl
            jsonl(p,[['not-a-graph']])
            self.assertFalse(output_valid(p,[dict(id='one')]))
            self.assertFalse(output_valid(Path(d)/'missing.jsonl',[dict(id='one')]))

if __name__=='__main__':unittest.main()
