"""Independent read-only release, grid and contrast validation."""
from common import *
def main():
    m=read(OUT/'RUN-MANIFEST.json');identity=read(OUT/'RELEASE-IDENTITY.json')
    assert sha(OUT/'RUN-MANIFEST.json')==identity['run_manifest_sha256']
    names={str(p.relative_to(OUT)).replace('\\','/') for p in OUT.rglob('*') if p.is_file()}
    assert names==set(m['files'])|{'RUN-MANIFEST.json','RELEASE-IDENTITY.json'}
    for name,h in m['files'].items():assert sha(OUT/name)==h,name
    assert read(OUT/'REPLAY.json')['status']=='PASS' and m['status']=='COMPLETE_AND_REPLAYED'
    ps={r['probe_id']:r for r in rows(OUT/'PROBE-SCORES.jsonl')};count=0
    for r in rows(OUT/'CONTRAST-LEDGER.jsonl'):
        assert r['contrast']==ps[r['anchor_probe_id']]['score']-ps[r['other_probe_id']]['score']
        assert r['strict_direction_correct']==(r['contrast']*r['expected_sign']>0);count+=1
    assert count==4824 and len(ps)==9648 and len(list(rows(OUT/'FAMILIES.jsonl')))==60
    width=None
    for line in (OUT/'REPORT.md').read_text().splitlines():
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert width==line.count('|')
        else:width=None
    print('FF52_INDEPENDENT_RELEASE_VALIDATION_PASS',len(m['files']),sha(OUT/'RUN-MANIFEST.json'),flush=True)
if __name__=='__main__':main()
