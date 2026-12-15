"""Independent read-only inventory, operational argmax and family count audit."""
import numpy as np
from common import *

def main():
    manifest=read(OUT/'RUN-MANIFEST.json');files=manifest['files']
    actual={str(p.relative_to(OUT)).replace('\\','/') for p in OUT.rglob('*') if p.is_file()}
    assert actual==set(files)|{'RUN-MANIFEST.json','RELEASE-IDENTITY.json'}
    for name,h in files.items():assert sha(OUT/name)==h,name
    assert read(OUT/'RELEASE-IDENTITY.json')['run_manifest_sha256']==sha(OUT/'RUN-MANIFEST.json')
    check_freeze();assert read(OUT/'REPLAY.json')['status']=='PASS'
    assert sha(OUT/'MOVING-head.pt')==sha(UB49/'MOVING-head.pt')
    assert sha(OUT/'SELECTOR-SCALER.npz')==sha(UB28/'SELECTOR-SCALER.npz')
    for n,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/n)==h
    requests=list(rows(OUT/'REQUESTS.jsonl'))
    initial={(r['surface'],r['condition'],r['case_id']):r for r in requests if r['domain']=='FRESH' and r['initial']}
    truth={r['case_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')};m=read(OUT/'METRICS.json')
    for r in requests:assert r['choice']==int(np.argmax(r['scores']))
    for d in rows(OUT/'LOCAL-DECISION-LEDGER.jsonl'):
        r=initial[d['surface'],d['condition'],d['case_id']];target=truth[d['case_id']]['local_target']
        assert d['correct']==(r['choice']==target)
        assert d['signed_target_margin']==r['scores'][target]-max(v for j,v in enumerate(r['scores']) if j!=target)
    fs=list(rows(OUT/'FAMILY-SUCCESS.jsonl'));assert len(fs)==60
    for key,v in m['matrix'].items():assert sum(f['success'][key] for f in fs)==v['both_correct']
    for p in rows(OUT/'PROBE-DECISION-LEDGER.jsonl'):
        assert p['premise_wins_two_action_argmax']==(int(np.argmax([p['score'],p['STOP_score']]))==0)
        assert p['correct']==(p['applicable']==p['premise_wins_two_action_argmax'])
    width=None
    for line in (OUT/'REPORT.md').read_text(encoding='utf-8').splitlines():
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width
        else:width=None
    print('FF50_INDEPENDENT_VALIDATION_PASS',len(files),'files',sha(OUT/'RUN-MANIFEST.json'),m['disposition'],flush=True)

if __name__=='__main__':main()
