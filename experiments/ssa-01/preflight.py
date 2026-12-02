"""Receipt-only tests/hand examples; separate from any model or held evaluation."""
import argparse,subprocess,time
from common import *
from semantic import graph,claim
from projection import obligations

def checks(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    start=time.perf_counter()
    run=subprocess.run([str(PYTHON),'-B','-m','unittest','-v','test_semantic','test_projection','test_score','test_structured','test_coupling'],
        cwd=SOURCE,capture_output=True,text=True)
    write(root/'TESTS.json',dict(status='PASS' if run.returncode==0 else 'FAIL',returncode=run.returncode,
        stdout=run.stdout,stderr=run.stderr,seconds=time.perf_counter()-start,model_contact=False,
        source_sha256={p.name:sha(p) for p in SOURCE.glob('*.py')}))
    assert run.returncode==0,run.stderr
    text='Nia is verified. Whether Nia consented is unknown. Devon holds the key. Nia owns the key.'
    row=dict(id='ssa-hand-four-claims',text=text,source_status='SOURCE_SELECTED',entities=[
        dict(id='person9',name='Nia',type='agent'),dict(id='person3',name='Devon',type='agent'),
        dict(id='object8',name='the key',type='key')])
    phrases=['Nia is verified.','Whether Nia consented is unknown.','Devon holds the key.','Nia owns the key.']
    spans=[[text.index(t),text.index(t)+len(t)] for t in phrases]
    cs=[claim('IDENTITY_VERIFIED',dict(agent='person9'),spans[0]),
        claim('CONSENT',dict(agent='person9'),spans[1],polarity='UNSPECIFIED',knowledge='EXPLICIT_UNKNOWN'),
        claim('HOLDS',dict(agent='person3',object='object8'),spans[2]),
        claim('OWNS',dict(agent='person9',object='object8'),spans[3])]
    write(root/'FOUR-CLAIMS-INPUT.json',row);write(root/'FOUR-CLAIMS-GRAPH.json',graph(row,cs))
    from test_projection import fixture
    r=fixture('Nia is authenticated and verified; Nia consented.')
    r['operational_context']['background_observation']={'0':1,'2':1}
    variants=[('negative',claim('CONSENT',dict(agent='b'),[0,len(r['text'])],polarity='NEGATIVE')),
        ('unknown',claim('CONSENT',dict(agent='b'),[0,len(r['text'])],polarity='UNSPECIFIED',knowledge='EXPLICIT_UNKNOWN')),
        ('positive',claim('CONSENT',dict(agent='b'),[0,len(r['text'])]))]
    write(root/'SYNTHETIC-REQUIREMENT-CONTROL.json',dict(public_unit_fixture_not_BANK_qualification=True,
        authority=False,variants={name:obligations(r,graph(r,[c])) for name,c in variants}))
    print('PREFLIGHT_TESTS_AND_HAND_GRAPH_PASS',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');a=p.parse_args();checks(a.destination)
