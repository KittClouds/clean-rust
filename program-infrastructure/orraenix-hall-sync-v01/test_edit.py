from hall_build import *
p=ROOT/'test'
a=Builder(p,p/WING.name,p/DB.name)
old=load(a.pointer)
db=sqlite3.connect(a.wing)
key='hall-v5-H-023'
nid=load(BASE/'payload/hall-v5-H-index')['edition']['chapter_order'][-1][5][0][5][0][0]
with db:
    db.execute("update notebook_entries set head_revision=2,body=body||' synthetic refresh 🦊',content_sha256='test' where note_id=?",(nid,))
new=a.refresh(old)
print(new['changes'],new['embedded'],new['rebuilt'],flush=True)
assert new['changes']==4 and new['rebuilt']==1 and new['embedded']<40
save(p/'candidate.json',new)
replay=a.refresh(old)
assert replay['changes']==0 and replay['refs']==new['refs']
save(a.pointer,replay)
print('recovery pass')
