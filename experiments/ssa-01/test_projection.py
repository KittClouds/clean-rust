import unittest
from semantic import graph,claim
from projection import project,obligations

def fixture(text):
    return dict(id='obligation:1',text=text,entities=[dict(id='b',name='Nia',type='agent'),dict(id='a',name='Devon',type='agent'),dict(id='k',name='key',type='key')],
        operational_context=dict(schema=dict(primary_agent='b',locations={},world=dict(lane='policy_tools',slots=['verified','consent','authenticated','eligible','refunded'],
            domains=[[0,1]]*5,actions=[dict(id='REFUND',type='REFUND',preconditions=[[2,'eq',1],[1,'eq',1]],permission=[[0,'eq',1]],effects=[[4,1]],environment_cost=1,policy_cost=0,binding=None)]))))

class ProjectionTests(unittest.TestCase):
    def test_consent_not_verification(self):
        r=fixture('Nia has consented.');g=graph(r,[claim('CONSENT',dict(agent='b'),[0,len(r['text'])])]);p=project(r,g)
        self.assertEqual(p['observation'],{'1':1});self.assertEqual(obligations(r,g)['candidates'][0]['permission'],'UNRESOLVED')
    def test_unknown_negative_obligation_changes(self):
        r=fixture('Nia has not consented.');r['operational_context']['background_observation']={'2':1,'0':1}
        a=graph(r,[claim('CONSENT',dict(agent='b'),[0,len(r['text'])],polarity='NEGATIVE')])
        b=graph(r,[claim('CONSENT',dict(agent='b'),[0,len(r['text'])],polarity='UNSPECIFIED',knowledge='EXPLICIT_UNKNOWN')])
        self.assertEqual(obligations(r,a)['candidates'][0]['physical'],'VIOLATED');self.assertEqual(obligations(r,b)['candidates'][0]['physical'],'UNRESOLVED')
    def test_ownership_cannot_satisfy_possession(self):
        r=fixture('Nia owns the key.');g=graph(r,[claim('OWNS',dict(agent='b',object='k'),[0,len(r['text'])])]);self.assertEqual(project(r,g)['observation'],{})
    def test_report_not_current(self):
        r=fixture('Nia is reportedly verified.');g=graph(r,[claim('IDENTITY_VERIFIED',dict(agent='b'),[0,len(r['text'])],scope='REPORTED')]);self.assertEqual(project(r,g)['observation'],{})
    def test_goal_not_achieved(self):
        r=fixture('Nia should be refunded.');g=graph(r,[claim('REFUND_COMPLETED',dict(agent='b'),[0,len(r['text'])],speech='GOAL')]);p=project(r,g)
        self.assertEqual(p['observation'],{});self.assertEqual(p['goals'],[[4,'eq',1]])
    def test_second_actor_not_primary(self):
        r=fixture('Devon has consented.');g=graph(r,[claim('CONSENT',dict(agent='a'),[0,len(r['text'])])]);self.assertEqual(project(r,g)['observation'],{})
    def test_conflict_blocks_whole_projection(self):
        r=fixture('Nia consented and did not consent.');g=graph(r,[claim('CONSENT',dict(agent='b'),[0,13]),claim('CONSENT',dict(agent='b'),[17,len(r['text'])],polarity='NEGATIVE')])
        self.assertIsNone(project(r,g)['observation']);self.assertEqual(obligations(r,g)['candidates'],[])
    def test_absence_does_not_become_false(self):
        r=fixture('Nia exists.');self.assertEqual(obligations(r,graph(r,[]))['candidates'][0]['physical'],'UNRESOLVED')
    def test_irrelevant_change_does_not_change_guard(self):
        r=fixture('Nia is eligible.');a=graph(r,[claim('ELIGIBLE',dict(agent='b'),[0,len(r['text'])])]);b=graph(r,[claim('ELIGIBLE',dict(agent='b'),[0,len(r['text'])],polarity='NEGATIVE')])
        self.assertEqual(obligations(r,a)['candidates'],obligations(r,b)['candidates'])
    def test_possible_consent_is_not_current_consent(self):
        r=fixture('Nia might consent.');g=graph(r,[claim('CONSENT',dict(agent='b'),[0,len(r['text'])],modality='POSSIBLE')])
        self.assertEqual(project(r,g)['observation'],{})
    def test_future_consent_is_not_current_consent(self):
        r=fixture('Nia will consent.');g=graph(r,[claim('CONSENT',dict(agent='b'),[0,len(r['text'])],time='FUTURE')])
        self.assertEqual(project(r,g)['observation'],{})
    def test_unspecified_time_not_current(self):
        r=fixture('Nia consented at some point.');g=graph(r,[claim('CONSENT',dict(agent='b'),[0,len(r['text'])],time='UNSPECIFIED')])
        self.assertEqual(project(r,g)['observation'],{})
    def test_possible_goal_not_committed_goal(self):
        r=fixture('Nia might aim for a refund.');g=graph(r,[claim('REFUND_COMPLETED',dict(agent='b'),[0,len(r['text'])],speech='GOAL',modality='POSSIBLE')])
        self.assertEqual(project(r,g)['goals'],[])
    def test_negative_location_goal_not_current_exclusion(self):
        r=fixture('Nia should not be in storage.')
        r['entities'].append(dict(id='site',type='location',name='storage'))
        r['operational_context']['schema']['locations']={'0':'site'}
        w=r['operational_context']['schema']['world'];w['slots'].append('location');w['domains'].append([0,1])
        g=graph(r,[claim('AT',dict(agent='b',location='site'),[0,len(r['text'])],polarity='NEGATIVE',speech='GOAL')])
        p=project(r,g);self.assertEqual(p['goals'],[[5,'ne',0]])
        self.assertEqual(p['observation'],{});self.assertEqual(p['exclusions'],{})

if __name__=='__main__':unittest.main()
