"""One scheduled pass. Only trusted, fixed profiles can ever be invoked."""
import sqlite3
import subprocess
import sys
from contextlib import closing
from pathlib import Path

ROOT=Path('D:/orraenix-workbench-r02')
WORKER=ROOT/'orraenix-workspace.exe'
PROFILES=(ROOT/'website-agent.json',Path('D:/orraenix-gemini-r01/gemini-agent.json'))

def tick(worker,profile):
    path=profile.with_suffix('.outbox.sqlite')
    if not path.is_file():
        return
    with closing(sqlite3.connect(path.as_uri()+'?mode=ro',uri=True,timeout=2)) as db:
        if not db.execute("select 1 from jobs where state='pending' and due<=unixepoch() limit 1").fetchone():
            return
    subprocess.run([worker,'drain',profile],stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW,
                   timeout=75,check=True)

def run():
    failed=False
    for profile in PROFILES:
        try:
            tick(WORKER,profile)
        except (sqlite3.Error,subprocess.SubprocessError,OSError):
            failed=True
    return int(failed)

if __name__=='__main__':
    sys.exit(run())
