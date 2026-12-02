"""Independent read-only release and choice validation in a new process."""
from common import *
from contrast import choose

def main():
    manifest=read(OUT/'RUN-MANIFEST.json');identity=read(OUT/'RELEASE-IDENTITY.json')
    assert sha(OUT/'RUN-MANIFEST.json')==identity['run_manifest_sha256']
    inventory={str(p.relative_to(OUT)).replace('\\','/') for p in OUT.rglob('*') if p.is_file()}
    assert inventory==set(manifest['files'])|{'RUN-MANIFEST.json','RELEASE-IDENTITY.json'}
    for name,h in manifest['files'].items():assert sha(OUT/name)==h,name
    assert manifest['status']=='COMPLETE_AND_REPLAYED' and read(OUT/'REPLAY.json')['status']=='PASS'
    counts={'R':0,'Q':0}
    for r in rows(OUT/'REQUESTS.jsonl'):
        assert r['choice']==max(range(len(r['scores'])),key=lambda i:r['scores'][i])
        assert r['relative_choice']==choose(r['contrasts'])
        assert r['selected_action']==(r['choice'] if r['policy']=='R' else r['relative_choice'])
        if r['domain']=='FRESH' and r['initial']:counts[r['policy']]+=1
    assert counts=={'R':16800,'Q':16800}
    width=None
    for line in (OUT/'REPORT.md').read_text().splitlines():
        if line.startswith('|'):
            if width is None:width=line.count('|')
            assert line.count('|')==width
        else:width=None
    print('FF51_INDEPENDENT_RELEASE_VALIDATION_PASS',len(manifest['files']),sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__':main()
