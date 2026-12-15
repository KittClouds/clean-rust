"""Known-solvable TRAIN-only controls before any acquisition fit."""
import unittest
from common import *
from prepare import target_state
class Controls(unittest.TestCase):
    def test_unknown_not_zero(self):
        self.assertEqual(target_state({'supervised_canonical':{}},'actual_facts_added'),'UNKNOWN_UNAVAILABLE')
        self.assertEqual(target_state({'supervised_canonical':{'legal':False}},'actual_facts_added'),'NOT_APPLICABLE')
        self.assertEqual(target_state({'supervised_canonical':{'actual_facts_added':[]}},'actual_facts_added'),'KNOWN_ZERO_CHANGE')
    def test_null_not_zero_distance(self):
        self.assertEqual(target_state({'supervised_canonical':{'remaining_distance':None}},'remaining_distance'),'CERTIFIED_UNREACHABLE')
        self.assertEqual(target_state({'supervised_canonical':{'remaining_distance':0}},'remaining_distance'),'KNOWN')
    def test_wait_operator_empty(self):
        v=next(batches('TRAIN','effects'))['views'][0];a=next(a for a in v['actions'] if a['type']=='WAIT')
        op=operator(a,v);self.assertEqual(op.add,());self.assertEqual(op.rm,())
        self.assertEqual(observable_status(a,v),'CERTAIN_LEGAL')
    def test_effect_query_universe_independent_of_teacher(self):
        b=next(batches('TRAIN','effects'));v=b['views'][0];u=effect_universe(v)
        b['targets']={'poison':'never input'};self.assertEqual(u,effect_universe(v))
        for a in v['transition_actions']:
            op=operator(a,v);self.assertTrue(set(op.add).issubset(u));self.assertTrue(set(op.rm).issubset(u))
    def test_hidden_targets_stay_masked(self):
        b=next(batches('TRAIN','uncertainty'))
        self.assertEqual(b['targets']['disposition'],'UNRESOLVED')
        self.assertTrue(all(not c['supervised_canonical'] for c in b['targets']['candidates']))
    def test_portable_runtime(self):
        import bank2.sim
        self.assertIn('vendor',str(Path(bank2.sim.__file__)))
if __name__=='__main__':
    result=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(Controls))
    if OUT.exists():receipt(OUT/'preparation-tests-v01.json',{'status':'PASS' if result.wasSuccessful() else 'FAIL','tests':result.testsRun,
        'failures':len(result.failures),'errors':len(result.errors),'TRAIN_only':True})
    sys.exit(not result.wasSuccessful())
