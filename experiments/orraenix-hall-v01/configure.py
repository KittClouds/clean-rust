from stage import *
import shutil
cfg=load(old/'serve-live.json')
adm=load(old/'instrument-admissions.json')
c=cfg['chrysalis']
base=Path(c['path'])
assert sha(base.read_bytes())==c['sha256']
snapshot=load(base)
manifest=load(base.parent/'source-manifest.json')
assert sha((base.parent/'source-manifest.json').read_bytes())==c['source_manifest_sha256']
fx=snapshot['domains']['foxglove']
for k,refs in load(d/'keys.json').items():
 assert k not in fx and len(refs)<=32
 fx[k]=refs
for r in load(d/'rows.json'):
 manifest['sources'].append(['foxglove',r['id'],r['rev'],r['sha'],(d/'payload'/r['id']).stat().st_size])
manifest['hall_keys_sha256']=sha((d/'keys.json').read_bytes())
put(d/'source-manifest.json',manifest)
root=sha(raw(manifest))
gen=dict(generation_id='chrysalis:shared-current:'+root,revision_id='r2',source_manifest_sha256=root)
snapshot.update(gen)
out=d/'chrysalis-snapshot.json'
put(out,snapshot)
assert out.stat().st_size<32*1024*1024
cfg['chrysalis']=dict(gen,path=str(out),sha256=sha(out.read_bytes()))
for dom,p in adm['lexical_lookup'].items():
 p.update(generation_id=gen['generation_id'],revision_id='r2',snapshot_sha256=cfg['chrysalis']['sha256'])
 if dom=='foxglove':
    p.update(keys=len(fx),key_policy='Exact ID, title, V5 chapter key (H-023), original filename stem, segment note ID or Book H. Variants return multiple references.',navigation=dict(root='hall-v5-series',series_key='Hall of Chronicles',book_keys='Book A through Book H',read='source_read with returned revision and UTF-8 byte offsets. Book pages link original segment maps.'))
books=load(d/'books.json')
parts=[books[b]['pin'] for b in 'ABCDEFGH']
root=sha(''.join(p[k]+'\n' for p in parts for k in ('resource_id','revision_id','generation_id')).encode())
v=dict(generation_id=root,resource_id='hall:'+root,revision_id='hall:'+root+':r1',profile='refined',space_id=parts[0]['space_id'])
cfg['first_breath']['generations']['foxglove']=v
cfg['first_breath']['hall']=parts
adm['numerical_search']['foxglove']=dict(v,rows=sum(b['rows'] for b in books.values()),population='All 572 manuscript versions and four prior shared texts, contiguous UTF-8 passages up to 1536 bytes. Eight partitions A-H, A includes prior texts. Depth per partition. Use source_read for longer results.')
put(d/'instrument-admissions.json',adm)
put(d/'serve-live.json',cfg)
put(d/'test-host.json',dict(cfg,database=str(d/'trial.sqlite')))
put(d/'legacy-test.json',dict(load(live.parent/'website-agent.json'),database=str(d/'trial.sqlite')))
print(len(fx),out.stat().st_size)
