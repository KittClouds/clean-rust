"""Turns the hunt's numbers into lists one can read, and holds them against the marks. Usage: python -I -B report.py BOXED.json RUN_DIR [--all]"""
import json, re, sys
from collections import Counter, defaultdict
from pathlib import Path

LEVELS = ["2 bits", "3 bits", "4 bits", "4 bits signed", "5 bits", "6 bits", "7 bits", "8 bits", "8 bits signed", "15 bits", "16 bits", "16 bits signed", "31 bits", "32 bits", "32 bits signed", "63 bits", "64 bits", "64 bits signed", "all its types hold"]
SHARED = ("pantheon", "search-tiles", "search-tiles-a002", "orraea-eyes", "eye-tiles", "seeker-tiles", "forage") # folders that hold several tiles

def family(folder):
    """The tile without its version: act_law-a003 and act_law are one family, so are the attempts and snapshots of one tile."""
    top = folder.split("/")[0]
    if top in SHARED and "/" in folder:
        part = [p for p in folder.split("/")[1:] if p not in ("attempts", "reactions", "src")]
        top = (top.replace("-a002", "") + "/" + re.sub(r"^(st_\d+)_.*", r"\1", part[0])) if part else top
    while True:
        cut = re.sub(r"([-_](a\d+|v\d+|r\d+|p\d+b?|c\d+|frozen|next|law|tile))$", "", top)
        if cut == top: return top
        top = cut

def load(boxed, run):
    fns = {f["id"]: f for f in json.loads(Path(boxed).read_text(encoding="utf-8"))["functions"]}
    raw = json.loads((Path(run) / "hunt_raw.json").read_text(encoding="utf-8"))
    for f in raw["fn"]: f.update(fns[f["id"]], family=family(fns[f["id"]]["folder"]), planted=fns[f["id"]]["folder"] == "dioscuri/planted")
    return raw, {f["id"]: f for f in raw["fn"]}

FULL = 18 # met with everything its types can hold. Those that crash or never end beyond small numbers were only compared as far as they go: no twins.
def groups_of(raw, planted=False, partly=False):
    g = defaultdict(list)
    for f in raw["fn"]:
        if f["tells"] and (planted or not f["planted"]) and (f["home"] == FULL) != partly: g[f["group"]].append(f)
    return [v for v in g.values() if len(v) > 1]

WORDS = {"if", "else", "for", "return", "in", "switch", "case", "break", "continue", "do", "u8", "u16", "u32", "u64", "u128", "i8", "i16", "i32", "i64", "i128", "int", "uint", "bool", "max", "min", "abs", "transmute", "cast"}
def hand(f):
    """The text without what is mere spelling: comments, spacing, the names that were chosen, how a number is written down."""
    names, out = {}, []
    for t in re.findall(r"0x[\w]+|\d[\d_]*|[A-Za-z_]\w*|[^\s\w]", re.sub(r"//.*", "", f["body"])):
        if t == ";": continue
        if t[0].isdigit(): t = str(int(t.replace("_", ""), 0 if t[:2] == "0x" else 10))
        elif (t[0].isalpha() or t[0] == "_") and t not in WORDS: t = names.setdefault(t, f"name{len(names)}")
        out.append(t)
    return " ".join(out)

def where(f): return f"{f['folder']}/{f['file'].split('/')[-1]}:{f['line']} {f['name']}"

