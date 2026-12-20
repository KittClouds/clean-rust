"""Read-only projection of admitted Foxglove Hall heads. No loose files or draft discovery."""
# R08 candidate only; derived from the preserved active source SHA-256
# B0C5A143028338F6641B612560C480473011053567DDBFD3840839C2E02D69F6.
from pathlib import Path
import hashlib,json,sqlite3,os,re,contextlib

BASE=Path('D:/orraenix-hall-v01')
ROOT=Path('D:/orraenix-hall-sync-v01')
WING=Path(os.environ['LOCALAPPDATA'])/'KammiLinkV01/foxglove_chronicles.sqlite'
DB=Path('D:/orraenix-workbench-r02/orraenix.sqlite')
DOMAIN='foxglove:chronicles'
SERIES='note_641f3b0d49dd4b9d'
def raw(obj):return json.dumps(obj,ensure_ascii=False,separators=(',',':')).encode()
def sha(b):return hashlib.sha256(b).hexdigest()
def load(p):return json.loads(p.read_bytes())
def save(p,obj):
    tmp=p.with_suffix('.writing')
    with tmp.open('wb') as f:
        f.write(raw(obj))
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp,p)
def check(ok,message):
    if not ok:raise ValueError(message)
def ro(p):return sqlite3.connect(p.as_uri()+'?mode=ro',uri=True,timeout=2)
def heads(db):
    return dict((row[0],list(row[1:])) for row in db.execute("""SELECT note_id,head_revision,content_sha256,note_type FROM notebook_entries
      WHERE domain=? AND branch_id='main' AND authority='proposed' AND (
        author_id='writer_foxglove' OR
        (author_id='orraenix-local-owner' AND note_type='scene_fragment'
         AND tags_json = '["phoenix_hall"]')
      )
      AND access_tier='domain_shared' AND archived_at_utc IS NULL AND deleted_at_utc IS NULL
      AND status IN ('active','design_pending_review') AND note_type IN ('scene_fragment','outline_spec','world_bible')
      ORDER BY note_id""",(DOMAIN,)))
def snapshot(p):
    with contextlib.closing(ro(p)) as db:
        db.execute('begin')
        h=heads(db)
        total=db.execute("select sum(length(cast(body as blob))) from notebook_entries where domain=?",(DOMAIN,)).fetchone()[0]
        check((total or 0)<240*1024**2,'population limit')
        return h,{k:db.execute('select body from notebook_entries where note_id=?',(k,)).fetchone()[0] for k in h}
def current(p):
    with contextlib.closing(ro(p)) as db:
        return {k:(r,t,v,bytes(b).hex(),json.loads(f)['family_data']['record']['source_uri']) for k,r,t,v,b,f in db.execute("""
        select t.local_id,t.revision_id,t.title,t.access_tier,p.digest,t.family_data_json
        from typed_record t join resource a on a.resource_id=t.resource_id and a.current_revision_id=t.revision_id
        join revision rv on rv.resource_id=t.resource_id and rv.revision_id=t.revision_id
        join payload p on p.payload_id=rv.payload_id
        where t.domain_id='foxglove' and t.local_id glob 'hall-*' and rv.schema_id='foxglove/hall/v1'""")}
def ref(k,r):return dict(key=dict(domain_id='foxglove',local_id=k),revision_id=r)
def ident(k):
    check(re.fullmatch('[A-Za-z0-9.-]{1,96}',k),'invalid key')
    return k

