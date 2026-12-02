import unittest
import torch
from pooling import character_span,span_mask

class QuestionPoolingTests(unittest.TestCase):
    def test_boundaries_padding_specials(self):
        offsets=torch.tensor([[[0,0],[0,11],[11,15],[15,18],[18,19],[0,0],[19,22]]])
        special=torch.tensor([[1,0,0,0,0,1,0]])
        attention=torch.tensor([[1,1,1,1,1,1,0]])
        self.assertEqual(span_mask(offsets,special,attention,[(14,19)]).tolist(),
                         [[False,False,True,True,True,False,False]])
    def test_question_occurs_in_observation(self):
        e={'observation_text':'Is Mira active? was written on a form.',
           'question':'Is Mira active?'}
        e['text']='Observation: '+e['observation_text']+'\nQuestion: '+e['question']
        a,b=character_span(e)
        self.assertEqual(e['text'][a:b],e['question'])
        self.assertGreater(a,e['text'].index(e['question']))
    def test_empty_span_is_rejected(self):
        with self.assertRaises(AssertionError):
            span_mask(torch.tensor([[[0,0]]]),torch.tensor([[1]]),torch.tensor([[1]]),[(2,5)])
    def test_labels_do_not_affect_span(self):
        e={'observation_text':'Mira is active.','question':'Is Mira active?'}
        e['text']='Observation: '+e['observation_text']+'\nQuestion: '+e['question']
        self.assertEqual(character_span({**e,'label':0}),character_span({**e,'label':2}))

if __name__=='__main__':unittest.main()
