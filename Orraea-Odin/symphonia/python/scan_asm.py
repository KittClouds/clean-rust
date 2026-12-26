"""Reads the compiler's assembly for the optimized program and reports forbidden instructions inside the core's
own functions (label "symphonia::..."): integer divide, floating-point arithmetic or conversion, and calls to
divide helpers or the allocator. Core functions the compiler inlined into gate code are covered by the source
check, not by this scan. The divides found in the gate code show that the scan can see one.
Usage: scan_asm.py file.S"""
import json, re, sys

def forbidden(op):
    return bool(re.fullmatch(r'i?div[bwlq]?|v?(add|sub|mul|div|sqrt|max|min|fn?m(add|sub)\d+)(ss|sd|ps|pd)|v?cvt\w+', op))

cur, count, hits, calls, control = '', {}, [], [], 0
for line in open(sys.argv[1], encoding='utf-8', errors='replace'):
    if not line[0].isspace():
        name = line.split('"', 1)[1] if line.startswith('"') else line
        if line.rstrip().endswith(':') and not name.startswith(('.L', 'L')):
            cur = re.sub(r'\\?".*$', '', name).rstrip(':\n')
            if cur.endswith(':proc'): cur = cur[:-5] + (' u16' if '$u16' in name else ' u8')
        continue
    m = re.match(r'\s+([a-z][a-z0-9]*)\b(.*)', line)
    if not m: continue
    if not cur.startswith('symphonia::'):
        control += forbidden(m.group(1)); continue
    count[cur] = count.get(cur, 0) + 1
    if forbidden(m.group(1)): hits.append([cur, line.strip()])
    if m.group(1).startswith('call') and re.search(r'div|mod[dst]i|alloc|heap', m.group(2).split(':proc')[0], re.I): calls.append([cur, line.strip()])
ok = not hits and not calls and len(count) >= 40 and control > 0
print(json.dumps({"verdict": "PASS" if ok else "FAIL", "core_functions_seen": len(count), "instructions": sum(count.values()), "forbidden_instructions": hits, "forbidden_calls": calls, "same_instructions_seen_outside_the_core": control, "functions": sorted(count)}, indent=1))
sys.exit(not ok)