class Projection:
    def __init__(self,existing):
        self.existing=existing
        self.rows={}
        self.changes=[]
        self.keys={}
        self.books={'A':load(BASE/'A.json')['domains']['foxglove'][:4]}
        self.deps={}
    def add(self,k,title,body,origin,aliases=(),private=False):
        ident(k)
        check(k not in self.rows and k.startswith('hall-') and 0<len(body)<=262144,'duplicate or oversized record')
        uri=DOMAIN+'/'+origin
        digest=sha(body)
        prior=self.existing.get(k)
        record=(title,'private' if private else 'domain_shared',digest,uri)
        if prior and prior[1:]==record:r=prior[0]
        else:
            previous=prior[0] if prior else None
            r='r-'+k+'-'+sha(raw([previous,record]))[:24]
            self.changes.append((dict(id=k,rev=r,previous=previous,title=title,uri=uri,sha=digest,withdrawn=private),body))
        self.rows[k]=(r,*record,len(body))
        if not private:
            for alias in sorted(set([k,title,*aliases])):
                if 0<len(alias.encode())<=256:self.keys.setdefault(alias,[]).append(ref(k,r))
        return [k,r,len(body)]
    def build(self,h,bodies):
        used=set()
        for sid,(_,_,kind) in h.items():
            if kind!='world_bible':continue
            try:s=json.loads(bodies[sid])
            except ValueError:
                check(sid!=SERIES,'malformed series catalog')
                continue
            if not isinstance(s,dict) or s.get('schema')!='foxglove.hall_of_chronicles.series_catalog/v1':
                check(sid!=SERIES,'unexpected series schema')
                continue
            legacy=sid==SERIES
            prefix='hall-v5-' if legacy else 'hall-'+sha(sid.encode())[:16]+'-'
            nav={}
            for book in s['books']:
                link=book['catalog_ref']
                bid=link['note_id']
                if bid not in h:continue
                check(link['domain']==DOMAIN and h[bid][2]=='outline_spec' and h[bid][0]>=link['revision'],'invalid book reference')
                index=json.loads(bodies[bid])
                check(index['schema']=='foxglove.hall_of_chronicles.book_index/v2' and index['series_id']==s['series_id'] and index['book_id']==book['book_id'],'wrong book')
                label=ident(book['book_id'].removeprefix('book-').upper())
                check(label not in nav,'duplicate book')
                group=label if legacy else prefix+label
                origin=bid+'@'+str(h[bid][0])
                ed=index['edition']
                chapters=[]
                edited=False
                for row in ed['chapter_order']:
                    key,order,kind,t,status,candidates=row
                    ident(key)
                    variants=[]
                    kept=[]
                    for candidate in candidates:
                        ix,total,digest,paths,title,segments=candidate
                        if not segments or any(seg[0] not in h for seg in segments):
                            edited=True
                            continue
                        chunks=[]
                        offsets=[]
                        pos=0
                        advanced=False
                        for nid,rev,start,end,lo,hi in segments:
                            check(h[nid][2]=='scene_fragment' and h[nid][0]>=rev and start==0 and end==hi-lo and nid not in used,'segment reference')
                            used.add(nid)
                            chunk=bodies[nid].encode()
                            advanced |= h[nid][0]!=rev
                            if h[nid][0]==rev:check(len(chunk)==end,'source length')
                            offsets.append([nid,h[nid][0],0,len(chunk),pos,pos+len(chunk)])
                            pos+=len(chunk)
                            chunks.append(chunk)
                        data=b''.join(chunks)
                        if not advanced:check(sha(data)==digest and offsets==segments,'source digest or offset')
                        else:
                            edited=True
                            candidate[2]=sha(data)
                            candidate[5]=offsets
                        kept.append(candidate)
                        name=key+('-v'+str(ix) if total>1 else '')
                        stem=key.replace('-','-5-') if legacy else key
                        aliases=[key,stem,title,Path(paths[0]).stem,*[seg[0] for seg in segments]]
                        loc=origin+'/'+key+'/'+str(ix)
                        if advanced:loc+='/heads-'+sha(raw(offsets))[:16]
                        triple=self.add(prefix+name,stem+' '+title,data,loc,aliases)
                        self.deps[triple[0]]=[sid,bid,*[seg[0] for seg in segments]]
                        self.books.setdefault(group,[]).append(ref(*triple[:2]))
                        variants.append([ix,title,*triple])
                    row[5]=kept
                    if variants:chapters.append([key,status,variants])
                if edited:
                    index={'schema':'foxglove.hall.live_segment_map/v1','origin':origin,'chapter_order':[r for r in ed['chapter_order'] if r[5]]}
                idx=self.add(prefix+label+'-index',('V5 Book '+label+' original segment map' if legacy and not edited else 'Book '+label+' segment map'),raw(index) if edited else bodies[bid].encode(),origin)
                page=dict(book=label,original_map=idx,gaps=ed.get('numbering_gaps_observed',[]),fields=['key','status','variants: [candidate,title,id,revision,bytes]'],chapters=chapters)
                nav[label]=self.add(prefix+label,'Hall of Chronicles · Book '+label,raw(page),origin,['Book '+label,book['title']])
            origin=sid+'@'+str(h[sid][0])
            self.add(prefix+'series','Hall of Chronicles' if legacy else s['title'],raw(dict(series_id=s['series_id'],title=s['title'],origin=origin,fields=['id','revision','bytes'],books=nav)),origin,['V5 Rewrite Series'] if legacy else ['Hall of Chronicles',s['series_id']])
        for k,prior in self.existing.items():
            if k not in self.rows and prior[2]!='private':self.add(k,'Withdrawn',b'Withdrawn','withdrawn',private=True)
        check(len(self.books)<=32 and len(self.rows)<=10000,'admission limit')
        return self

