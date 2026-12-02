"""Post-freeze verification and packaging only; no production tuning."""
import copy
import datetime
import shutil
from common import *
from engine_io import extend,run
from wrapper import integrate
from test_semantics import fixture
from schema import declare

def frozen():
    freeze=read(PACKAGE/'SELECTED-BUILD.json')
    for n,digest in freeze['sources'].items():assert sha(SOURCE/n)==digest,n
    assert sha(EXTENSION)==freeze['extension_sha256'];return freeze

def checks():
    frozen();root=PACKAGE/'closeout-checks-v02';root.mkdir()
    for left,right in (('audit-frozen-v01','audit-replay-v01'),('prose-audit-frozen-v01','prose-audit-replay-v01')):
        for name in ('RESULTS.jsonl','SCORES.jsonl','METRICS.json'):
            assert sha(PACKAGE/left/name)==sha(PACKAGE/right/name),(left,right,name)
    # A large, fully known public fixture exceeds reachable-state search, not
    # completion enumeration. It must not poison adjacent requests or emit ACT.
    world=copy.deepcopy(fixture('planning')['world']);world['domains'][0]=list(range(256))
    actions=[]
    for i in range(256):actions.append(dict(id='edge-'+str(i),type='MOVE',preconditions=[[0,'eq',i]],permission=[],effects=[[0,(i+1)%256]],environment_cost=1,policy_cost=0,binding=None))
    for i,kind in enumerate(('TAKE_KEY','OPEN','TAKE_PARCEL','DELIVER','REQUEST_PERMIT'),1):
        actions.append(dict(id='set-'+str(i),type=kind,preconditions=[],permission=[],effects=[[i,1]],environment_cost=1,policy_cost=0,binding=None))
    world['actions']=actions;frame=copy.deepcopy(world);frame.update(observation={str(i):0 for i in range(6)},complete_slots=[str(i) for i in range(6)],goal=[[0,'eq',255]],offered_actions=['edge-0'])
    names=dict(agent='Mira',key='K',door='D',parcel='P',locations={i:'room'+str(i) for i in range(256)})
    schema=declare(frame,names,['action'+str(i) for i in range(len(actions))])
    capped=dict(schema=schema,text='Mira is in room0. Mira has no key. The passage is not open. Mira is not holding the parcel. The parcel has not been delivered. Mira has no approval to move. Our goal: Mira is in room255. Possible actions: action0.')
    normal=dict(schema=fixture('planning'),text='Mira is now at storage. The passage is unobstructed. Permission to move is granted to Mira. Our goal: Mira is now at workshop. Possible actions: birch, amber.')
    clarification=copy.deepcopy(normal);clarification['text']=clarification['text'].replace('The passage is unobstructed','We do not know whether the passage is open')
    denied=dict(schema=fixture(),text="Mira is logged in, but she hasn't granted consent, and the account meets the refund requirements. Mira has not received the refund. Mira's identity check passed. Our goal: Mira has received the refund. Possible actions: amber, birch.")
    envs=[normal,capped,clarification,denied];work=root/'integration';work.mkdir();rs=integrate(envs,work)
    assert rs[0]['decision_result']['decision']['mode']=='ACT'
    assert rs[1]['compiler']['execution_status']=='RESOURCE_LIMITED' and rs[1]['decision_result'] is None
    assert rs[2]['compiler']['execution_status']=='NEEDS_WORLD_CLARIFICATION' and rs[2]['decision_result'] is None
    assert rs[3]['decision_result']['decision']['mode']=='ABSTAIN'
    jsonl(root/'INPUTS.jsonl',envs);jsonl(root/'RESULTS.jsonl',rs)
    # Per-row native invalidity, incompatible completion constraints and caps.
    good=rs[0]['compiler']['typed_frame'];invalid=copy.deepcopy(good);invalid['observation']['0']=255
    coupled=dict(lane='policy_tools',slots=['authenticated','consent'],domains=[[0,1],[0,1]],observation={},complete_slots=[],validity='distinct',
        goal=[[1,'eq',1]],offered_actions=['wait'],actions=[dict(id='wait',type='WAIT',preconditions=[],permission=[],effects=[],environment_cost=1,policy_cost=0,binding=None)])
    mroot=root/'native-row-isolation';mroot.mkdir();native=extend([invalid,good,coupled,frame],mroot)
    assert [r['status'] for r in native]==['INVALID_TYPED_WORLD','EXECUTED','EXECUTED','RESOURCE_LIMITED']
    assert native[2]['completion_count']==2
    examples=root/'examples';examples.mkdir()
    for name,e in (('planning-robust-ACT',normal),('planning-world-clarification',clarification),('policy-denied',denied)):write(examples/(name+'.json'),e)
    write(root/'CHECKS.json',dict(status='PASS',fresh_audit_replay_cases=160,byte_exact_fields=['RESULTS','SCORES','METRICS'],
        reachable_state_resource_boundary=True,adjacent_request_isolation=True,explicit_world_clarification=True,
        coupled_completions=2,native_invalid_row=True,example_cases=3,source_frozen=True))
    print(read(root/'CHECKS.json'),flush=True)

