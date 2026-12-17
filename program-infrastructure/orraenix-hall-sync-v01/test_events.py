from hall_runtime import *
p=ROOT/'test'
a=Builder(p,p/WING.name,p/DB.name)
assert a.wing.parent==p and a.db.parent==p
w=sqlite3.connect(a.wing)
rt=Runtime(a,p/'legacy.json',None)
def wait():
    until=time.monotonic()+80
    while time.monotonic()<until:
        if rt.health()['state']=='current':return
        if rt.status['last_error']:raise RuntimeError(rt.status)
        time.sleep(.5)
    raise TimeoutError(rt.status)
def read(r):
    return rt.dispatch('tools/call',dict(name=PREFIX+'source_read',arguments=dict(domain='foxglove',reference=r,offset=0,length=5)))
try:
    rt.thread.start()
    ref0=rt.active['refs']['H'][-1]
    assert decoded(read(ref0))
    nid=load(BASE/'payload/hall-v5-H-index')['edition']['chapter_order'][-1][5][0][5][0][0]
    with w:w.execute("update notebook_entries set access_tier='private' where note_id=?",(nid,))
    assert 'error' in read(ref0)
    wait()
    assert decoded(read(ref0)) is None and rt.active['embedded']==0
    print('withdrawal pass',rt.health(),flush=True)
    def create(id,typ,obj):
        body=obj if isinstance(obj,str) else raw(obj).decode()
        w.execute("""insert into notebook_entries(note_id,domain,branch_id,author_id,head_revision,note_type,title,body,status,access_tier,authority,tags_json,recorded_at_utc,content_sha256,created_at_utc,updated_at_utc)
        values(?,'foxglove:chronicles','main','writer_foxglove',1,?,'test',?,'active','domain_shared','proposed','[]','now',?,'now','now')""",(id,typ,body,sha(body.encode())))
    with w:
        text='Hello fox. 🦊'
        n=len(text.encode())
        create('note_test_fragment','scene_fragment',text)
        row=['I-001',1,'chapter','test','unique',[[1,1,sha(text.encode()),['Test.txt'],'test',[['note_test_fragment',1,0,n,0,n]]]]]
        create('note_test_book','outline_spec',dict(schema='foxglove.hall_of_chronicles.book_index/v2',series_id='test',book_id='book-i',edition=dict(chapter_order=[row])))
        create('note_test_series','world_bible',dict(schema='foxglove.hall_of_chronicles.series_catalog/v1',series_id='test',title='Test series',books=[dict(title='Test novel',book_id='book-i',catalog_ref=dict(domain=DOMAIN,note_id='note_test_book',revision=1))]))
    wait()
    assert len(rt.active['books'])==9 and rt.active['embedded']==1
    assert decoded(read(list(rt.active['refs'].values())[-1][-1]))['data']=='Hello'
    print('new series pass',rt.health())
finally:rt.close()
