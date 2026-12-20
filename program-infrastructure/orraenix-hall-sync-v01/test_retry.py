from hall_runtime import *
p=ROOT/'test'
a=Builder(p,p/WING.name,p/DB.name)
assert a.wing.parent==p
rt=Runtime(a,p/'legacy.json',None)
w=sqlite3.connect(a.wing)
try:
    rt.thread.start()
    original=w.execute("select body from notebook_entries where note_id='note_test_book'").fetchone()[0]
    with w:w.execute("update notebook_entries set head_revision=head_revision+1,body='{' where note_id='note_test_book'")
    time.sleep(4)
    assert rt.health()['state']=='pending' and rt.health()['retries']>=1,rt.status
    with w:w.execute("update notebook_entries set head_revision=head_revision+1,body=? where note_id='note_test_book'",(original,))
    for _ in range(80):
        if rt.health()['state']=='current':break
        time.sleep(.5)
    print(rt.health())
    assert rt.health()['state']=='current'
finally:rt.close()
