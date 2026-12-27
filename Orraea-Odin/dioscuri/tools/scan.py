"""Finds the functions that can be put in a box: whole numbers in, whole numbers out, and nothing else touched.

Usage: python -I -B scan.py HOUSE OUT.json [MORE FOLDERS]
A function is taken only if everything it calls, however deep, is known and harmless: no files, windows, clocks, threads, memory
management or foreign code. The sources are read, never changed.
"""
import hashlib, json, re, sys
from collections import Counter
from pathlib import Path

WIDTH = {"u8": 8, "u16": 16, "u32": 32, "u64": 64, "i8": 8, "i16": 16, "i32": 32, "i64": 64, "int": 64, "uint": 64, "bool": 1, "byte": 8}
SKIP = {"Tile-Tech", "tests", "test", "trials", "receipts", "target", "bench", "oracles", "demo", "cli", "gates", "tools", "dioscuri", "src_snapshot", "results", "out",
    "blastema-a002"} # still being built while this was made: it changed under the first run
WORD = {"if", "for", "switch", "return", "when", "in", "or_return", "or_else", "case", "proc", "cast", "transmute", "auto_cast", "struct", "union", "enum",
    "min", "max", "abs", "clamp", "len", "cap", "size_of", "align_of", "offset_of", "swizzle", "expand_values", "bit_set", "matrix", "map", "not_in", "do", "else", "defer",
    "distinct", "typeid_of", "type_of", "raw_data", "using", "and", "or", "copy", "assert_contextless", "unreachable", "soa_zip"} | set(WIDTH) | {"uintptr", "u128", "i128", "rune", "u16le", "u32le", "u64le", "u32be", "u64be", "u16be"}
# collections the build scripts of the tiles use
SHELVES = {"root": ".", "kitsune": "kitsune-fst/src", "kitsune_a002": "kitsune-fst-a002/src", "kitsune_origin_slp": "kitsune-origin-slp/src", "dfs": "dragonfly-spanner/src", "dfx": "dragonfly-x/src", "syv": "syve/src"}
PURE = ("core:math/bits", "base:intrinsics", "core:intrinsics", "core:simd", "core:simd/x86")
HEAD = re.compile(r'^([ \t]*)([A-Za-z_]\w*)\s*::\s*((?:#force_inline|#force_no_inline)\s+)?proc\b\s*("[a-z_]*")?\s*\(', re.M)

def bare(text):
    """The text without comments and with empty strings, every line where it was."""
    out, i, n = [], 0, len(text)
    while i < n:
        two = text[i:i + 2]
        if two == "//":
            while i < n and text[i] != "\n": i += 1
        elif two == "/*":
            depth = 1; i += 2
            while i < n and depth:
                if text[i:i + 2] == "/*": depth += 1; i += 2
                elif text[i:i + 2] == "*/": depth -= 1; i += 2
                else:
                    if text[i] == "\n": out.append("\n")
                    i += 1
        elif text[i] in "\"`'":
            q = text[i]; j = i + 1
            while j < n and text[j] != q:
                if text[j] == "\\" and q != "`": j += 1
                j += 1
            inner = text[i:j + 1]
            out.append(inner if q == "'" else q + "\n" * inner.count("\n") + q); i = j + 1
        else: out.append(text[i]); i += 1
    return "".join(out)
def closing(t, i):
    pair = {"(": ")", "{": "}", "[": "]"}[t[i]]
    depth = 0
    for j in range(i, len(t)):
        if t[j] == t[i]: depth += 1
        elif t[j] == pair:
            depth -= 1
            if not depth: return j
    return -1
def split(s):
    out, depth, last = [], 0, 0
    for i, c in enumerate(s):
        depth += (c in "([{") - (c in ")]}")
        if c == "," and not depth: out.append(s[last:i]); last = i + 1
    return [p.strip() for p in out + [s[last:]] if p.strip()]
def types(s):
    """a, b: u64, c := 3 -> types in order, or None if one is not known."""
    out, wait = [], 0
    for p in split(s):
        p = re.sub(r"^(#\w+|using)\s+", "", p)
        if ":" not in p: wait += 1; continue
        names, kind = p.split(":", 1)
        kind = kind.split("=")[0].strip()
        if not kind: return None
        out += [kind] * (wait + 1); wait = 0
    if wait: return None if out else [p for p in split(s)] # results without names
    return out

class Package:
    def __init__(p, folder):
        p.folder, p.procs, p.imports, p.name = folder, {}, {}, None
        p.top, p.empty = set(), set() # names at top level that can change, and those that start empty
        for f in sorted(folder.glob("*.odin")):
            raw = f.read_text(encoding="utf-8-sig", errors="replace").replace("\r\n", "\n")
            t = bare(raw)
            if re.search(r"^#\+(build|ignore)\b.*(ignore|linux|darwin|js)|^#\+private file", raw, re.M): continue
            m = re.search(r"^package\s+(\w+)", t, re.M)
            if m: p.name = m[1]
            alias = {}
            for m in re.finditer(r'^\s*import\s+(?:(\w+)\s+)?"([^"]+)"', raw, re.M):
                alias[m[1] or re.split(r"[/:]", m[2])[-1]] = m[2]
            for m in HEAD.finditer(t):
                at = t.index("(", m.end() - 1)
                end = closing(t, at)
                if end < 0: continue
                rest = t[end + 1:]
                b = re.match(r"\s*(?:->\s*(\([^{]*?\)|[^\s{(][^{\n]*?))?\s*(?:where[^{]*)?((?:#\w+\s*)*)\{", rest)
                if not b: continue
                open_ = end + b.end()
                close = closing(t, open_)
                if close < 0: continue
                before = t[max(0, m.start() - 160):m.start()].rstrip().split("\n")
                marks = ""
                while before and before[-1].strip().startswith("@"): marks += before.pop()
                p.procs.setdefault(m[2], []).append(dict(name=m[2], file=f.name, line=t.count("\n", 0, m.start(2)) + 1, top=m[1] == "", args=t[at + 1:end], ret=(b[1] or "").strip(),
                    body=t[open_:close + 1], alias=alias, hidden='private=' in marks.replace(" ", ""), marks=marks, cc=m[4] or ""))
            for m in re.finditer(r"^(\w+)\s*(:=|:\s*[^:=\n]+(=|$))", t, re.M):
                p.top.add(m[1])
                if m[2] != ":=" and m[3] != "=": p.empty.add(m[1])

