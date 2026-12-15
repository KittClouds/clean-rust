from stage import *
import sys, time
sys.path.insert(0,str(old))
from workbench import Workbench
from live_instruments import decoded
def probe(trial=True,num=False):
 host=d/('test-host.json' if trial else 'serve-live.json')
 cfg=load(host)
 adapter=Workbench(d/'orraenix-workspace.exe',host,legacy_worker=live.parent/'orraenix-workspace.exe',legacy_config=d/'legacy-test.json' if trial else live.parent/'website-agent.json')
 def call(name,**kw):
    start=time.monotonic()
    r=adapter.dispatch('tools/call',dict(name='orraenix_'+name,arguments=kw))
    v=decoded(r)
    print(name,round(time.monotonic()-start,3),type(v).__name__ if v is not None else str(r)[:220],flush=True)
    return v
 try:
    assert len(adapter.tools)==43
    domain='foxglove'
    rows=call('records_list',domain=domain,family='source',limit=128)
    assert len(rows)==128
    a=call('archive_search',domains=[domain],query="The Feast of Three Marvel",lanes=['lexical'],limit=5,max_bytes=2048,include_trace=True)
    assert 'hall-v5-H-023' in str(a)
    c=cfg['chrysalis']
    for k,n in [('Hall of Chronicles',1),('Book H',1),('H-023',1),('The Feast of Three Marvel',1),('H-024',0),('A-015',2)]:
        result=call('lexical_lookup',domain=domain,key=k,generation={x:c[x] for x in ['generation_id','revision_id']},snapshot_sha256=c['sha256'])
        assert len(result['references'])==n
        if n==1:
            ref=result['references'][0]
            ident=ref['key']['local_id']
            src=(d/'payload'/ident).read_bytes()
            part=src[:16000].decode(errors='ignore')
            read=call('source_read',domain=domain,reference=ref,offset=0,length=len(part.encode()))
            assert read['data']==part
    if num:
        v=cfg['first_breath']['generations']['foxglove']
        pin={x:v[x] for x in ['resource_id','revision_id','generation_id']}
        ans=call('numerical_search',domain=domain,query='The wedding of Arthur',generation=pin,mode='approximate',top_k=3,include_source=True,max_source_bytes=6000)
        print(str(ans.get('release')),ans.get('work_ms'),ans.get('reason'))
        assert len(ans['hits'])==3
        for h in ans['hits']:
            ident=h['source']['key']['local_id']
            print(ident)
            assert h['source_text'].encode()==(d/'payload'/ident).read_bytes()[h['start_byte']:h['end_byte']]
        assert call('numerical_search',domain=domain,query='stale',generation=dict(pin,generation_id='stale'),mode='approximate',top_k=1)['status']=='stale'
 finally:adapter.close()
if __name__=='__main__':probe('live' not in sys.argv,'num' in sys.argv)