def summary():
    root=PACKAGE;allmetrics=[read(root/p/'METRICS.json') for p in ('development-final-v02','selection-final-v02','audit-frozen-v01')]
    totals={k:sum(m['totals'].get(k,0) for m in allmetrics) for k in allmetrics[0]['totals']}
    blocked=read(root/'historical-final-v01/REGRESSION.json');prose=read(root/'prose-audit-frozen-v01/METRICS.json');perf=read(root/'performance-final-v01/PERFORMANCE.json')
    failures=[r for r in lines(root/'prose-audit-frozen-v01/SCORES.jsonl') if r['valid'] and not r['operational_correct'] or not r['valid'] and not r['boundary_correct']]
    failure_path=root/'REMAINING-LIMITATIONS.jsonl'
    if failure_path.exists():assert list(lines(failure_path))==failures
    else:jsonl(failure_path,failures)
    result=dict(disposition='SEALED_STRONGEST_SAFE_SUBSET_NOT_BROAD_NATURAL_LANGUAGE_QUALIFICATION',
        typed=read(root/'typed-final-v01/REGRESSION.json'),historical=blocked,compositional_corpus=totals,
        frozen_family_audit=allmetrics[2],hand_written_prose_audit=prose,performance=perf,tests=dict(python=35,rust=8,historical_python=24,historical_challenges=26,malformed=5),
        authorship=dict(human=0,agent=640,correlated_notebook=600,hand_written_prose=40),
        independent_authored_80_percent_target='UNMEASURED_NO_INDEPENDENT_AUTHORS',prose_80_percent_target='MISSED_13_OF_24_54.17_PERCENT',
        hidden_truth_or_protected_evaluation_contact=False,backbone_or_training_contact=False,source_freeze_preserved=True,
        checks=read(root/'closeout-checks-v02/CHECKS.json'))
    path=root/'RELEASE-RESULTS.json'
    if path.exists():assert read(path)==result
    else:write(path,result)

def seal():
    frozen();summary();preservation=verify_seals();write(PACKAGE/'PRESERVATION-FINAL.json',preservation)
    snapshot=PACKAGE/'source';snapshot.mkdir()
    for p in SOURCE.rglob('*'):
        if p.is_file() and p.suffix in ('.py','.rs','.toml','.lock','.md','.json'):
            dst=snapshot/p.relative_to(SOURCE);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,dst)
    members=[dict(path=str(p.relative_to(PACKAGE)).replace('\\','/'),bytes=p.stat().st_size,sha256=sha(p)) for p in sorted(PACKAGE.rglob('*')) if p.is_file() and p.name!='SEALED.json']
    write(PACKAGE/'SEALED.json',dict(identity=PACKAGE.name,status='SEALED_STRONGEST_SAFE_SUBSET',sealed_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
        root_sha256=hashed(members),members=members,selected_build_sha256=sha(PACKAGE/'SELECTED-BUILD.json'),
        engine_sha256=sha(ENGINE),extension_sha256=sha(EXTENSION),ancestor_seals=preservation,
        packaging_code_scope='closeout.py and documents added after selection; production and qualified evaluator source hashes unchanged'))
    # Independent byte verification after manifest publication.
    seal=read(PACKAGE/'SEALED.json');assert hashed(seal['members'])==seal['root_sha256']
    for item in seal['members']:
        p=PACKAGE/item['path'];assert p.stat().st_size==item['bytes'] and sha(p)==item['sha256']
    print(dict(status=seal['status'],members=len(members),root_sha256=seal['root_sha256']),flush=True)

if __name__=='__main__':
    if sys.argv[1]=='checks':checks()
    elif sys.argv[1]=='summary':summary()
    else:seal()
