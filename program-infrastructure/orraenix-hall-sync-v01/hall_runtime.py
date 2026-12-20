"""Single-writer event loop for the R03 launcher. No separate scheduled task or credentials."""
import threading,msvcrt,sys
from hall_build import *
sys.path.insert(0,str(BASE))
from live_instruments import LiveWorkbench,decoded,envelope
from workbench import problem,PREFIX

def now():return time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime())

class Runtime:
    def __init__(self,builder,legacy,ner):
        self.builder=builder
        self.legacy=legacy
        self.ner=ner
        self.lock=threading.RLock()
        self.quit=threading.Event()
        self.dirty=builder.root/'pending.json'
        self.log=builder.root/'events.jsonl'
        self.active=load(builder.pointer)
        self.status={'last_error':None,'retries':0,'last_publish':self.active.get('published')}
        self.adapter=self.open(self.active)
        self.reader=ro(builder.wing)
        self.reader.execute('pragma query_only=on')
        self.version=None
        self.identity=builder.wing.stat().st_ino
        self.thread=threading.Thread(target=self.watch,daemon=True,name='HallSync')
    def open(self,state):
        path=Path(state['root'])
        check(path==BASE or (path.parent==self.builder.root and path.name.startswith('g-')),'release root')
        for name,digest in state['pins'].items():
            check(sha((path/name).read_bytes())==digest,'pin mismatch')
        cfg=load(path/'serve-live.json')
        check(Path(cfg['database'].removeprefix('\\\\?\\'))==self.builder.db and cfg['principal']=='orraenix-website-agent' and cfg['writable']==['notebook'],'actor configuration')
        admissions=load(path/'instrument-admissions.json')
        if self.ner is None:admissions['ner_extract']={}
        return LiveWorkbench(ROOT/'orraenix-workspace.exe',path/'serve-live.json',
            legacy_worker=DB.parent/'orraenix-workspace.exe',legacy_config=self.legacy,ner=self.ner,admissions=admissions)
    @property
    def tools(self):return self.adapter.tools
    def event(self,kind,**data):
        with self.log.open('ab') as out:
            out.write(raw(dict(at=now(),kind=kind,**data))+b'\n')
            out.flush()
            os.fsync(out.fileno())
    def pending(self):
        # data_version is meaningful only across calls on the same connection.
        check(self.builder.wing.stat().st_ino==self.identity,'source replaced')
        v=self.reader.execute('pragma data_version').fetchone()[0]
        if v!=self.version:
            self.observed=heads(self.reader)
            self.version=v
        old=self.active['heads']
        return sum(old.get(k)!=self.observed.get(k) for k in old.keys()|self.observed.keys())
    def health(self):
        try:
            n=self.pending()
            phase='pending' if n or self.dirty.exists() else 'current'
            if self.thread.ident is not None and not self.thread.is_alive():phase='unavailable'
        except Exception:
            n=None
            phase='unavailable'
        return dict(self.status,state=phase,pending_heads=n,indexed_manifest=self.active['source'],
                    observed_shared_heads=len(self.active['heads']),indexed_manuscript_versions=sum(map(len,self.active['refs'].values()))-4,last_changed_records=self.active.get('changes',0),
                    last_partitions_rebuilt=self.active.get('rebuilt',0),last_passages_embedded=self.active.get('embedded',0),
                    source=DOMAIN,branch='main',scope='Admitted shared series catalogs, book indexes and scene fragments. Loose files are not publication events.')
    def dispatch(self,method,params):
        with self.lock:
            if method!='tools/call':return self.adapter.dispatch(method,params)
            args=params.get('arguments') or {}
            name=params.get('name')
            if name==PREFIX+'workspace_discover':
                reply=self.adapter.dispatch(method,params)
                item=decoded(reply)
                if item and 'foxglove' in item.get('domains',[]):
                    item['hall_sync']=self.health()
                    return envelope(item)
                return reply
            # Default/multi-domain acquisition and nested source bindings are guarded too.
            guard=(not isinstance(args,dict) or 'foxglove' in json.dumps(args,ensure_ascii=False) or
                   (not args.get('domain') and not args.get('domains')))
            if guard and self.health()['state']!='current':
                return problem(-32000,'Foxglove revision pending or unavailable. Check workspace_discover before retrying.')
            result=self.adapter.dispatch(method,params)
            if guard and self.health()['state']!='current':
                return problem(-32000,'Foxglove changed during acquisition. Refresh discovery.')
            return result
    def verify(self,adapter,state):
        def call(name,**kwargs):
            r=decoded(adapter.dispatch('tools/call',dict(name=PREFIX+name,arguments=(dict(domains=['foxglove'],**kwargs) if name=='archive_search' else dict(domain='foxglove',**kwargs)))))
            check(r is not None,'verification '+name)
            return r
        instruments=call('workspace_discover')['instruments']
        lex=instruments['lexical_lookup']['foxglove']
        v=instruments['numerical_search']['foxglove']
        lk={k:lex[k] for k in ['generation_id','revision_id']}
        for group,refs in state['refs'].items():
            ref=refs[-1]
            res=call('lexical_lookup',key=ref['key']['local_id'],generation=lk,snapshot_sha256=lex['snapshot_sha256'])
            check(ref in res['references'],'missing lexical binding')
        gen={k:v[k] for k in ['generation_id','revision_id','resource_id']}
        result=call('numerical_search',generation=gen,mode='approximate',query='Hall of Chronicles',top_k=1)
        check(result['status']=='complete' and result['release']['partitions']==len(state['books']) and not result['release']['database_changed'],'numerical release')
        call('archive_search',query='Hall of Chronicles',limit=2,lanes=['lexical'])
    def cycle(self):
        previous=self.active
        with contextlib.closing(ro(self.builder.wing)) as conn:h=heads(conn)
        if h==previous['heads'] and not self.dirty.exists():return
        changed=[k for k in h.keys()|previous['heads'].keys() if h.get(k)!=previous['heads'].get(k)]
        save(self.dirty,dict(time=now(),heads=sha(raw(h)),changed=len(changed)))
        self.event('observed',count=len(changed),source=sha(raw(h)))
        state=self.builder.refresh(previous)
        candidate=self.open(state)
        try:
            self.verify(candidate,state)
            with self.lock:
                self.builder.check_source(state['heads'])
                state['published']=now()
                save(self.builder.pointer,state)
                prior=self.adapter
                self.adapter=candidate
                candidate=None
                self.active=state
                self.version=None
                self.dirty.unlink(missing_ok=True)
                self.status.update(last_publish=state['published'],last_error=None,retries=0)
                prior.close()
            self.event('published',source=state['source'],records=state['changes'],rebuilt=state['rebuilt'],embedded=state['embedded'])
        finally:
            if candidate:candidate.close()
    def reclaim(self):
        # Only derived material from this worker. Keep active, previous, and any
        # individually reused stores. Native source history remains under ORRAEA.
        live={Path(v['pin']['store_path']).parent.parent for v in self.active['books'].values()}
        live.add(Path(self.active['root']))
        base=self.builder.root
        owned=sorted([p for p in base.glob('g-*') if re.fullmatch('g-[0-9a-f]{32}',p.name)
                      and p.is_dir() and not p.is_junction() and not p.is_symlink()
                      and p.resolve().parent==base.resolve() and (p/'sync-owned').is_file()],
                     key=lambda p:p.stat().st_mtime,reverse=True)
        for path in owned[2:]:
            if path not in live:
                shutil.rmtree(path)

    def watch(self):
        with (self.builder.root/'writer.lock').open('a+b') as lease:
            lease.seek(0)
            msvcrt.locking(lease.fileno(),msvcrt.LK_LOCK,1)
            while not self.quit.is_set():
                try:
                    with contextlib.closing(ro(self.builder.wing)) as conn:
                        version=None
                        while not self.quit.is_set():
                            v=conn.execute('pragma data_version').fetchone()[0]
                            if v!=version or time.monotonic()>=due:
                                if version is not None and self.quit.wait(1):return
                                self.cycle()
                                self.reclaim()
                                self.status.update(last_check=now(),last_error=None,retries=0)
                                version=v
                                due=time.monotonic()+60
                                with self.lock:self.version=None
                            if self.quit.wait(1):return
                except Exception as e:
                    retries=self.status['retries']+1
                    self.status.update(retries=retries,last_error=type(e).__name__,last_check=now())
                    try:self.event('retry',attempt=retries,error=type(e).__name__,diagnostic=sha(str(e).encode())[:12])
                    except OSError:pass
                    if self.quit.wait(min(60,2**min(6,retries))):return
    def close(self):
        self.quit.set()
        if self.thread.is_alive():self.thread.join(3)
        with self.lock:
            self.adapter.close()
            self.reader.close()


