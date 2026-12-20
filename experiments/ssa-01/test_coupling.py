import unittest,json
from predicted_coupling import diagnostic_context,decision

class CouplingTests(unittest.TestCase):
    def test_explicit_public_task_and_no_discussed_slot_repair(self):
        row={'operational_context':{'schema':{'world':dict(lane='policy_tools',
            slots=['consent','refunded','authenticated'],domains=[[0,1]]*3,
            actions=[dict(id='REFUND')])}}}
        got=diagnostic_context(row,{'0'})['operational_context']
        self.assertEqual(got['public_goal'],[[1,'eq',1]])
        self.assertEqual(got['offered_actions'],['REFUND'])
        self.assertNotIn('0',got['background_observation'])
        self.assertNotIn('public_goal',row['operational_context'])
    def test_decision_not_evidence_receipt_comparison(self):
        payload=dict(decision=dict(mode='ACT',optimal_actions=['X']),grounded_observation=['diagnostic'])
        self.assertEqual(decision(dict(status='ENGINE_SIMULATION',stdout=json.dumps(payload))),payload['decision'])
        self.assertIsNone(decision(dict(status='WITHHELD_INCOMPLETE_ACQUISITION')))

if __name__=='__main__':unittest.main()
