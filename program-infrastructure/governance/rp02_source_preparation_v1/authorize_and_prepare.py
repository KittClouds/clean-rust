"""Chief source-only grant and invocation through the existing local gateway."""
from __future__ import annotations
import hashlib,json,os,shutil,subprocess,sys
from datetime import datetime,timedelta,timezone
from pathlib import Path

REPO=Path(r'C:\code land\clean-rust')
INFRA=REPO/'program-infrastructure'; GOV=INFRA/'governance'
HERE=Path(__file__).resolve().parent
OUT=GOV/'inbox/20261104/rp02-v2-source-preparation-v1'
DEST=INFRA/'kammi-ledger-rs/engineering/rp02-principal-boundary-synth-20261103'
COMMIT='5954cb8604af44b94ac88e2e59035679e22ee4b4'
PREFIX='chief-rp02-v2-source-20261104-v1'
RUN='chief.rp02.v2.source-preparation.v1'
STAGE='RP02_V2_TRACKED_SOURCE_PREPARATION_V1'
ACTOR='chief-rp02-engineering-v1'
RESOURCE='cpu.library.local.rp02-source-preparation.v1'
TOKEN=Path.home()/'.codex/rp02-chief-control-20261020-v1/engineering.actor.secret'
PY=INFRA/'kammi-ledger/.venv/Scripts/python.exe'
sys.path.insert(0,str(INFRA/'kammi-ledger'))
from ledgerd.client import KammiClient
from ledgerd.identity import canonical,raw_id

def save(name,value):
    with (OUT/name).open('xb') as stream:stream.write(canonical(value))

def identity(path):
    path=path.resolve(strict=True); data=path.read_bytes()
    return {'path':str(path),'bytes':len(data),'sha256':raw_id(data)}

