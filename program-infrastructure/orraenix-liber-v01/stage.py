"""Prepare the pinned Workbench launcher beside its existing entry point."""
import hashlib
from pathlib import Path

base=Path("D:/orraenix-workbench-r02")
source=base/"serve-workbench-tunnel.py"
original=source.read_bytes()
if hashlib.sha256(original).hexdigest()!="65be1a3a9b88ee1d491fe0b2216d799f55b41e2d436cdb362dffe77bcb389c78":
    raise SystemExit("Review changed launcher before staging")
module=Path(__file__).with_name("liber.py").read_bytes()
digest=hashlib.sha256(module).hexdigest()
target=base/("liber-"+digest+".py")
if not target.exists():
    target.write_bytes(module)
assert target.read_bytes()==module
launcher=original.decode()
insert=f'''        code=(ROOT / "{target.name}").read_bytes()
        if hashlib.sha256(code).hexdigest() != "{digest}":
            raise SystemExit("Liber module changed")
        namespace={{"__name__":"orraenix_liber"}}
        exec(compile(code,"liber.py","exec"),namespace)
        desk=namespace["Liber"](adapter)
        if len(desk.tools)!=50:
            raise SystemExit("Unexpected Liber catalog")
'''
marker='        if Path(__file__).resolve() == ROOT / "serve-workbench-tunnel.py":'
assert launcher.count(marker)==1 and launcher.count("serve(adapter)")==1
launcher=launcher.replace(marker,insert+marker).replace("serve(adapter)","serve(desk)").replace('"tool_count": len(adapter.tools)','"tool_count": len(desk.tools)')
candidate=base/"serve-liber-candidate.py"
compile(launcher,str(candidate),"exec")
candidate.write_bytes(launcher.encode())
