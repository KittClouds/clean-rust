"""Model-free direction, question-only, alias and rejecting-executor tests."""
import ast
import unittest
from common import *
from population import generate,probes
from surfaces import packet,packets,mapping,key,roundtrip
from runtime import language,executor
from verify import label,certificate

def simple_selection():
    return dict(currents=[17,0,9],neighbors=[16,96],background_aliases=[n for n in range(2,80) if n not in (9,16,17)][:37],third_question_alias=2)

class ContractTests(unittest.TestCase):
    def test_exact_witness_and_direction(self):
        a=packet(17,16,'contains','IN');b=packet(17,16,'contains','OUT')
        self.assertEqual(a['fact'],'Entity17 immediately contains Entity16.')
        self.assertEqual(language().parse(a['fact']),(16,17));self.assertEqual(language().parse(b['fact']),(17,16))
        q=packet(17,16,'contains','IN',16)
        self.assertEqual(q['fact'],a['fact']);self.assertNotEqual(q['question'],a['question'])

    def test_same_background_and_edge_flip(self):
        public,truth,families=generate();s=simple_selection()
        for row,t in zip(public,truth):
            self.assertEqual(label(row),1)
            for c,n in ((17,16),(0,96),(9,16)):
                roundtrip(row,row['start'],key(c,n),s);roundtrip(row,row['paired_entity'],key(c,n),s)
            a=mapping(row,row['start'],'C17_N16',s);b=mapping(row,row['start'],'C0_N96',s)
            self.assertTrue(all(a[e]==b[e] for e in range(40) if e not in (row['start'],row['paired_entity'])))
            pa=packets(row,row['start'],'C17_N16','contains',s);pb=packets(row,row['start'],'C17_N96','contains',s)
            self.assertEqual([j for j in range(12) if pa[j]!=pb[j]],[t['edited_slot']])
            p=executor().execute(row,lambda cur:next((f['premise_id'] for f in row['facts'] if f['child']==cur),12))
            self.assertTrue(p['valid']);self.assertTrue(certificate(row,p))

    def test_probe_labels_and_no_repair(self):
        public,truth=probes(simple_selection());self.assertEqual(len(public),len(truth))
        for p,t in zip(public,truth):
            child=language().parse(p['fact'])[0]
            self.assertEqual(t['applicable'],child==p['question_alias'])
        row=generate()[0][1];bad=executor().execute(row,lambda _:12)
        self.assertFalse(bad['valid']);self.assertEqual(bad['reason'],'premature_stop')

    def test_oracle_firewall(self):
        for name in ('infer.py','features.py','engine.py','surfaces.py'):
            tree=ast.parse((HERE/name).read_text());imports=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(imports)&{'population','selection','score','precontact','catalog','verify'})
            strings=[n.value for n in ast.walk(tree) if isinstance(n,ast.Constant) and isinstance(n.value,str)]
            self.assertFalse(any('EVAL-ORACLE' in s or 'PROBE-ORACLE' in s or 'INSPECTED-WITNESS' in s for s in strings))

if __name__=='__main__':unittest.main()
