"""Plants one fault at a time in a throwaway copy of the package and checks that the named gate then fails.
Uses tuning seeds only. Usage: mutations.py <package dir> <work dir>"""
import json, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
pkg, work = pathlib.Path(sys.argv[1]).resolve(), pathlib.Path(sys.argv[2]).resolve()
FAULTS = [
    ("remainders thrown away", "network.odin", "o.res[i] = z - (q << s)", "o.res[i] = 0", "G04"),
    ("one side of an exchange loses a unit", "symmetria.odin", "s.delta[e.v] -= q", "s.delta[e.v] -= q >> 1", "G22"),
    ("neighbours may move together", "lyapunov.odin", "if mark[g.nbr[a]]", "if false && mark[g.nbr[a]]", "G10"),
    ("clock bounds ignored", "conductorless.odin", "&& (n.lo[j] < -room || n.hi[j] > room)", "&& false && room > 0", "G20"),
    ("slot clashes granted", "conductorless.odin", "clash := n.slot == m.slot &&", "clash := false && n.slot == m.slot &&", "G20"),
    ("joint obligation off by one period", "tempologos.odin", "a.offset + k * a.period}", "a.offset + (k + 1) * a.period}", "G23"),
    ("order check byte ignored", "phasebus.odin", "if crc8(d[:5]) != d[5]", "if false && crc8(d[:5]) != d[5]", "G14"),
    ("ambiguous features trusted", "pipeline.odin", "if found > 1 || s.odd[f] > c.odd_max", "if false && s.odd[f] > c.odd_max", "G26"),
    ("orders never expire", "pipeline.odin", "w.lease -= 1", "w.lease -= 0", "G26"),
    ("authority ignored", "pipeline.odin", "case w.flags & ORDER_AUTHORITY == 0:", "case false:", "G26"),
    ("body hash ignored", "state.odin", "if h.body != fnv64(body)", "if false && h.body != fnv64(body)", "G28"),
    ("false grids admitted", "../gates/frozen.odin", "cap = 16, prior = true, grid = true}", "cap = 16, prior = true, grid = false}", "G16"),
    ("a divide in the core", "network.odin", "o.phase[i] += P(o.freq[i] + q)", "o.phase[i] += P(o.freq[i] + q + z / (o.res[i] | 1) * 0 + z / (i32(s) + 1))", "SCAN"),
]
shutil.rmtree(work, ignore_errors=True)
def run(k):
    name, file, old, new, gate = FAULTS[k]
    root = work / f"m{k}"; me = root / "symphonia"
    for d in ("src", "gates", "cold", "cli"): shutil.copytree(pkg / d, me / d)
    cold = me / "cold" / "cold.odin"
    cold.write_text(cold.read_text(encoding="utf-8").replace("../../mnemosyne-bc01/src", "lab:mnemosyne-bc01/src"), encoding="utf-8", newline="\n")
    f = me / "src" / file; text = f.read_text(encoding="utf-8")
    if old not in text: return [name, gate, "FAULT NOT PLANTED"]
    f.write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    exe = root / ("m.S" if gate == "SCAN" else "m.exe")
    b = subprocess.run(["odin", "build", str(me / "cli"), "-o:speed", "-microarch:native", *(["-build-mode:asm"] if gate == "SCAN" else []), f"-collection:lab={pkg.parent}", f"-collection:kitsune={pkg.parent / 'kitsune-fst' / 'src'}", f"-out:{exe}"], capture_output=True, text=True)
    if b.returncode: return [name, gate, "BUILD FAILED " + b.stderr[-300:]]
    if gate == "SCAN":
        caught = subprocess.run([sys.executable, "-B", str(pkg / "python" / "scan_asm.py"), str(exe)], capture_output=True).returncode == 1
    else:
        subprocess.run([str(exe), "gates", str(root), gate, "1"], capture_output=True)
        try: caught = any(g["gate"] == gate and g["verdict"] == "FAIL" for g in json.loads((root / "gates.json").read_text())["gates"])
        except FileNotFoundError: caught = True  # the program stopped
    shutil.rmtree(root, ignore_errors=True)
    return [name, gate, "CAUGHT" if caught else "MISSED"]
with ThreadPoolExecutor(3) as pool: out = list(pool.map(run, range(len(FAULTS))))
missed = [r for r in out if r[2] != "CAUGHT"]
print(json.dumps({"planted": len(out), "caught": len(out) - len(missed), "faults": [dict(fault=a, gate=b, result=c) for a, b, c in out]}, indent=1))
sys.exit(bool(missed))
