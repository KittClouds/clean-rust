import unittest
import numpy as np
from role_control_v02 import role_first
from core import structures


class Tests(unittest.TestCase):
    def test_prune_before_compete_preserves_both_true_polarities(self):
        action={'type':'OPEN','args':{'target':'e0'}}
        keys=[('STATE','e0','openness','closed'),('STATE','e0','openness','open')]
        view={'bindings':[{'id':'e0'}],'actions':[action],
              'observed_relations':[],'scheduled_observations':[]}
        row={'keys':keys,'actions':[action],'structure':structures(view,keys)}
        sig=row['structure']['signatures'][0]
        cal={'role_templates':{'OPEN/0':[sig[1]],'OPEN/1':[sig[0]],
                               'OPEN/2':[sig[1]],'OPEN/3':[sig[0]]}}
        logits=np.array([[[5.,4.,5.,4.],[5.,4.,5.,4.]]])
        result=role_first(row,logits,'role_first_zero',cal)
        np.testing.assert_array_equal(result,[[[False,True,False,True],[True,False,True,False]]])

    def test_no_added_positives(self):
        row={'actions':[{'type':'WAIT','args':{}}],
             'structure':{'signatures':[['x']],'scheduled':[False],
                          'observed':[None],'any_schedule':False}}
        logits=np.full((1,1,4),-1.)
        self.assertFalse(role_first(row,logits,'role_first_zero',{'role_templates':{}}).any())


if __name__=='__main__':unittest.main()