class House:
    def __init__(h, root):
        h.root, h.packs, h.known = root, {}, {}
    def pack(h, folder):
        folder = folder.resolve()
        if folder not in h.packs: h.packs[folder] = Package(folder) if folder.is_dir() else None
        return h.packs[folder]
    def why_not(h, p, name, trail=()):
        """None if the function touches nothing but its numbers, else the reason."""
        key = (p.folder, name)
        if key in trail: return None
        if key in h.known: return h.known[key]
        all_ = p.procs.get(name)
        if not all_: return f"calls {name}"
        why = None
        for q in all_:
            b = q["body"]
            if re.search(r"\b(new|make|delete|free|append|panic|print\w*|context|asm|foreign|#load|#call\w*)\b", b): why = "memory, context or printing"
            for w in re.findall(r"(?<![\w.])(\w+)\s*(?:\^\s*)?(?:\.\w+|\[[^\]\n]*\])*\s*(?:[-+*/|&~]|<<|>>)?=(?!=)", b):
                if w in p.top and not re.search(rf"\b{w}\s*(,\s*\w+\s*)*:=", b): why = "changes something outside itself"
            if any(re.search(rf"(?<![\w.]){w}\b", b) for w in p.empty): why = "needs a table that something else fills"
            for m in re.finditer(r"(?<![\w.#])([A-Za-z_]\w*)\s*(?:\.\s*([A-Za-z_]\w*))?\s*\(", b):
                a, c = m[1], m[2]
                if why: break
                if c:
                    path = q["alias"].get(a)
                    if not path: why = f"calls {a}.{c}"
                    elif path in PURE: pass
                    elif path.startswith("core:") or path.startswith("vendor:") or path.startswith("base:"): why = f"uses {path}"
                    else:
                        o = h.pack(h.root / SHELVES[path.split(":")[0]] / path.split(":")[1]) if path.split(":")[0] in SHELVES else h.pack(p.folder / path)
                        why = h.why_not(o, c, trail + (key,)) if o else f"uses {path}"
                        if why and re.match(r"[A-Z]", c) and why == f"calls {c}": why = None # a type
                elif a in WORD or re.match(r"[A-Z]", a): pass
                elif a in p.procs: why = h.why_not(p, a, trail + (key,))
                elif re.search(rf"\b{a}\s*:[:=]", b) or re.search(rf"\b{a}\s*:", q["args"]): why = "calls what it is given" if not re.search(rf"\b{a}\s*::\s*(#force_inline )?proc", b) else None
                else: why = f"calls {a}"
            if why: break
        if not trail or not why: h.known[key] = why
        return why

def main():
    root, out, reasons = Path(sys.argv[1]).resolve(), [], Counter()
    h = House(root)
    extra = [Path(a).resolve() for a in sys.argv[3:]] # folders to look at besides
    if extra and "--only" in sys.argv: folders = [Path(a).resolve() for a in sys.argv[3:] if a != "--only"]
    else: folders = extra + sorted({f.parent for f in root.rglob("*.odin") if not SKIP & set(f.relative_to(root).parts[:-1])})
    for folder in folders:
        p = h.pack(folder)
        for name, all_ in p.procs.items():
            for q in all_:
                if not q["top"]: continue
                reasons["all"] += 1
                if len(all_) > 1: reasons["written more than once in one package"] += 1; continue
                a, r = types(q["args"]), types(q["ret"][1:-1] if q["ret"].startswith("(") else q["ret"])
                if a is None or r is None or not all(k.lstrip("^") in WIDTH for k in a) or not all(k in WIDTH for k in r): reasons["other things than whole numbers"] += 1; continue
                if not a or not (r or any(k[0] == "^" for k in a)): reasons["nothing in or nothing out"] += 1; continue
                if len(a) > 8 or len(r) + sum(k[0] == '^' for k in a) > 8: reasons["too many numbers"] += 1; continue
                if q["hidden"]: reasons["private to its file"] += 1; continue
                why = h.why_not(p, name)
                if why: reasons["touches more than its numbers"] += 1; reasons["  " + why] += 1; continue
                text = re.sub(r"\s+", "", q["body"])
                out.append(dict(id=len(out), folder=folder.relative_to(root).as_posix(), package=p.name, name=name, file=q["file"], line=q["line"], args=a, ret=r,
                    text=hashlib.sha256(re.sub(rf"\b{name}\b", "SELF", text).encode()).hexdigest()[:16], body=q["body"], cc=q["cc"], sha=hashlib.sha256((folder / Path(q["file"]).name).read_bytes()).hexdigest(), signature=f'({q["args"]}) -> {q["ret"]}'))
                reasons["taken"] += 1
    Path(sys.argv[2]).write_text(json.dumps(dict(folders=len(folders), reasons=reasons, functions=out), indent=0), encoding="utf-8")
    print(len(folders), "folders"); 
    for k, v in reasons.most_common(28): print(v, k)
    print(len({f["folder"] for f in out}), "folders with a function;", len({f["text"] for f in out}), "different texts")
if __name__ == "__main__": main()
