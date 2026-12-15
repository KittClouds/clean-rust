"""Prepare private copies for the original V5 baseline integration tests only."""
from hall_build import *

def main():
    target=ROOT/'test'
    target.mkdir(exist_ok=False)
    for original in (WING,DB):
        with contextlib.closing(ro(original)) as src,contextlib.closing(sqlite3.connect(target/original.name)) as dst:
            src.backup(dst)
    Builder(target,target/WING.name,target/DB.name).baseline()
    save(target/'legacy.json',dict(load(DB.parent/'website-agent.json'),database=str(target/DB.name)))

if __name__=='__main__':main()
