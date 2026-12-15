"""Use an independent SQLite backup of the synthetic fixture only."""
from verify import invoke, decoded, registration, exe, root, Path, json, subprocess
import sqlite3, hashlib, uuid, time, concurrent.futures
from governed import Governed, REGISTRATION_NAME
from drain import tick

lab=Path('D:/orraenix-outbox-v01')
run=lab/('test-'+uuid.uuid4().hex)
run.mkdir(parents=True)
host=run/'agent.json'
db=run/'offline.sqlite'
old=root/'fixture-a001'
cfg=json.loads((old/'scientist-host.json').read_bytes())
cfg['database']=str(db)
host.write_text(json.dumps(cfg))
host.with_suffix('.outbox.pin').write_text(hashlib.sha256(host.read_bytes()).hexdigest())
queue=host.with_suffix('.outbox.sqlite')
def doc(a):
    return invoke(exe,host,[('document_publish',a)])[0]
def drain():
    subprocess.run([exe,'drain',host],timeout=30,check=True)
def row():
    with sqlite3.connect(queue) as con:
        return con.execute("select state,body,receipt from jobs where op='outbox-case'").fetchone()
first=decoded(invoke(exe,old/'scientist-host.json',[('record_current',dict(domain='notebook',local_id='fixture-note'))])[0])
pin=dict(local_id='fixture-note',revision_id=first['current_revision_id'])
sub=registration(pin,'outbox-case')
class Client:
    def dispatch(self,method,params):
        return doc(params['arguments'])
request=json.loads(sub['text'])
request['operation_id']='outbox-case'
r=decoded(Governed(Client()).dispatch('tools/call',dict(name=REGISTRATION_NAME,arguments=request)))
assert r['state']=='queued' and not r['verified'] and not db.exists()
assert decoded(doc(sub))==r
assert 'IDEMPOTENCY_CONFLICT' in str(doc(dict(sub,text=sub['text'].replace('completed','failed'))))
state,body,_=row()
assert state=='pending'
with sqlite3.connect((old/'orraenix.sqlite').as_uri()+'?mode=ro',uri=True) as src, sqlite3.connect(db) as target:
    src.backup(target)
time.sleep(11)
with concurrent.futures.ThreadPoolExecutor(2) as pool:
    list(pool.map(lambda _:drain(),range(2)))
state,empty,commit=row()
assert state=='verified' and empty is None,(state,empty is None)
# Recreate the crash window by restoring the exact pending intent after commit.
with sqlite3.connect(queue) as con:
    con.execute("UPDATE jobs SET body=?,state='pending',receipt=NULL,due=0",(body,))
tick(exe,host)
assert row()==('verified',None,commit)
r=decoded(doc(sub))
assert r['verified'] and r['replayed'] and r['commit_id']==commit
bad=registration(dict(pin,revision_id='bad'),'stale')
assert doc(bad)['result']['isError']
with sqlite3.connect(queue) as con:
    assert con.execute("select state,body from jobs where op='stale'").fetchone()==('rejected',None)
host.write_text(json.dumps(dict(cfg,principal='changed-agent')))
assert subprocess.run([exe,'drain',host],capture_output=True,timeout=30).returncode!=0
host.write_text(json.dumps(cfg))
report=dict(queued_offline=True,concurrent_drainers=2,profile_mismatch_rejected=True,conflict_rejected=True,crash_replay=True,
            invalid_pin_rejected=True,commit=commit,verified=True,fixture_only=True)
(run/'receipt.json').write_text(json.dumps(report,indent=2))
print(run,report)
