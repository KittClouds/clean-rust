"""Lets every function run once at every level, in a process that may die. Usage: python -I -B survey.py EXE BOXED.json SAFE.json

It goes through all that the hunt will do, with the same pokes. After a failure no larger level is tried. The hunt only uses what is
safe here, so that it ends, and ends the same way every time."""
import json, queue, subprocess, sys, threading
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
SECONDS = 3.0

def part(exe, first, last):
    safe, why, at, so_far = {}, Counter(), first, 0
    while at < last:
        p = subprocess.Popen([exe, "--survey", str(at), str(so_far)], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        lines = queue.Queue()
        def read(p=p, lines=lines):
            for l in p.stdout: lines.put(l)
            lines.put("")
        threading.Thread(target=read, daemon=True).start()
        now = None
        while True:
            try: line = lines.get(timeout=SECONDS if now else 30)
            except queue.Empty: line = None
            if line and line.startswith("TRY"):
                now = tuple(map(int, line.split()[1:]))
                if now[0] >= last: p.kill(); p.wait(); return safe, why
            elif line and line.startswith("OK"):
                safe[now[0]] = safe.get(now[0], 0) | 1 << now[1]
            elif line and line.startswith("END"): p.wait(); return safe, why
            else:
                p.kill(); p.wait()
                if now is None: raise SystemExit("the program did not start")
                why[("ran too long" if line is None else "crashed") + (" with Mimesis" if now[1] == 31 else "")] += 1
                at = now[0]
                so_far = safe.get(at, 0)
                if now[1] == 31 or not so_far: at, so_far = at + 1, 0
                break
    return safe, why

def main():
    exe, boxed, out = sys.argv[1:4]
    funcs = json.load(open(boxed, encoding="utf-8"))["functions"]
    n = len(funcs) # the table has them in the order of their packages
    order = {}
    for f in funcs: order.setdefault(f["pack"], []).append(f["id"])
    ids = [i for v in order.values() for i in v]
    cuts = [n * k // 64 for k in range(65)]
    safe, why = {}, Counter()
    with ThreadPoolExecutor(8) as pool:
        for s, w in pool.map(lambda k: part(exe, cuts[k], cuts[k + 1]), range(64)):
            safe.update({ids[i]: v for i, v in s.items()}); why += w
    json.dump({str(i): safe.get(i, 0) for i in ids}, open(out, "w"))
    print(f"functions {n}, nothing safe {sum(not safe.get(i) for i in ids)}, stopped early {dict(why)}")
main()
