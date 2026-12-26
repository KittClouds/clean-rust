"""Source and machine-code rules of L00. python -B hygiene.py <package folder> <assembly file>

Source: no floats and no `do` anywhere; no / or % under src; packages may only depend downwards; nothing names drive G:.
Assembly: no divide and no floating-point arithmetic inside any procedure of the three packages.
"""
import json
import os
import re
import sys

ROOT, ASM = sys.argv[1], sys.argv[2]
ALLOWED = {"src/crystal": set(), "src/witness": {"../crystal"}, "src/chronicle": {"../crystal"}}
hits = {k: 0 for k in ("float", "do", "divide", "dependency", "drive_g", "asm_divide", "asm_float")}
files = 0


def hit(kind, where, text):
    hits[kind] += 1
    print(kind, where, text.strip()[:160])


for folder, folders, names in os.walk(ROOT):
    folders[:] = [f for f in folders if f not in ("checkpoints", "__pycache__")]
    part = os.path.relpath(folder, ROOT).replace("\\", "/")
    for name in names:
        if not name.endswith(".odin"):
            continue
        files += 1
        for n, line in enumerate(open(os.path.join(folder, name), encoding="utf-8"), 1):
            where = f"{part}/{name}:{n}"
            code = re.sub(r'"(\\.|[^"\\])*"', '""', line)
            if re.search(r"\bG:", line, re.I):
                hit("drive_g", where, line)
            code = code.split("//")[0]
            if re.search(r"\bf(16|32|64)(le|be)?\b|\b\d+\.\d", code):
                hit("float", where, line)
            if re.search(r"\bdo\b", code):
                hit("do", where, line)
            if part in ALLOWED:
                if re.search(r"[/%]", code):
                    hit("divide", where, line)
                m = re.match(r'\s*import\s+(?:\w+\s+)?"([^"]+)"', line)
                if m and not m.group(1).startswith(("core:", "base:")) and m.group(1) not in ALLOWED[part]:
                    hit("dependency", where, line)

procedures, name = 0, ""
for line in open(ASM, encoding="utf-8", errors="replace"):
    label = re.match(r'"?([A-Za-z_][^"\n]*?)"?:\s*(#.*)?$', line)
    if label:
        name = label.group(1)
        procedures += name.startswith("holotheca_") and not name.startswith("holotheca_cli")
    if re.match(r"holotheca_(crystal|witness|chronicle)::", name):
        if re.match(r"\s+i?div[bwlq]?\s", line):
            hit("asm_divide", name, line)
        if re.match(r"\s+v?(add|sub|mul|div|sqrt|fmadd\d*|cvt\w*)(ss|sd|ps|pd)\s", line):
            hit("asm_float", name, line)
print(json.dumps(dict(files=files, procedures_checked=procedures, **hits)))
sys.exit(1 if any(hits.values()) or procedures < 50 else 0)
