"""Contract tests run before any v07 fit or procedure selection."""
import unittest
from unittest.mock import patch
from routing import segments,route
class FakeModel:
    def choose(self,text,hypotheses):
        heading='record' in text.lower()
        return [[0,.99 if heading and i==0 or not heading and i==1 else .01,0] for i,_ in enumerate(hypotheses)]
def fake(n,method,*args):
    if n=='nli':return FakeModel()
    q=args[0].lower();r='GOAL' if 'goal' in q else 'CURRENT_ASSERTION'
    return dict(role=r,score=.99,margin=.98,scores={r:.99})
class Contract(unittest.TestCase):
    def test_source_partition(self):
        for t in ['Title\nA is here.\n\nB is there.', 'Quote: “One.\nTwo.”\nFact.', 'Cost 1.25.','  \nUnknown material']:
            ss,q=segments(t);self.assertEqual(''.join(s['quote'] for s in ss),t)
            self.assertEqual(ss[0]['start'],0);self.assertEqual(ss[-1]['end'],len(t))
    def test_quote_atomic(self):
        ss,q=segments('“A.\nB.”\nC.');self.assertFalse(q);self.assertEqual(len(ss),2)
    def test_unclosed_quote(self):self.assertTrue(segments('“A.\nB.')[1])
    @patch('routing.call',side_effect=fake)
    def test_colon_scope_invariance(self,_):
        for t in ['Current record:\nRobot is here.', 'Current record\nRobot is here.', 'Current record: Robot is here.']:
            d=route(t);n=d['nodes'][-1];self.assertEqual(n['role'],'CURRENT_ASSERTION');self.assertEqual(n['kind'],'ASSERTION')
            self.assertTrue(d['accounting']['complete']);self.assertEqual(d['accounting']['characters'],d['accounting']['covered'])
    @patch('routing.call',side_effect=fake)
    def test_unknown_is_not_dropped(self,_):
        d=route('Strange operative matter.');self.assertEqual(d['nodes'][0]['disposition'],'OPERATIVE')
    @patch('routing.call',side_effect=fake)
    def test_every_span_proposed(self,_):
        d=route('Robot is here.\nGoal: Robot is there.');self.assertTrue(all(n['role_proposals'] for n in d['nodes'] if n['kind']!='WHITESPACE'))
if __name__=='__main__':unittest.main()
