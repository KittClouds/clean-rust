"""Create-only producer identity; no release or protected-data authority."""
import argparse,shutil
from common import *

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    assert read(PACKAGE/'development-replay-v01/RECEIPT.json')['status']=='PASS'
    assert read(PACKAGE/'preflight-checks-v05/TESTS.json')['status']=='PASS'
    source=root/'source';source.mkdir();members={}
    for p in sorted(SOURCE.iterdir()):
        if p.suffix not in ('.py','.md'):continue
        shutil.copyfile(p,source/p.name)
        members[str(p)]=dict(bytes=p.stat().st_size,sha256=sha(p),frozen_copy=str(source/p.name))
    selected=[]
    for seed in (101,211):
        for arm in ('A1','A2','LEXICAL'):
            name=f'{arm}-seed-{seed}';d=PACKAGE/'matched-cpu-v01'/name
            weights=[d/'HEAD.pt']+([d/'ADAPTER.pt'] if arm=='A2' else [])
            for p in weights:members[str(p)]=dict(bytes=p.stat().st_size,sha256=sha(p))
            selected.append(dict(name=name,arm=arm,seed=seed,checkpoint=str(d),receipt_sha256=sha(d/'RECEIPT.json')))
    for p in MODEL.iterdir():
        if p.is_file():members[str(p)]=dict(bytes=p.stat().st_size,sha256=sha(p))
    members[str(ENGINE)]=dict(bytes=ENGINE.stat().st_size,sha256=sha(ENGINE))
    evidence={}
    for name,file in [('development-v02','MANIFEST.json'),('matched-cpu-v01','PROSPECTIVE-PROTOCOL.json'),
            ('matched-cpu-v01','RECEIPT.json'),('development-evaluation-v01','SUMMARY.json'),
            ('controls-evaluation-v01','SUMMARY.json'),('development-replay-v01','RECEIPT.json'),
            ('predicted-coupling-v02','SUMMARY.json'),('typed-regression-v01','REGRESSION.json'),
            ('development-report-v01','REPORT.json')]:
        p=PACKAGE/name/file;evidence[str(p)]=sha(p)
    write(root/'FREEZE.json',dict(schema='SSA_01_PRODUCER_FREEZE_V01',status='PRODUCER_FROZEN_PENDING_CHIEF_RELEASE',
        members=members,evidence_sha256=evidence,named_learned_arms=selected,
        legacy_arms=['B0','B1'],legacy_source_package=str(V09),legacy_input_not_matched=True,
        selection='A2 research candidate; fixed seed101 serving example; both seeds always reported',
        no_operational_promotion=True,independent_inputs_exposed=False,execution_authorized=False,
        run_cap='One original ordered input-only prediction pass per eight named routes',
        score_cap='One fixed original score after all route output commitments and Chief reference release',
        replay_cap='At most one global fresh-process byte-integrity replay, only with Chief scoped authorization',
        runtime=dict(python=str(PYTHON),torch='2.11.0+cu128',transformers='5.17.0',device='cpu',threads=4,dtype='fp32',attention='eager'),
        training_dose='Fixed16epochs/batch1/seeds101,211; no more fitting or target repair',
        source_evolution='Development helpers/scorer hardened during fitting; head/data unchanged except ambiguous-alias handling (training aliases empty); six final-source replay outputs match original bytes',
        independent_agent_authored_not_human=True))
    print('PRODUCER_FREEZE_READY',str(root/'FREEZE.json'),sha(root/'FREEZE.json'),flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');run(p.parse_args().destination)
