"""Read-only independent final inventory, score and family-unit checks."""
from collections import defaultdict
import numpy as np
from common import *

def main():
    manifest=read(OUT/'RUN-MANIFEST.json');files=manifest['files']
    actual={str(p.relative_to(OUT)).replace('\\','/') for p in OUT.rglob('*') if p.is_file()}
    assert actual==set(files)|{'RUN-MANIFEST.json','RELEASE-IDENTITY.json'}
    for name,h in files.items():assert sha(OUT/name)==h,name
    assert read(OUT/'RELEASE-IDENTITY.json')['run_manifest_sha256']==sha(OUT/'RUN-MANIFEST.json')
    check_freeze();assert read(OUT/'REPLAY.json')['status']=='PASS'
    assert sha(OUT/'MOVING-head.pt')==sha(UB48/'MOVING-head.pt')
    assert sha(OUT/'SELECTOR-SCALER.npz')==sha(UB28/'SELECTOR-SCALER.npz')
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    requests=list(rows(OUT/'REQUESTS.jsonl'));m=read(OUT/'METRICS.json')
    index={(r['domain'],r['anchor'],r['condition'],r['case_id'],r['route'],r['current']):r for r in requests}
    assert len(index)==len(requests)
    for r in requests:assert r['choice']==int(np.argmax(r['scores']))
    families=list(rows(OUT/'FAMILY-SUCCESS.jsonl'));assert len(families)==60
    decisions=list(rows(OUT/'TERMINAL-DECISION-LEDGER.jsonl'))
    for anchor in ANCHORS:
        for condition in CONDITIONS:
            ds=[d for d in decisions if (d['domain'],d['anchor'],d['condition'])==('FRESH',anchor,condition)]
            assert len(ds)==60
            count=sum(d['direct_correct'] for d in ds)
            assert count==m['matrix']['FRESH|'+str(anchor)+'|'+condition]['direct_STOP_correct']
            assert count==sum(f['success'][str(anchor)+'|'+condition] for f in families)
    for d in decisions:
        r=next(r for r in requests if (r['domain'],r['anchor'],r['condition'],r['case_id'],r['route'])==
            (d['domain'],d['anchor'],d['condition'],d['case_id'],'DIRECT'))
        assert d['direct_correct']==(r['choice']==12)
        assert d['STOP_margin']==r['scores'][12]-max(r['scores'][:12])
    lines=(OUT/'REPORT.md').read_text(encoding='utf-8').splitlines();width=None
    for line in lines:
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width
        else:width=None
    print('FF49_INDEPENDENT_VALIDATION_PASS',len(files),'files',sha(OUT/'RUN-MANIFEST.json'),m['disposition'],flush=True)

if __name__=='__main__':main()
