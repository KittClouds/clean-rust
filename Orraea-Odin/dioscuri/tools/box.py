"""Puts the functions into boxes: copies every package that has one, adds a file with a box for each, and writes the table of all.

Usage: python -I -B box.py HOUSE FUNCTIONS.json WORK ODIN
The tiles themselves are only read. In the copies relative imports lead back to the house, private functions are opened, and whatever would run
by itself or be exported is switched off. Functions that do not compile that way are left out and counted.
"""
import json, re, shutil, subprocess, sys
from collections import Counter, defaultdict
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from scan import SHELVES

SIGNED = {"i8", "i16", "i32", "i64", "int"}

def box(f):
    a, call, lines, outs = f["args"], [], [], []
    for i, k in enumerate(a):
        kind = k.lstrip("^")
        lines.append(f"\tp{i} := a[{i}] & 1 != 0" if kind == "bool" else f"\tp{i} := {kind}(a[{i}])")
        call.append(("&" if k[0] == "^" else "") + f"p{i}")
        if k[0] == "^": outs.append((f"p{i}", kind))
    res = [(f"q{i}", k) for i, k in enumerate(f["ret"])]
    lines.append("\t" + (", ".join(q for q, _ in res) + " := " if res else "") + f'{f["name"]}({", ".join(call)})')
    for i, (q, k) in enumerate(res + outs): lines.append(f"\tr[{i}] = " + (f"u64(i64({q}))" if k in SIGNED else f"u64({q})"))
    plain = f["cc"] == "" # needs a context
    return (f'zz_box_{f["id"]} :: proc "contextless" (a: ^[8]u64, r: ^[8]u64) {{\n' + ("\tcontext = zz_runtime.default_context()\n" if plain else "") + "\n".join(lines) + "\n}\n"), plain

class Copies:
    """Every folder that is needed, once, with a package name of its own."""
    def __init__(c, house, work): c.house, c.work, c.names = house, work, {}
    def of(c, src):
        src = src.resolve()
        if src in c.names: return c.names[src]
        name = c.names[src] = f"p{len(c.names):03}"
        to = c.work / "packs" / name
        to.mkdir(parents=True)
        for f in sorted(src.iterdir()):
            if f.suffix != ".odin":
                if f.is_file() and f.stat().st_size < 4 << 20: shutil.copy(f, to / f.name) # for #load
                continue
            t = f.read_text(encoding="utf-8-sig", errors="replace").replace("\r\n", "\n")
            def lead(m):
                shelf, _, rest = m[3].rpartition(":")
                there = c.house / SHELVES[shelf] / rest if shelf in SHELVES else src / rest if not shelf else None
                if there is None or not there.is_dir(): return m[0]
                return f'{m[1]}{m[2] or own_name(there) + " "}"packs:{c.of(there)}"'
            t = re.sub(r'^(\s*import\s+)(\w+\s+)?"([^"\n]+)"', lead, t, flags=re.M)
            t = re.sub(r"^package\s+\w+", f"package {name}", t, count=1, flags=re.M)
            t = re.sub(r'@\(\s*private\s*(=\s*"package"\s*)?\)|@\(\s*(export|init|fini|test|link_name)\b[^)\n]*\)|@(private|export|init|fini|test)\b(?!\()', "", t)
            t = re.sub(r'(#load(?:_\w+)?\(\s*)"([^"\n]+)"', lambda m: f'{m[1]}"{(src / m[2]).resolve().as_posix()}"' if (src / m[2]).exists() else m[0], t)
            (to / f.name).write_text(t, encoding="utf-8", newline="\n")
        return name
def own_name(folder):
    for f in sorted(folder.glob("*.odin")):
        if m := re.search(r"^package\s+(\w+)", f.read_text(encoding="utf-8-sig", errors="replace"), re.M): return m[1]
    return "none"
def write_boxes(work, name, funcs):
    parts = [box(f) for f in funcs]
    (work / "packs" / name / "zz_boxes.odin").write_text(f"package {name}\n\n" + ('import zz_runtime "base:runtime"\n\n' if any(p for _, p in parts) else "") + "\n".join(t for t, _ in parts), encoding="utf-8", newline="\n")
WIDTH = {"u8": 8, "u16": 16, "u32": 32, "u64": 64, "i8": 8, "i16": 16, "i32": 32, "i64": 64, "int": 64, "uint": 64, "bool": 1, "byte": 8}
def write_table(work, packs, to=None):
    t = (to or work) / "table"
    t.mkdir(exist_ok=True, parents=True)
    past = (to or work) / "safe.json" # what the survey found
    safe = json.loads(past.read_text()) if past.exists() else {}
    truth = {True: "true", False: "false"}
    lines = ["package table", "", 'import di "house:dioscuri/src"'] + [f'import "packs:{n}"' for n in packs] + ["", "FNS := [?]di.Fn{"]
    for n, funcs in packs.items():
        for f in funcs:
            args = ", ".join(f'{{{WIDTH[a.lstrip("^")]}, {truth[a.lstrip("^") in SIGNED]}, {truth[a[0] == "^"]}}}' for a in f["args"])
            outs = [WIDTH[r] for r in f["ret"]] + [WIDTH[a[1:]] for a in f["args"] if a[0] == "^"]
            lines.append(f'\t{{id = {f["id"]}, run = {n}.zz_box_{f["id"]}, n = {len(f["args"])}, m = {len(outs)}, args = {{{", ".join(f"{i} = {a}" for i, a in enumerate(re.findall(r"{[^}]*}", args)))}}}, outs = {{{", ".join(f"{i} = {o}" for i, o in enumerate(outs))}}}, safe = {safe.get(str(f["id"]), 0)}}},')
    # Every number of 256 or more written in a boxed function or as a named constant beside one: "if x is exactly this" hides behind such a number.
    words, number = set(), r"(?<![\w.])(0x[0-9A-Fa-f_]+|0b[01_]+|\d[\d_]*)(?![\w.])"
    for n, funcs in packs.items():
        texts = [f["body"] for f in funcs]
        for f in (work / "packs" / n).glob("*.odin"): texts += re.findall(r"^\w+\s*:[^:=\n]*:\s*(.*)$", f.read_text(encoding="utf-8"), re.M) if f.name != "zz_boxes.odin" else []
        for x in texts:
            for m in re.findall(number, x):
                m = m.replace("_", "")
                v = int(m, 0 if m[:2] in ("0x", "0b") else 10)
                if 256 <= v < 1 << 64: words.add(v)
    lines += ["}", "", f"WORDS := [?]u64{{{', '.join(map(str, sorted(words)))}"]
    (t / "table.odin").write_text("\n".join(lines) + "\n}\n", encoding="utf-8", newline="\n")

