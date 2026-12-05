"""Model-free entry equivalence, alias identity and rejecting-executor tests."""
import ast
import unittest
from common import *
from population import generate,direct
from surfaces import mapping,packets,roundtrip
from verify import label,certificate
from runtime import executor

class ContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.public,cls.truth,cls.families=generate()

    def test_direct_reached_packets_and_mappings(self):
        for row in self.public:
            for anchor in ANCHORS:
                for condition in CONDITIONS:
                    self.assertEqual(packets(row,row['terminal_entry'],anchor,condition),packets(direct(row),row['terminal_entry'],anchor,condition))
                self.assertEqual(mapping(row,row['terminal_entry'],anchor),mapping(direct(row),row['terminal_entry'],anchor))
                roundtrip(row,row['start'],anchor);roundtrip(row,row['terminal_entry'],anchor)

    def test_graph_and_uncorrected_failures(self):
        for row,t in zip(self.public,self.truth):
            self.assertEqual(label(row),1);self.assertEqual(label(direct(row)),1)
            p=executor().execute(row,lambda current:t['initial_target'] if current==row['start'] else 12)
            self.assertTrue(p['valid']);self.assertTrue(certificate(row,p));self.assertEqual(len(p['steps']),2)
            bad=executor().execute(direct(row),lambda _:t['initial_target'])
            self.assertFalse(bad['valid']);self.assertEqual(bad['reason'],'wrong_subject_or_cycle')

    def test_primary_unit_and_mixed_menu(self):
        from collections import Counter
        self.assertEqual(len(self.families),60);self.assertEqual(len(self.public),60)
        for row in self.public:self.assertEqual(Counter(row['public_statement_forms']),dict.fromkeys(FORMS,4))

    def test_neural_worker_firewall(self):
        for name in ('infer.py','engine.py','features.py','surfaces.py'):
            tree=ast.parse((HERE/name).read_text())
            imports=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(imports)&{'population','score','precontact','verify','catalog'})
            strings=[n.value for n in ast.walk(tree) if isinstance(n,ast.Constant) and isinstance(n.value,str)]
            self.assertFalse(any('EVAL-ORACLE' in s for s in strings))

if __name__=='__main__':unittest.main()
