import unittest
from pooling import role_spans
from head import Head

class RolePoolingTests(unittest.TestCase):
    def check(self,q,subject,obj,kind):
        r=role_spans(q)
        self.assertEqual(q[slice(*r['subject'])],subject)
        self.assertEqual(q[slice(*r['object'])],obj)
        self.assertEqual(r['object_kind'],kind)
    def test_possession_negation(self):self.check('Does Kaia not hold Noel?','Kaia','Noel','entity')
    def test_location(self):self.check('Is Mira at Noel?','Mira','Noel','entity')
    def test_paraphrase(self):self.check('Is the claim that Kaia holds Noel false?','Kaia','Noel','entity')
    def test_unary_state_value(self):self.check('Is Mira not inactive?','Mira','inactive','value')
    def test_same_name_different_occurrences(self):
        q='Does Mira hold Mira?';r=role_spans(q)
        self.assertNotEqual(r['subject'],r['object'])
    def test_reject_unsupported(self):
        with self.assertRaises(ValueError):role_spans('Who is there?')
    def test_parameter_budget(self):self.assertEqual(sum(p.numel() for p in Head().parameters()),147715)

if __name__=='__main__':unittest.main()
