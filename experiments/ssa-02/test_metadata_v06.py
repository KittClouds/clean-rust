import json
import unittest
from train_v06 import json_safe


class LoaderReceiptTests(unittest.TestCase):
    def test_loader_sets_and_nested_metadata_are_serializable(self):
        raw=dict(missing_keys=set(),unexpected_keys=[],mismatched_keys=[],other={'b','a'},nested=[{'names':frozenset({'z','x'})}])
        result=json_safe(raw)
        self.assertEqual(result['missing_keys'],[])
        self.assertEqual(result['other'],['a','b'])
        self.assertEqual(json.loads(json.dumps(result)),result)
        self.assertIsInstance(raw['missing_keys'],set)


if __name__=='__main__': unittest.main()
