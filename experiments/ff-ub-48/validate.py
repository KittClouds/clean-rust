"""Read-only final independent inventory and outcome consistency audit."""
from collections import Counter
import numpy as np
from common import *

def main():
    manifest=read(OUT/'RUN-MANIFEST.json');expected=manifest['files']
    actual={str(p.relative_to(OUT)).replace('\\','/') for p in OUT.rglob('*') if p.is_file()}
    assert actual==set(expected)|{'RUN-MANIFEST.json','RELEASE-IDENTITY.json'}
    for name,h in expected.items():assert sha(OUT/name)==h,name
    assert read(OUT/'RELEASE-IDENTITY.json')['run_manifest_sha256']==sha(OUT/'RUN-MANIFEST.json')
    check_freeze();assert read(OUT/'REPLAY.json')['status']=='PASS'
    m=read(OUT/'METRICS.json');details=list(rows(OUT/'LOCAL-DECISION-LEDGER.jsonl'));families=list(rows(OUT/'FAMILY-SUCCESS.jsonl'))
    assert len(details)==4800 and len(families)==300
    truth={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')}
    for r in rows(OUT/'REQUESTS.jsonl'):
        assert r['choice']==int(np.argmax(r['scores']))
        if r['domain']=='FRESH' and r['initial']:
            target=truth[r['case_id']]['local_target']
            d=next(x for x in details if (x['arm'],x['case_id'],x['condition'])==(r['arm'],r['case_id'],r['condition']))
            assert d['correct']==(r['choice']==target)
            assert d['signed_margin']==r['scores'][target]-max(v for j,v in enumerate(r['scores']) if j!=target)
    for arm in MODELS:
        for group in GROUPS:
            for condition in CONDITIONS:
                key=arm+'|'+group+'|'+condition
                fs=[f for f in families if f['group']==group]
                assert len(fs)==60 and sum(f['success'][arm+'|'+condition] for f in fs)==m['matrix'][key]['both_correct']
    import torch
    saved=torch.load(OUT/'CONTROL-head.pt',map_location='cpu',weights_only=True)['state']
    old=torch.load(UB40/'TEACHING-head.pt',map_location='cpu',weights_only=True)['state']
    assert all(torch.equal(saved[k],old[k]) for k in old)
    assert sha(OUT/'SELECTOR-SCALER.npz')==sha(UB28/'SELECTOR-SCALER.npz')
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    text=(OUT/'REPORT.md').read_text(encoding='utf-8');width=None
    for line in text.splitlines():
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width
        else:width=None
    print('FF48_INDEPENDENT_VALIDATION_PASS',len(expected),'files',sha(OUT/'RUN-MANIFEST.json'),m['disposition'],flush=True)

if __name__=='__main__':main()
