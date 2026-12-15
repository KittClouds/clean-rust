from pathlib import Path
import json,hashlib,sqlite3,sys
d=Path(r'D:\orraenix-hall-v01')
src=Path(r'D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\!V5Chapter')
def load(p):return json.loads(p.read_bytes())
def raw(v):return json.dumps(v,separators=(',',':'),ensure_ascii=False).encode()
def sha(x):return hashlib.sha256(x).hexdigest()
def put(p,v):p.write_bytes(raw(v))
old=Path(r'D:\orraenix-workbench-r03-live-20261211-a003')
live=Path(r'D:\orraenix-workbench-r02\orraenix.sqlite')
if __name__=='__main__':
 notes=load(d/'wing.json')
 rows=[];keys={};checks={};refs=[]
 (d/'payload').mkdir(exist_ok=True)
 for k,e in notes.items():
    assert e['note_id']==k and e['access_tier']=='domain_shared' and e['domain']=='foxglove:chronicles' and e['branch_id']=='main' and not e['archived_at_utc'] and e['authority']=='proposed' and e['status'] in ('active','design_pending_review')
 def add(id,title,data,origin,*aliases):
    id='hall-v5-'+id
    rev='r-'+id+'-'+sha(data)[:24]
    row=dict(id=id,rev=rev,title=title,sha=sha(data),uri='foxglove:chronicles/'+origin)
    rows.append(row)
    (d/'payload'/id).write_bytes(data)
    r=dict(key=dict(domain_id='foxglove',local_id=id),revision_id=rev)
    for a in set([id,title,*aliases]):
        if a and len(a.encode())<=256:keys.setdefault(a,[]).append(r)
    return [id,rev,len(data)]
 sid='note_641f3b0d49dd4b9d'
 series=json.loads(notes[sid]['body'])
 nav={}
 for b in series['books']:
    book=b['book_id'][-1].upper()
    bid=b['catalog_ref']['note_id']
    assert notes[bid]['revision']==b['catalog_ref']['revision']
    origin=bid+'@'+str(notes[bid]['revision'])
    body=notes[bid]['body']
    ed=json.loads(body)['edition']
    original=add(book+'-index','V5 Book '+book+' original segment map',body.encode(),origin)
    chapters=[]
    for key,ordinal,kind,title,status,candidates in ed['chapter_order']:
        variants=[]
        for ix,total,digest,paths,t,segs in candidates:
            path=(src/paths[0]).resolve()
            assert path.is_relative_to(src.resolve())
            data=path.read_bytes()
            assert sha(data)==digest
            offset=0
            for nid,rev,start,end,lo,hi in segs:
                assert lo==offset and start==0 and end==hi-lo and notes[nid]['revision']==rev and nid not in checks
                h=0
                for c in data[lo:hi].decode(): h=(31*h+ord(c))&0xffffffff
                checks[nid]=h
                offset=hi
            assert offset==len(data)
            stem=key.replace('-','-5-')
            name=key+('-v'+str(ix) if total>1 else '')
            triple=add(name,stem+' '+t,data,origin+'/'+key+'/'+str(ix),key,stem,t,path.stem,*[s[0] for s in segs])
            refs.append(dict(key=dict(domain_id='foxglove',local_id=triple[0]),revision_id=triple[1]))
            variants.append([ix,t,*triple])
        chapters.append([key,status,variants])
    page=dict(book=book,original_map=original,gaps=ed['numbering_gaps_observed'],fields=['key','status','variants: [candidate,title,id,revision,bytes]'],chapters=chapters)
    nav[book]=add(book,'Hall of Chronicles · Book '+book,raw(page),origin,'Book '+book)
 add('series','Hall of Chronicles',raw(dict(series_id=series['series_id'],title=series['title'],origin=sid+'@'+str(notes[sid]['revision']),fields=['id','revision','bytes'],books=nav)),sid+'@'+str(notes[sid]['revision']),'V5 Rewrite Series')
 assert len(checks)==735 and len(refs)==572 and len(set(r['id'] for r in rows))==len(rows)
 put(d/'rows.json',rows);put(d/'keys.json',keys);put(d/'checks.json',checks)
 prev=load(old.parent/'orraenix-workbench-r03-live-20261211-a002'/'vector-selection.json')['domains']['foxglove']
 assert len(prev)==4
 put(d/'selected.json',dict(domains=dict(foxglove=prev+refs)))
 print(len(rows),len(keys),len(checks),max(len(v) for v in keys.values()),max((d/'payload'/r['id']).stat().st_size for r in rows),[r[-1] for r in nav.values()])
 if not (d/'trial.sqlite').exists():
    with sqlite3.connect(live.as_uri()+'?mode=ro',uri=True) as db,sqlite3.connect(d/'trial.sqlite') as trial:db.backup(trial)
 cfg=load(old/'serve-live.json');cfg['database']=str(d/'trial.sqlite');put(d/'trial.json',cfg)
