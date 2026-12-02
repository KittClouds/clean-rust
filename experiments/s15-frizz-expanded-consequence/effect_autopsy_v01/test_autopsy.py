"""Synthetic tests: no bank examples, no protected/DEV access."""
import unittest
import numpy as np
from core import decode,exclusive,structures,signature,partition
from analyze import Metric


def row(schedule=False):
    actions=[{'type':'WAIT','args':{}},{'type':'MOVE','args':{'agent':'e0','src':'e1','dst':'e2'}}]
    keys=[('AT','e0','e1'),('AT','e0','e2')]
    view={'bindings':[{'id':x} for x in ('e0','e1','e2')],'actions':actions,
          'observed_relations':[{'predicate':'AT','args':['e0','e1'],'polarity':True},
                                {'predicate':'AT','args':['e0','e2'],'polarity':False}],
          'scheduled_observations':[{'key':keys[0]}] if schedule else []}
    return {'actions':actions,'keys':keys,'structure':structures(view,keys)}


class Tests(unittest.TestCase):
    def setUp(self):self.cal={'global_thresholds':[0.]*4,'predicate_thresholds':{},'role_templates':{}}

    def test_untouched(self):
        x=np.array([[[1.,2.,-1.,0.]]])
        np.testing.assert_array_equal(decode({},x,'untouched',self.cal),x>0)

    def test_exclusive_ties_and_unchanged(self):
        x=np.array([[[1.,2.,3.,3.],[-1.,-2.,1.,0.]]])
        np.testing.assert_array_equal(exclusive(x),[[[False,True,False,False],[False,False,True,False]]])

    def test_actual_consistency_not_operator(self):
        r=row();x=np.zeros((2,2,4));x[:,:,0]=2;x[:,:,2]=2
        p=decode(r,x,'consistent',self.cal)
        self.assertFalse(p[1,0,0]);self.assertTrue(p[1,0,2]);self.assertTrue(p[1,1,0])

    def test_wait_schedule_not_erased(self):
        x=np.zeros((2,2,4));x[:,:,0]=2;x[:,:,2]=2
        self.assertFalse(decode(row(),x,'consistent',self.cal)[0].any())
        p=decode(row(True),x,'consistent',self.cal)
        self.assertTrue(p[0,1,0]);self.assertFalse(p[0,:,2:].any())

    def test_negative_observation_remove(self):
        x=np.zeros((2,2,4));x[:,:,1]=2
        p=decode(row(),x,'consistent',self.cal)
        self.assertTrue(p[1,0,1]);self.assertFalse(p[1,1,1])

    def test_role_template_and_schedule_exemption(self):
        r=row(True);self.cal['role_templates']={'MOVE/0':[],'MOVE/2':[]}
        x=np.zeros((2,2,4));x[:,:,0]=2;x[:,:,2]=2
        p=decode(r,x,'role_projected',self.cal)
        self.assertTrue(p[1,0,0]);self.assertFalse(p[1,1,0]);self.assertFalse(p[1,:,2].any())

    def test_literal_collision_and_role_signature(self):
        v={'bindings':[{'id':'e0'}],'actions':[{'type':'SET','args':{'agent':'e0'}}],
           'observed_relations':[],'scheduled_observations':[]}
        keys=[('STATE','e0','ready'),('STATE','e0','active')]
        s=structures(v,keys)
        self.assertEqual(s['collisions'],[[0,1]])
        self.assertNotEqual(s['signatures'][0][0],s['signatures'][0][1])

    def test_mask_application_and_joint_exact(self):
        m=Metric();y=np.array([[[True,False],[False,False]]]);p=y.copy()
        m.add(y,p,p,p,'f');r=m.report()
        self.assertEqual(r['candidate_exact'],1.);self.assertEqual(r['micro_F1'],1.)
        self.assertEqual(r['root_exact'],1.);self.assertEqual(r['contradictory_labels'],0)

    def test_family_partition_disjoint_deterministic(self):
        s={'TRAIN_val_families':['b','a','c','d'],'fit_probe_families':['e']}
        p=partition(s);self.assertEqual(p,partition(s))
        self.assertEqual(list(p.values()).count('TRAIN_val_audit'),2)
        self.assertEqual(p['e'],'TRAIN_fit_probe')


if __name__=='__main__':unittest.main()
