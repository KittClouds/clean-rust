"""Rehearse a real Windows Task Scheduler tick using only a fresh fixture copy."""
from verify import invoke, decoded, registration, root, Path, json
from drain import WORKER
import hashlib, sqlite3, subprocess, sys, uuid, time


lab=Path('D:/orraenix-outbox-v01')
run=lab/('scheduled-'+uuid.uuid4().hex)
run.mkdir()
profile=run/'host.json'
db=run/'restored.sqlite'
original=root/'fixture-a001'
cfg=json.loads((original/'scientist-host.json').read_bytes())
cfg['database']=str(db)
profile.write_text(json.dumps(cfg))
profile.with_suffix('.outbox.pin').write_text(hashlib.sha256(profile.read_bytes()).hexdigest())
pin=decoded(invoke(WORKER,original/'scientist-host.json',[('record_current',dict(domain='notebook',local_id='fixture-note'))])[0])
request=registration(dict(local_id='fixture-note',revision_id=pin['current_revision_id']),'scheduled-offline')
def send():
    return decoded(invoke(WORKER,profile,[('document_publish',request)])[0])
assert send()['state']=='queued'
script=run/'tick.py'
script.write_text(f"import runpy,pathlib\nm=runpy.run_path({str(lab/'drain.py')!r})\nm['tick'](m['WORKER'],pathlib.Path({str(profile)!r}))\n")
task='ORRAENIX-queue-test-'+uuid.uuid4().hex
python=Path(sys.executable).with_name('pythonw.exe')
def ps(command):
    subprocess.run(['powershell.exe','-NoProfile','-NonInteractive','-Command',"$ErrorActionPreference='Stop';"+command],
                   check=True,timeout=30)
ps(f"""$a=New-ScheduledTaskAction -Execute '{python}' -Argument '-I -B {script}'
$t=New-ScheduledTaskTrigger -Once -At (Get-Date).AddSeconds(25)
$p=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName '{task}' -Action $a -Trigger $t -Principal $p | Out-Null""")
try:
    with sqlite3.connect((original/'orraenix.sqlite').as_uri()+'?mode=ro',uri=True) as source, sqlite3.connect(db) as dest:
        source.backup(dest)
    for _ in range(55):
        time.sleep(2)
        with sqlite3.connect(profile.with_suffix('.outbox.sqlite').as_uri()+'?mode=ro',uri=True) as outbox:
            state,commit=outbox.execute("select state,receipt from jobs").fetchone()
        if state=='verified': break
    assert state=='verified',state
    r=send()
    assert r['replayed'] and r['verified'] and r['commit_id']==commit
    data=dict(offline=True,restored=True,windows_task=True,verified=True,duplicate_replay=True,
              commit=commit,fixture_only=True,worker_sha256=hashlib.sha256(WORKER.read_bytes()).hexdigest())
    (run/'receipt.json').write_text(json.dumps(data,indent=2))
    print(run,data)
finally:
    ps(f"Unregister-ScheduledTask -TaskName '{task}' -Confirm:$false")