def in_order(work):
    """The boxes as boxed.json has them. The survey counts the functions in this order too."""
    packs = defaultdict(list)
    for f in json.loads((work / "boxed.json").read_text(encoding="utf-8"))["functions"]: packs[f["pack"]].append(f)
    return packs

def main():
    if len(sys.argv) > 5 and sys.argv[5] == "--table": # only the table again, after a survey whose results lie in the folder named next
        return write_table(Path(sys.argv[3]), in_order(Path(sys.argv[3])), Path(sys.argv[6]))
    house, work, odin = Path(sys.argv[1]).resolve(), Path(sys.argv[3]), sys.argv[4]
    data = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
    by = defaultdict(list)
    for f in data["functions"]: by[f["folder"]].append(f)
    for old in ("packs", "table"): shutil.rmtree(work / old, ignore_errors=True)
    packs, where = {}, {}
    copies = Copies(house, work)
    for folder, funcs in sorted(by.items()):
        n = copies.of(house / folder)
        write_boxes(work, n, funcs)
        packs[n], where[n] = funcs, folder
    dropped = Counter()
    for turn in range(25):
        write_table(work, packs)
        p = subprocess.run([odin, "check", str(work / "table"), "-no-entry-point", "-max-error-count:2000", "-json-errors", f"-collection:packs={(work / 'packs').as_posix()}", f"-collection:house={house.as_posix()}"], capture_output=True, text=True, errors="replace")
        said = p.stdout + p.stderr
        if p.returncode == 0: break
        bad, whole = defaultdict(set), {}
        for e in json.loads(said[said.index("{"):said.rindex("}") + 1])["errors"]:
            if e.get("type") == "warning": continue
            pos = e["pos"]
            m = re.search(r"packs[/\\](p\d+)[/\\]([^/\\]+)$", pos["file"])
            if not m: print("elsewhere:", pos["file"], e["msgs"][:2]); continue
            n = m[1]
            if m[2] == "zz_boxes.odin":
                text = (work / "packs" / n / "zz_boxes.odin").read_text(encoding="utf-8").split("\n")
                for at in range(pos["line"] - 1, -1, -1):
                    if k := re.match(r"zz_box_(\d+)", text[at]): bad[n].add(int(k[1])); break
                else: whole[n] = e["msgs"][:2]
            else: whole.setdefault(n, e["msgs"][:2])
        if not bad and not whole: print(said[:1500]); sys.exit(1)
        # A copy that does not compile takes with it all that import it.
        grew = True
        reach = {n: set(re.findall(r'"packs:(p\d+)"', "".join(f.read_text(encoding="utf-8") for f in (work / "packs" / n).glob("*.odin")))) for n in copies.names.values()} if whole else {}
        for n in whole:
            if n not in packs: print("cannot be copied:", next(f.relative_to(house).as_posix() for f, k in copies.names.items() if k == n), whole[n][:2])
        while grew:
            grew = False
            for n, to in reach.items():
                if n not in whole and (hit := next((k for k in to if k in whole), None)): whole[n] = [f"imports {hit}"]; grew = True
        for n, why in whole.items():
            if n not in packs: continue
            if "imports" not in why[0]: print("left out", where[n], len(packs[n]), why)
            dropped["package does not compile as a copy"] += len(packs.pop(n))
        for n, ids in bad.items():
            if n not in packs: continue
            dropped["function does not compile in a box"] += len(ids)
            packs[n] = [f for f in packs[n] if f["id"] not in ids]
            if packs[n]: write_boxes(work, n, packs[n])
            else: packs.pop(n)
        if not any(n in packs for n in [*whole, *bad]) and turn > 3: print(json.dumps(list(whole.items())[:5]), dict(bad)); print(said[:800]); sys.exit(1)
        print("turn", turn, dict(dropped), flush=True)
    kept = {f["id"] for v in packs.values() for f in v}
    for n, funcs in packs.items():
        for f in funcs: f["pack"] = n
    data["functions"] = [f for f in data["functions"] if f["id"] in kept]
    data["left_out"] = dropped
    (work / "boxed.json").write_text(json.dumps(data, indent=0), encoding="utf-8")
    write_table(work, in_order(work))
    print("boxed", len(kept), "of", sum(map(len, by.values())), "from", len(packs), "folders")
if __name__ == "__main__": main()
