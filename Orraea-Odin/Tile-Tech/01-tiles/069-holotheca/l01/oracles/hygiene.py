"""Source and machine-code rules of L01. python -B hygiene.py <l01 folder> <assembly file>

Source: no floats and no `do` anywhere; no / or % in tidemark; tidemark imports only crystal and chronicle, and nothing here
imports a HOLO package. Assembly: no divide and no floating-point arithmetic in tidemark.
"""
import json
import os
import re
import sys

ROOT, ASM = sys.argv[1], sys.argv[2]
OURS = ("../../src/chronicle", "../../src/crystal", "../../src/witness", "../standin", "../tidemark")
hits = {k: 0 for k in ("float", "do", "divide", "dependency", "asm_divide", "asm_float")}
files = 0


def hit(kind, where, text):
    hits[kind] += 1
    print(kind, where, text.strip()[:160])


for folder, _, names in os.walk(ROOT):
    part = os.path.relpath(folder, ROOT).replace("\\", "/")
    for name in (n for n in names if n.endswith(".odin")):
        files += 1
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            for n, line in enumerate(f, 1):
                where = f"{part}/{name}:{n}"
                code = re.sub(r'"(\\.|[^"\\])*"', '""', line).split("//")[0]
                if re.search(r"\bf(16|32|64)(le|be)?\b|\b\d+\.\d", code):
                    hit("float", where, line)
                if re.search(r"\bdo\b", code):
                    hit("do", where, line)
                if part == "tidemark" and re.search(r"[/%]", code):
                    hit("divide", where, line)
                m = re.match(r'\s*import\s+(?:\w+\s+)?"([^"]+)"', line)
                if m and not m.group(1).startswith(("core:", "base:")) and m.group(1) not in (OURS[:2] if part == "tidemark" else OURS):
                    hit("dependency", where, line)

procedures, name = set(), ""
with open(ASM, encoding="utf-8", errors="replace") as f:
    for line in f:
        label = re.match(r'"?([A-Za-z_][^"\n]*?)"?:\s*(#.*)?$', line)
        if label:
            name = label.group(1)
        if name.startswith("holotheca_tidemark::"):
            procedures.add(name)
            if re.match(r"\s+i?div[bwlq]?\s", line):
                hit("asm_divide", name, line)
            if re.match(r"\s+v?(add|sub|mul|div|sqrt|fmadd\d*|cvt\w*)(ss|sd|ps|pd)\s", line):
                hit("asm_float", name, line)
print(json.dumps(dict(files=files, procedures_checked=len(procedures), **hits)))
sys.exit(1 if any(hits.values()) or len(procedures) < 10 else 0)
