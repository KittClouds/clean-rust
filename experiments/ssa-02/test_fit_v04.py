import re
import unittest
import torch
from common import PACKAGE, lines, read
from dag_readout_v04 import Readout, token_record, loss, decode
from graph_v04 import validate
from train_v04 import contrasts


class WordTokenizer:
    """Capacity/offset fixture only; never substitutes for real tokenizer check."""
    def __call__(self,text,**kwargs):
        spans=[m.span() for m in re.finditer(r'\S+',text)]
        return dict(input_ids=list(range(len(spans))),attention_mask=[1]*len(spans),offset_mapping=spans)


class FitPreflightTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        root=PACKAGE/'development-v04'
        cls.rows=list(lines(root/'INPUTS.jsonl')); cls.refs=list(lines(root/'REFERENCES.jsonl'))
        cls.split=read(root/'SPLIT.json'); cls.pairs=list(lines(root/'PAIRS.jsonl'))

    def test_complete_corpus_teacher_capacity_fixture(self):
        for row,reference in zip(self.rows,self.refs):
            token_record(WordTokenizer(),row,reference)

    def test_same_targets_capacity_and_gradient(self):
        index=next(i for i,g in enumerate(self.refs) if g['groups'])
        record=token_record(WordTokenizer(),self.rows[index],self.refs[index]); hidden=torch.randn(len(record['offsets']),24)
        heads=[]
        for arm in ('R1','R2'):
            torch.manual_seed(22); heads.append(Readout(arm,hidden=24,width=12))
        self.assertEqual(list(heads[0].state_dict()),list(heads[1].state_dict()))
        for key in heads[0].state_dict(): self.assertTrue(torch.equal(heads[0].state_dict()[key],heads[1].state_dict()[key]))
        for head in heads:
            total,_,_=loss(head(hidden,record),record); total.backward()
            self.assertTrue(torch.isfinite(total)); validate(self.rows[index],decode(head,hidden,record))

    def test_contrasts_fit_only_and_content_preserving(self):
        from train_v04 import content_key
        fit=[i for i,r in enumerate(self.rows) if self.split[r['id']]=='TRAIN_FIT']
        positive,negative=contrasts(self.rows,self.refs,fit,self.pairs)
        self.assertTrue(positive); self.assertTrue(negative)
        for i,j in positive.items():
            self.assertIn(i,fit); self.assertIn(j,fit)
            self.assertEqual(content_key(self.refs[i]),content_key(self.refs[j]))
        for i,j in negative.items(): self.assertNotEqual(content_key(self.refs[i]),content_key(self.refs[j]))


if __name__=='__main__': unittest.main()
