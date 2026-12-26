"""Plants one fault at a time in a throwaway copy of the package and checks that the named gate then fails.
The gates and the scan must pass on the unchanged package first; build-prismatic.ps1 checks that before this step.
Uses tuning seeds only. Usage: mutations.py <package dir> <work dir>"""
import json, pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
pkg, work = pathlib.Path(sys.argv[1]).resolve(), pathlib.Path(sys.argv[2]).resolve()
FAULTS = [
    ("source sets not updated", "observer.odin", "o.row[i] ~= rest; o.from[i] ~= from;", "o.row[i] ~= rest;", "G02"),
    ("contradictions overlooked", "observer.odin", "return .CONTRADICTION if value != 0 else .REDUNDANT", "value = 0; o.check[o.checks - 1].odd = 0; return .REDUNDANT", "G03"),
    ("authority ignored in planning", "plan.odin", "if x.flags & PROBE_AUTHORIZED == 0 { continue }", "", "G06"),
    ("shared blame treated as certain", "observer.odin", "if e.ways == 1 {", "if e.ways >= 1 {", "G09"),
    ("flips of a decision not counted", "aegis.odin", "e.seen[flip] += 1", "e.seen[0] += 1", "G10"),
    ("one independent reading too few", "plan.odin", "fort_need(f, menu, h, have, 2 * k + 1)", "fort_need(f, menu, h, have, 2 * k)", "G13"),
    ("threshold off by one", "chimera.odin", "v[i] = ~less", "v[i] = ~(less | same)", "G15"),
    ("workshop limits ignored", "chimera.odin", "mask & ~r.granted != 0", "false", "G17"),
    ("offset forgets the origin", "oracleless.odin", "return b ~ u8(par(a & g))", "return b", "G20"),
    ("budget stop reported as equivalence", "metaprism.odin", "if r.work > budget { r.outcome = .BUDGET_EXHAUSTED; return }", "if r.work > budget { return }", "G21"),
    ("a faulty reading ends the story", "ephemeris.odin", "if f < int(w.faults) { new[f + 1][c][j] |= no }", "", "G24"),
    ("forbidden states allowed on the way", "cassandra.odin", "if (c.forbidden >> uint(t)) & 1 != 0 { fail(&j, x.from_lo); continue }", "", "G27"),
    ("dangerous experiments ordered", "crucible.odin", "if set & l.unsafe_[k] != 0 { l.refused_unsafe = true; return 0, false }", "", "G28"),
    ("unfinished search called exhausted", "demiurge.odin", "f.outcome = .UNSUPPORTED if s.complete else .CAPACITY_EXCEEDED", "f.outcome = .UNSUPPORTED", "G30"),
    ("one good world is enough to act", "prismatic.odin", "if j.ruling == .CERTIFIED { p.order", "if j.has_keep { p.order", "G31"),
    ("calibrated offset not applied", "prismatic.odin", "(p.offset if o.instrument == INST_OWN else 0)", "0", "G31"),
    ("body hash ignored", "state.odin", "if h.body != fnv64(body) { return .BODY }", "", "G33"),
    ("a divide in the core", "observer.odin", "o.count += 1\n", "o.count += 1; o.obs[id].receipt = x.receipt / (x.mask + 1)\n", "SCAN"),
]
shutil.rmtree(work, ignore_errors=True)
def run(k):
    name, file, old, new, gate = FAULTS[k]
    root = work / f"m{k}"; me = root / "prismatic"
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
