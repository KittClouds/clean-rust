"""Materialize a revision set through the existing native publication and retrieval contracts."""
from hall_source import *
import shutil,subprocess,tempfile,time,uuid

def run(tool,*args):
    p=subprocess.run([ROOT/(tool+'.exe'),*args],capture_output=True,timeout=240,creationflags=subprocess.CREATE_NO_WINDOW)
    if p.returncode:
        raise RuntimeError(tool+' refused code '+str(p.returncode)+' '+sha(p.stderr)[:12])
    return p

def state(base,h,books,refs):
    return dict(root=str(base),source=sha(raw(h)),heads=h,books=books,refs=refs,
                pins={name:sha((base/name).read_bytes()) for name in ('serve-live.json','instrument-admissions.json')})

def configure(dst,proj,books,db):
    host=load(BASE/'serve-live.json')
    host['database']=str(db)
    adm=load(BASE/'instrument-admissions.json')
    path=BASE/'chrysalis-snapshot.json'
    check(sha(path.read_bytes())==host['chrysalis']['sha256'],'baseline snapshot')
    snap=load(path)
    fx=snap['domains']['foxglove']
    for key in load(BASE/'keys.json'):del fx[key]
    for key,refs in proj.keys.items():
        if key not in fx and len(refs)<=32:fx[key]=refs
    check(sum(map(len,snap['domains'].values()))<=200000,'key count')
    manifest=load(BASE/'source-manifest.json')
    sources=[r for r in manifest['sources'] if not (r[0]=='foxglove' and r[1].startswith('hall-'))]
    sources.extend(['foxglove',k,v[0],v[3],v[5]] for k,v in proj.rows.items() if v[2]=='domain_shared')
    manifest.update(sources=sources,hall_keys_sha256=sha(raw(proj.keys)))
    root=sha(raw(manifest))
    save(dst/'source-manifest.json',manifest)
    generation=dict(generation_id='chrysalis:shared-current:'+root,revision_id='r-'+root[:16],source_manifest_sha256=root)
    snap.update(generation)
    out=dst/'chrysalis-snapshot.json'
    save(out,snap)
    check(out.stat().st_size<=32*1024**2,'snapshot admission')
    host['chrysalis']=dict(generation,path=str(out),sha256=sha(out.read_bytes()))
    for domain,pin in adm['lexical_lookup'].items():
        pin.update(generation_id=generation['generation_id'],revision_id=generation['revision_id'],snapshot_sha256=host['chrysalis']['sha256'])
        if domain=='foxglove':
            pin.update(keys=len(fx),navigation=dict(series_key='Hall of Chronicles',read='Use source_read with the returned revision. Follow books then chapter variants by exact id and revision.'))
    parts=[b['pin'] for b in books.values()]
    digest=sha(''.join(p[k]+'\n' for p in parts for k in ('resource_id','revision_id','generation_id')).encode())
    v=dict(generation_id=digest,resource_id='hall:'+digest,revision_id='hall:'+digest+':r1',profile='refined',space_id=parts[0]['space_id'])
    host['first_breath']['generations']['foxglove']=v
    host['first_breath']['hall']=parts
    adm['numerical_search']['foxglove']=dict(v,rows=sum(b['rows'] for b in books.values()),population='Current admitted Hall manuscripts and prior shared texts. Depth per partition.',partitions=len(parts))
    save(dst/'instrument-admissions.json',adm)
    save(dst/'serve-live.json',host)

class Builder:
    def __init__(self,root=ROOT,wing=WING,db=DB):
        self.root,self.wing,self.db=root,wing,db
        self.pointer=root/'active.json'
    def baseline(self):
        h,b=snapshot(self.wing)
        proj=Projection(current(self.db)).build(h,b)
        check(not proj.changes and proj.keys==load(BASE/'keys.json'),'baseline mismatch')
        for label,refs in proj.books.items():
            check(refs==load(BASE/(label+'.json'))['domains']['foxglove'],'prior selection')
        result=state(BASE,h,load(BASE/'books.json'),proj.books)
        save(self.pointer,result)
        return result
    def check_source(self,h):
        with contextlib.closing(ro(self.wing)) as db:check(heads(db)==h,'newer heads')
    def refresh(self,previous):
        h,b=snapshot(self.wing)
        proj=Projection(current(self.db)).build(h,b)
        self.check_source(h)
        check(shutil.disk_usage(self.root).free>2*1024**3,'disk floor')
        dst=self.root/('g-'+uuid.uuid4().hex)
        dst.mkdir()
        (dst/"sync-owned").touch()
        if proj.changes:
            with tempfile.TemporaryDirectory(dir=dst) as name:
                batch=Path(name)
                (batch/'payload').mkdir()
                for row,body in proj.changes:(batch/'payload'/row['id']).write_bytes(body)
                save(batch/'rows.json',[row for row,_ in proj.changes])
                run('import_hall',self.db,batch)
        # Recovery after a crash must also finish the independent archive publication.
        # Preserve established book partitions. Split growing books only when the native
        # limit would be crossed. Additional groups are stable chapters, never split sources.
        groups={}
        for group,refs in proj.books.items():
            if refs==previous['refs'].get(group):
                groups[group]=refs
                continue
            part=1
            count=0
            for r in refs:
                key=r['key']['local_id']
                if key.startswith('hall-'):
                    size=proj.rows[key][-1]
                    # Conservative bound for the native 1536-byte, whitespace-aware splitter.
                    n=(size+1200)//1201
                else:n=4
                if count+n>4096:
                    part+=1
                    count=0
                label=group if part==1 else group+':'+str(part)
                groups.setdefault(label,[]).append(r)
                count+=n
        check(len(groups)<=32,'too many partitions')
        proj.books=groups
        target=sha(raw({k:v[0] for k,v in proj.rows.items() if v[2]=='domain_shared'}))
        suffix='sync-'+target[:24]
        config=load(BASE/'serve-live.json')
        config['database']=str(self.db)
        save(dst/'actor.json',config)
        books={}
        embedded=rebuilt=0
        for label,refs in proj.books.items():
            old=previous['books'].get(label)
            if old and previous['refs'].get(label)==refs:
                books[label]=old
                continue
            self.check_source(h)
            save(dst/'selection.json',dict(domains=dict(foxglove=refs),prior=old['pin'] if old else None))
            sub=dst/('part-'+str(len(books)))
            result=run('prepare_r03_store',dst/'actor.json',dst/'selection.json',sub)
            rows=int(re.search(rb'rows (\d+)',result.stderr)[1])
            embedded+=int(re.search(rb'embedded (\d+)',result.stderr)[1])
            rebuilt+=1
            books[label]=dict(rows=rows,pin=json.loads(result.stdout)['generations']['foxglove'])
        configure(dst,proj,books,self.db)
        self.check_source(h)
        if proj.changes or previous.get('target')!=target:
            # Unique attempt suffix permits retry even after publication but before acknowledgement.
            run('index_hall',self.db,suffix+'-'+dst.name[2:14])
        result=state(dst,h,books,proj.books)
        result.update(target=target,changes=len(proj.changes),embedded=embedded,rebuilt=rebuilt)
        return result