def marks(raw, by):
    """The numbers that the marks in GATES.md speak of."""
    m, full = {}, groups_of(raw, True)
    of = {f["id"]: g for g in full for f in g}
    planted = [f for f in raw["fn"] if f["planted"]]
    known = [f for f in planted if f["name"].startswith("known_")]
    m["planted_known"] = len(known)
    m["planted_found"] = sum(any(not o["planted"] for o in of.get(f["id"], [])) for f in known)
    m["planted_missed"] = [f["name"] for f in known if not any(not o["planted"] for o in of.get(f["id"], []))]
    decoys = [f for f in planted if f["name"].startswith("decoy_")]
    m["decoys"], m["decoys_taken_for_twins"] = len(decoys), [f["name"] for f in decoys if f["id"] in of]
    # The same text with the same types must be one group.
    text = defaultdict(set)
    for f in raw["fn"]:
        if f["tells"] and f["home"] == FULL: text[f["text"], tuple(f["args"]), tuple(f["ret"]), f["folder"] if "(" in f["body"] else ""].add(f["group"])
    m["same_text_split"] = sum(len(v) > 1 for v in text.values())
    # Mimesis: whole sure masks have the same face exactly when the prints are the same.
    whole = [f for f in raw["fn"] if f["tells"] and f["mask"][5] and f["home"] == f["mask"][0] == FULL]
    face, group = defaultdict(set), defaultdict(set)
    for f in whole: face[f["mask"][9]].add(f["group"]); group[f["group"]].add(f["mask"][9])
    m["whole_masks"] = len(whole)
    # One face, two groups: allowed only if the numbers are packed otherwise, as one of 64 bits or two of 32. Those are twins that the pokes cannot see.
    pack = lambda i: (sorted(a.lstrip("^") for a in by[i]["args"]), len(by[i]["ret"]) + sum(a[0] == "^" for a in by[i]["args"]))
    pairs = sorted(sorted(v) for v in face.values() if len(v) > 1)
    m["packed_otherwise"] = [v for v in pairs if len({str(pack(i)) for i in v}) == len(v)]
    m["one_face_two_groups"] = [v for v in pairs if v not in m["packed_otherwise"]]
    m["one_group_two_faces"] = sorted(k for k, v in group.items() if len(v) > 1)
    m["paladin_exuvia"] = any({"bch64_syndrome", "ebch_syndrome_of_mask"} <= {f["name"] for f in g} for g in full)
    return m

if __name__ == "__main__":
    raw, by = load(*sys.argv[1:3])
    gs = groups_of(raw)
    print(json.dumps(marks(raw, by), indent=1))
    texts = lambda g: len({f["text"] for f in g})
    fams = lambda g: len({f["family"] for f in g})
    hands = lambda g: len({hand(f) for f in g})
    print("written differently by more than names and spacing", sum(hands(g) > 1 for g in gs), "of these across tiles", sum(hands(g) > 1 and fams(g) > 1 for g in gs))
    print("groups", len(gs), "functions", sum(map(len, gs)), "| more than one text", sum(texts(g) > 1 for g in gs), "| across tiles", sum(fams(g) > 1 for g in gs), "| both", sum(texts(g) > 1 and fams(g) > 1 for g in gs), "| all inputs tried", sum(g[0]["few"] > 0 for g in gs), "| alike only as far as they could be tried", len(groups_of(raw, partly=True)))
    if len(sys.argv) > 3:
        for g in sorted(gs, key=lambda g: -fams(g)):
            if fams(g) > 1 or texts(g) > 1: print(len(g), fams(g), texts(g), "|", ", ".join(n for n, _ in Counter(f["name"] for f in g).most_common(8)), "|", ", ".join(sorted({f["family"] for f in g}))[:150])
    print("\nNEAR: tells, agrees | differs on the other round")
    for a, b, told, agree, differ, fresh, at, (x, y) in sorted(raw["near"], key=lambda n: -n[3] / n[2]):
        if not (by[a]["planted"] or by[b]["planted"]) and by[a]["home"] == FULL: print(f"{agree}/{told} {fresh} | {where(by[a])} | {where(by[b])} | {at} -> {x}, {y}")
    print("\nPART LATER")
    for a, b, top, level, differ, at, (x, y) in [r for r in raw["apart"] if len(r) > 4]:
        if not (by[a]["planted"] or by[b]["planted"]): print(f"alike at {LEVELS[level]}, not at {LEVELS[top]} ({differ}) | {where(by[a])} {by[a]['args']} | {where(by[b])} {by[b]['args']} | {at[:len(by[a]['args'])]} -> {x}, {y}")
    print("\nALIKE AS FAR AS BOTH REACH")
    for a, b, top, level in [r for r in raw["apart"] if len(r) == 4]:
        if not (by[a]["planted"] or by[b]["planted"]): print(f"{LEVELS[level]} | {where(by[a])} {by[a]['args']}->{by[a]['ret']} | {where(by[b])} {by[b]['args']}->{by[b]['ret']}")
