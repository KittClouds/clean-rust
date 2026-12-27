"""Gives ChatGPT and Gemini the Lean room, or takes it away again. Restart their connections afterwards.

    python connect_hosted.py          add it
    python connect_hosted.py --undo   put the two launchers back as they were

Each launcher gets one step after its last one, with the SHA-256 of the file it loads. If that file is
missing or changed, the Workbench still starts, without the Lean room. The launchers before the
change are kept in the folder BACKUP. A launcher that changed since then is not overwritten by --undo.
"""
import hashlib
import os
import sys
from pathlib import Path

HERE = Path(__file__).parent
LIVE = Path(r"C:\phoenix-bin\orraenix-r08-live\lean_room_hosted.py")
BACKUP = Path(r"D:\orraenix-r08-live\backup-lean-room-20261226")
LAUNCHERS = {
    Path(r"D:\orraenix-workbench-r02\serve-workbench-tunnel.py"):
        ('desk=r08(desk,"tunnel")\n', 'desk=lean_room(r08(desk,"tunnel"))\n', '\nif __name__ == "__main__":\n'),
    Path(r"D:\orraenix-gemini-r01\gateway.py"):
        ('return r08(module.Governed(module.Workbench(WORKER, HOST_CONFIG)), "gemini")\n',
         'return lean_room(r08(module.Governed(module.Workbench(WORKER, HOST_CONFIG)), "gemini"))\n', "\ndef make_server("),
}
STEP = '''
def lean_room(base):
    """The Lean room's two tools. The Workbench starts without them if anything is wrong."""
    import hashlib,importlib.util,sys
    from pathlib import Path
    try:
        path=Path('@PATH@')
        if hashlib.sha256(path.read_bytes()).hexdigest()!='@PIN@':raise RuntimeError('Lean room pin changed')
        spec=importlib.util.spec_from_file_location("lean_room_hosted",path)
        mod=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod.LeanRoom(base)
    except Exception as problem:
        print(f"Lean room unavailable: {problem}",file=sys.stderr)
        return base

'''


def replace(path, data):
    pending = path.with_name(path.name + ".pending")
    pending.write_bytes(data)
    os.replace(pending, path)


def changed(data, code, call, new_call, before):
    pin = hashlib.sha256(code).hexdigest()
    newline = "\r\n" if b"\r\n" in data else "\n"
    s = data.decode("utf8").replace("\r\n", "\n")
    assert s.count(call) == 1 and s.count(before) == 1 and "lean_room" not in s, "the launcher is not as expected"
    s = s.replace(call, new_call).replace(before, STEP.replace("@PATH@", LIVE.as_posix()).replace("@PIN@", pin) + before)
    compile(s, "launcher", "exec")
    return s.replace("\n", newline).encode("utf8")


def main():
    code = (HERE / "hosted.py").read_bytes()
    plan = {}
    for path, edit in LAUNCHERS.items():
        kept, now = BACKUP / path.name, path.read_bytes()
        original = kept.read_bytes() if kept.exists() else now
        if kept.exists() and now != original:
            live = LIVE.read_bytes() if LIVE.exists() else b""
            if now != changed(original, live, *edit):
                sys.exit(f"{path} was changed by someone else since; nothing was done")
        plan[path] = original, changed(original, code, *edit)
    undo = "--undo" in sys.argv
    if not undo:
        BACKUP.mkdir(exist_ok=True)
        for path, (original, _) in plan.items():
            if not (BACKUP / path.name).exists():
                (BACKUP / path.name).write_bytes(original)
        replace(LIVE, code)
    for path, (original, new) in plan.items():
        replace(path, original if undo else new)
        print("restored" if undo else "connected", path)


if __name__ == "__main__":
    main()