def main():
    if OUT.exists() or DEST.exists():raise RuntimeError('create-only slot exists')
    admin=KammiClient('http://127.0.0.1:8765',
        (INFRA/'kammi-ledger/.kammi-dev/operational/admin.secret').read_text().strip())
    status=admin.status()
    if status['flight_gate']!='OPEN' or status['acceptance_identity']!='sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7':
        raise RuntimeError('live acceptance mismatch')
    token=TOKEN.read_text().strip(); actor=KammiClient(admin.base_url,token)
    git=str(Path(shutil.which('git')).resolve(strict=True))
    base='program-infrastructure/kammi-ledger-rs/'
    tree=subprocess.check_output([git,'-C',str(REPO),'ls-tree','-r',COMMIT,'--',
        base+'Cargo.toml',base+'Cargo.lock',base+'crates'],text=True).splitlines()
    names=[]
    for entry in tree:
        metadata,name=entry.split('\t',1)
        if metadata.split()[:2]!=['100644','blob'] or not name.startswith(base):
            raise RuntimeError('unexpected baseline entry')
        names.append(name)
    if len(names)!=110:raise RuntimeError('baseline membership changed')
    files=[]
    for name in names:
        raw=subprocess.check_output([git,'-C',str(REPO),'cat-file','blob',COMMIT+':'+name])
        files.append({'git_path':name,'relative':'library/'+name[len(base):],
                      'bytes':len(raw),'sha256':raw_id(raw)})
    plan={'schema':'RP02_EXACT_SOURCE_PREPARATION_PLAN_V1','commit':COMMIT,
        'repository':str(REPO),'git':git,'output_root':str(DEST),'files':files,
        'source_only':True,'historical_access':False,'compilation':False,
        'test_execution':False,'provisioning':False}
    OUT.mkdir(parents=True,exist_ok=False)
    save('PLAN.json',plan);save('LIVE-ACCEPTANCE.json',status)
    docs=[GOV/'rp02-principal-boundary-contract-v2-20261103.md',
          GOV/'rp02-principal-boundary-build-scope-20261103.md',
          GOV/'rp02-principal-boundary-build-controls-20261103.md']
    expected_docs=['4859b45568dc9eb373d3297e33ff1553d2062b90411cfddd32d80b2b6e932b3e',
        '038b5432590d71d6b88830ec2807b89c6fbdea8f72f973a227908206be39f374',
        'ab01e78391111cd768343c55577064023926a5c991377613e38330768b96d8ae']
    if [identity(p)['sha256'] for p in docs]!=['sha256:'+h for h in expected_docs]:
        raise RuntimeError('accepted control document changed')
    scope={'schema':'RP02_CHIEF_SOURCE_PREPARATION_SCOPE_V1','stage_id':STAGE,
        'run_id':RUN,'actor_id':ACTOR,'plan_sha256':raw_id(canonical(plan)),
        'documents':[identity(p) for p in docs],
        'authority':'Program owner accepted source and build scope and instructed Chief to authorize source preparation separately',
        'trusted_control_plane_only':True,'historical_access':False,'compilation':False,
        'provisioning':False,'dependency_staging':False,'test_execution':False}
    save('CHIEF-EXACT-SCOPE.json',scope)
    command=[str(PY),'-B',str(HERE/'source_worker.py'),str(OUT/'PLAN.json'),raw_id(canonical(plan))]
    spec={'schema':'KAMMI_LOCAL_EXECUTION_V1','run_id':RUN,'stage_id':STAGE,'actor_id':ACTOR,
        'command':command,'cwd':str(REPO),'output_root':str(DEST),
        'expected_outputs':[row['relative'] for row in files]+['SOURCE-RECEIPT.json'],
        'max_output_bytes':16*1024*1024,'timeout_seconds':180,'poll_seconds':2,
        'source_files':[identity(p) for p in [HERE/'source_worker.py',Path(__file__),OUT/'PLAN.json',Path(git),PY,*docs]]}
    save('EXECUTION-SPEC.json',spec)
    admin.create_run(RUN,'program-infrastructure','chief-kammi',PREFIX+':run')
    admin.call('POST','/v1/resources',{'resource_id':RESOURCE,'kind':'CPU_POOL','host':'local',
        'constraints':{'role':'trusted-source-materialization','compilation':'forbidden',
            'historical_access':'forbidden','max_concurrent_leases':'1'},'request_id':PREFIX+':resource'})
    policy={'schema':'KAMMI_POLICY_V1','stage_id':STAGE,'version':'v1',
        'requires':{'scientific_spec':'SEALED','execution_spec':'SEALED','predecessor_seal':'VERIFIED','actor':'AUTHORIZED'},
        'forbids':{'truth_label_contact':True,'eval_panel_opened':True}}
    ph=admin.call('POST','/v1/policies',{'policy':policy,'request_id':PREFIX+':policy'})['policy_hash']
    expiry=(datetime.now(timezone.utc)+timedelta(hours=1)).isoformat(); grants={}
    for action in ('bind_spec','authorize_stage','acquire_lease','execute_local'):
        grants[action]=admin.call('POST','/v1/grants',{'grant_id':PREFIX+'-'+action,'actor_id':ACTOR,
            'action':action,'run_id':RUN,'stage_id':STAGE,'policy_hash':ph,'expires_utc':expiry,
            'request_id':PREFIX+':grant:'+action})
    records={}
    for name in ('CHIEF-EXACT-SCOPE','EXECUTION-SPEC'):
        records[name]=admin.register_file(OUT/(name+'.json'),'rp02-source-preparation','chief-kammi',PREFIX+':artifact:'+name)['artifact_id']
    seal=admin.create_seal(list(records.values()),[],'chief-kammi',PREFIX+':seal')
    for kind,name in [('SCIENTIFIC','CHIEF-EXACT-SCOPE'),('EXECUTION','EXECUTION-SPEC')]:
        actor.call('POST','/v1/specs/bind',{'run_id':RUN,'stage_id':STAGE,'spec_kind':kind,
            'artifact_id':records[name],'seal_root':seal['root'],'actor_id':ACTOR,'request_id':PREFIX+':bind:'+kind})
    actor.call('POST',f"/v1/seals/{seal['root']}/verify-for-run",{'run_id':RUN,'stage_id':STAGE,
        'actor_id':ACTOR,'request_id':PREFIX+':verify'})
    auth=actor.authorization_request({'run_id':RUN,'stage_id':STAGE,'actor_id':ACTOR,
        'expires_utc':expiry,'request_id':PREFIX+':authorize'})
    save('AUTHORIZATION.json',{'grants':grants,'authorization':auth,'spec_seal':seal})
    if auth['receipt']['decision']!='AUTHORIZED':raise RuntimeError('source authorization refused')
    lease=actor.acquire_lease({'resource_id':RESOURCE,'run_id':RUN,'stage_id':STAGE,'actor_id':ACTOR,
        'purpose':'exact_tracked_source_preparation','ttl_seconds':300,'request_id':PREFIX+':lease'})
    save('LEASE.json',lease)
    if lease['receipt']['decision']!='GRANTED':raise RuntimeError('source lease refused')
    lr=lease['receipt']
    request={'actor_id':ACTOR,'run_id':RUN,'stage_id':STAGE,'authorization_id':auth['event_id'],
        'resource_id':RESOURCE,'lease_id':lr['lease_id'],'fencing_token':lr['fencing_token'],
        'attempt_id':'rp02.v2.source-preparation.v1','request_id':PREFIX+':execute'}
    save('WORKER-REQUEST.json',request)
    env=dict(os.environ);env.update(KAMMI_URL=admin.base_url,KAMMI_ACTOR_TOKEN_FILE=str(TOKEN),PYTHONDONTWRITEBYTECODE='1')
    with (OUT/'supervisor.stdout').open('xb') as out,(OUT/'supervisor.stderr').open('xb') as err:
        completed=subprocess.run([str(PY),'-B','-m','ledgerd.local_client','--request',str(OUT/'WORKER-REQUEST.json'),
            '--receipt-root',str(OUT/'worker-receipts')],cwd=INFRA/'kammi-ledger',env=env,
            stdin=subprocess.DEVNULL,stdout=out,stderr=err,timeout=240,creationflags=subprocess.CREATE_NO_WINDOW)
    save('CONTROLLER-RESULT.json',{'exit_code':completed.returncode,'authorization_id':auth['event_id'],
        'phase':'source_preparation','compilation':False})
    print(json.dumps({'exit_code':completed.returncode,'authorization_id':auth['event_id'],'receipt_root':str(OUT)}))
    if completed.returncode:raise RuntimeError('source preparation failed; preserved receipts')

if __name__=='__main__':main()
