import copy,unittest
import json
from common import unique_object
from semantic import *

def fixture(text='Nia owns the key.'):
    return dict(id='hand:1',text=text,source_status='SOURCE_SELECTED',entities=[
        dict(id='p7',type='agent',name='Nia'),dict(id='p2',type='agent',name='Devon'),
        dict(id='k8',type='key',name='the key')])

class GraphTests(unittest.TestCase):
    def test_ownership_is_retained(self):
        r=fixture();g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[0,len(r['text'])])])
        self.assertEqual(g['claims'][0]['relation'],'OWNS');self.assertFalse(g['authority']['execution_authorized'])
    def test_unknown_is_not_false(self):
        r=fixture('Nia consent is unknown.')
        g=graph(r,[claim('CONSENT',dict(agent='p7'),[0,len(r['text'])],polarity='UNSPECIFIED',knowledge='EXPLICIT_UNKNOWN')])
        self.assertIsNone(g['claims'][0]['value']);self.assertEqual(evidence_states(g),{})
        c=claim('CONSENT',dict(agent='p7'),[0,len(r['text'])],knowledge='EXPLICIT_UNKNOWN')
        with self.assertRaises(InvalidGraph):graph(r,[c])
    def test_not_stated_and_absent_are_different(self):
        r=fixture('Consent is not stated for Nia.')
        a=graph(r,[]);b=graph(r,[claim('CONSENT',dict(agent='p7'),[0,len(r['text'])],polarity='UNSPECIFIED',knowledge='NOT_STATED')])
        self.assertNotEqual(a['claims'],b['claims'])
    def test_report_does_not_become_current(self):
        r=fixture('Someone reports Nia owns the key.')
        g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[0,len(r['text'])],scope='REPORTED')])
        self.assertEqual(g['edges'][0]['type'],'REPORTS');self.assertEqual(evidence_states(g),{})
    def test_goal_does_not_become_current(self):
        r=fixture('The goal is that Nia holds the key.')
        g=graph(r,[claim('HOLDS',dict(agent='p7',object='k8'),[0,len(r['text'])],speech='GOAL')])
        self.assertTrue(any(e['type']=='REQUIRES' for e in g['edges']));self.assertEqual(evidence_states(g),{})
    def test_reversal_changes_identity_not_entity_order(self):
        r=fixture('Devon holds the key.');a=graph(r,[claim('HOLDS',dict(agent='p2',object='k8'),[0,len(r['text'])])])
        b=graph(r,[claim('HOLDS',dict(agent='p7',object='k8'),[0,len(r['text'])])]);self.assertNotEqual(meaning(a['claims'][0]),meaning(b['claims'][0]))
        x=copy.deepcopy(r);x['entities'].reverse();c=graph(x,[claim('HOLDS',dict(agent='p2',object='k8'),[0,len(r['text'])])])
        self.assertEqual(meaning(a['claims'][0]),meaning(c['claims'][0]))
    def test_invalid_reference(self):
        r=fixture()
        with self.assertRaises(InvalidGraph):graph(r,[claim('OWNS',dict(agent='missing',object='k8'),[0,len(r['text'])])])
    def test_wrong_type(self):
        r=fixture()
        with self.assertRaises(InvalidGraph):graph(r,[claim('OWNS',dict(agent='k8',object='p7'),[0,len(r['text'])])])
    def test_literal_preserved(self):
        r=fixture();a=claim('PERMITTED',dict(agent='p7'),[0,len(r['text'])],value='refund')
        g=graph(r,[a]);self.assertEqual(g['claims'][0]['value'],'refund')
    def test_unicode_offsets(self):
        r=fixture('Zoë owns the key.');r['entities'][0]['name']='Zoë';r['source_span']=[100,117]
        g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[100,117])]);self.assertEqual(g['auxiliary_nodes'][0]['quote'],r['text'])
        with self.assertRaises(InvalidGraph):graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[100,118])])
    def test_conflict_retained(self):
        r=fixture('Nia consented. Nia did not consent.')
        g=graph(r,[claim('CONSENT',dict(agent='p7'),[0,14]),claim('CONSENT',dict(agent='p7'),[15,len(r['text'])],polarity='NEGATIVE')])
        self.assertEqual(len(g['claims']),2);self.assertEqual(list(evidence_states(g).values()),['CONFLICTED'])
    def test_no_labels_in_model_view(self):
        r=fixture();r['operational_context']={'primary_agent':'p7','actions':['secret-target-candidate']};r['family']='target-looking-id'
        self.assertEqual(set(input_view(r)),{'text','entities'})
        r['expected']=True
        with self.assertRaises(InvalidGraph):validate_input(r)
    def test_scope_label_not_supplied(self):
        r=fixture();r['source_status']='REPORTED'
        with self.assertRaises(InvalidGraph):validate_input(r)
    def test_no_confidence_authority(self):
        r=fixture();g=graph(r,[]);g['authority']['execution_authorized']=True
        with self.assertRaises(InvalidGraph):validate_graph(r,g)
    def test_missing_edge_is_not_graph_exact(self):
        r=fixture();g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[0,len(r['text'])])]);g['edges'].pop()
        with self.assertRaises(InvalidGraph):validate_graph(r,g)
    def test_wrong_evidence_quote(self):
        r=fixture();g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[0,len(r['text'])])]);g['auxiliary_nodes'][0]['quote']='invented'
        with self.assertRaises(InvalidGraph):validate_graph(r,g)
    def test_unparsed_constituent_is_not_silently_discarded(self):
        r=fixture('Nia owns the key and Devon has something unresolved.')
        g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[0,16])])
        self.assertEqual(g['acquisition_status'],'UNRESOLVED')
        self.assertTrue(any(c['reason']=='NOT_ACQUIRED' for c in g['constituents']))
        g['constituents']=[c for c in g['constituents'] if c['status']=='ACCOUNTED']
        with self.assertRaises(InvalidGraph):validate_graph(r,g)
    def test_explicit_unresolved_reason(self):
        r=fixture('Nia owns the key. Devon has...')
        g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[0,17])],
            unresolved=[dict(span=[18,len(r['text'])],reason='INCOMPLETE_ASSERTION')])
        self.assertEqual(g['constituents'][-1]['reason'],'INCOMPLETE_ASSERTION')
    def test_past_present_not_false_conflict(self):
        r=fixture('Nia once consented but does not consent now.')
        g=graph(r,[claim('CONSENT',dict(agent='p7'),[0,18],time='PAST'),
            claim('CONSENT',dict(agent='p7'),[23,len(r['text'])],polarity='NEGATIVE')])
        self.assertNotIn('CONFLICTED',evidence_states(g).values())
    def test_boolean_payload_cannot_hide_conflict(self):
        r=fixture('Nia consented.')
        with self.assertRaises(InvalidGraph):graph(r,[claim('CONSENT',dict(agent='p7'),[0,len(r['text'])],value=True)])
    def test_relation_specific_object_type(self):
        r=fixture('Nia opened the key.')
        with self.assertRaises(InvalidGraph):graph(r,[claim('OPEN',dict(object='k8'),[0,len(r['text'])])])
    def test_source_cannot_smuggle_authority(self):
        r=fixture();g=graph(r,[claim('OWNS',dict(agent='p7',object='k8'),[0,len(r['text'])])])
        g['sources'][0]['trusted']=True
        with self.assertRaises(InvalidGraph):validate_graph(r,g)
    def test_unknown_permission_preserves_topic_not_truth(self):
        r=fixture('It is unknown whether Nia is permitted to move.')
        g=graph(r,[claim('PERMITTED',dict(agent='p7'),[0,len(r['text'])],value='movement',knowledge='EXPLICIT_UNKNOWN',polarity='UNSPECIFIED')])
        self.assertEqual(g['claims'][0]['value'],'movement');self.assertEqual(evidence_states(g),{})
    def test_known_unspecified_cannot_be_refuted(self):
        r=fixture('Nia consented.')
        with self.assertRaises(InvalidGraph):graph(r,[claim('CONSENT',dict(agent='p7'),[0,len(r['text'])],polarity='UNSPECIFIED')])
    def test_duplicate_json_cannot_hide_privileged_field(self):
        with self.assertRaises(ValueError):json.loads('{"text":"first","text":"second"}',object_pairs_hook=unique_object)

if __name__=='__main__':unittest.main()
