"""Writes tiles/map.tsv, the picture behind the Map in SeekerType's Tiles view.

    python -I -B tools/tile-map.py

Reads Tile-Tech/tiles.json and the .odin files of every tile in it. Nothing is written but map.tsv, and the same files give
the same bytes. A line between two tiles means one imports the other's code: "code" when the tile itself does, "tools" when
only its tests or command line do. Copies kept under attempts/ do not count. Two kinds of package are drawn although the
catalogue does not list them, and are marked so: those a tile imports, and those that state a research status of their own.

    D  date of the catalogue
    N  name  group  x  y  made  folder  status  words
    E  from  to  code|tools                              (numbers of N lines, from 0)
"""
import json, math, os, random, re
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
ROOT = HERE.parent
GROUPS = [("top_level", "tile"), ("eye_tiles", "eye"), ("seeker_tiles", "seeker"), ("search_tiles", "search"),
          ("search_tiles_a002", "search"), ("pantheon_reactions", "reaction")]
TOOLS = re.compile(r"^(cli|test|trial|parity|control|gate|experiment|demo|bench|oracle|tool|script)", re.I)
SKIP = {"target", ".git", "attempts", "node_modules", "build", "results", "evidence"}
IMPORT = re.compile(r'^\s*import\s+(?:\w+\s+)?"(\.\.?/[^"]+)"', re.M)
STATUS = re.compile(r"\bproposed\b.{0,60}?\bHOLD\b", re.I | re.S)


def plain(s):
    s = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", s)
    return re.sub(r"\s+", " ", re.sub(r"[*`]{1,3}(?=\S)|(?<=\S)[*`]{1,3}", "", s)).strip()


def cut(s, n=420):
    if len(s) <= n:
        return s
    s = s[:n]
    end = max(s.rfind(". "), s.rfind("; "))
    return s[: end + 1] if end > n // 2 else s[: s.rfind(" ")] + "…"


def read(p):
    return p.read_text(encoding="utf-8", errors="replace") if p.is_file() else ""


def first_words(folder):
    """The README's first ordinary paragraph, else a paper's subtitle or title, else the comment the code opens with."""
    for para in re.split(r"\n\s*\n", read(folder / "README.md")):
        para = para.strip()
        if len(para) > 60 and not re.match(r"[#|>!<+\d{]|[-*] |```|\W*(Status|Standing|State|Disposition|Authority|Campaign|Namespace)\b", para):
            return plain(para)
    for name in ("README.md", "RESULTS.md"):
        text = read(folder / name)
        if m := re.search(r"^\W*Subtitle:\W*(.+)$", text, re.M):
            return plain(m.group(1))
        if (m := re.match(r"#\s+(.+)", text)) and len(m.group(1)) > 30:
            return plain(m.group(1))
    for f in sorted((folder / "src").glob("*.odin")):
        if m := re.match(r"(?:\s*//[^\n]*\n)+", read(f)):
            text = plain(re.sub(r"^\s*//+", " ", m.group(0), flags=re.M))
            if len(text) > 40:
                return text
    return ""


def status(folder):
    """Do its papers, or the receipt of its registration, say that it is on hold?"""
    if any(STATUS.search(read(folder / name)) for name in ("README.md", "RESULTS.md", "RESULT.md", "INSPECTION-AND-CLEANUP.md")):
        return "hold"
    return "hold" if any(re.search(r"\bHOLD\b", read(p)) for p in folder.glob("WORKBENCH-RECEIPT*.json")) else "none"


cat = json.loads(read(ROOT / "Tile-Tech" / "tiles.json"))
nodes, where = [], {}


def add(name, group, folder, made="", words=""):
    folder = Path(os.path.normpath(folder))
    key = folder.as_posix().lower()
    if key in where or not folder.is_dir():
        return
    where[key] = len(nodes)
    nodes.append(dict(name=name, group=group, folder=folder, made=made[:10], words=cut(plain(words) or first_words(folder))))


for key, group in GROUPS:
    for t in cat[key]:
        name = t["name"] + ("-a002" if key == "search_tiles_a002" else "")
        add(name, group, t["target"], t.get("created_at", ""), t.get("descriptor", ""))
for p in sorted(ROOT.iterdir()):
    if any((p / "src").glob("*.odin")) and status(p) == "hold":
        add(p.name, "other", p)


def owner(path):
    """The tile a folder belongs to: the nearest one above it."""
    p = path
    while p != p.parent:
        i = where.get(p.as_posix().lower())
        if i is not None:
            return i
        if p.parent == ROOT:
            if not p.is_dir():
                return None
            add(p.name, "other", p)
            return where[p.as_posix().lower()]
        p = p.parent
    return None


edges, i = {}, 0
while i < len(nodes):  # grows while packages outside the catalogue turn up
    base = nodes[i]["folder"]
    for dp, dn, fn in os.walk(base):
        here = Path(dp)
        dn[:] = sorted(d for d in dn if d not in SKIP and not d.startswith("attempt")
                       and where.get((here / d).as_posix().lower()) is None)
        part = here.relative_to(base).parts
        for f in sorted(fn):
            if not f.endswith(".odin"):
                continue
            tools = bool(part and TOOLS.match(part[0])) or f.endswith("_test.odin")
            for m in IMPORT.findall(read(here / f)):
                to = Path(os.path.normpath(here / m))
                j = owner(to) if to.is_dir() and ROOT in to.parents else None
                if j is not None and j != i:
                    edges[i, j] = edges.get((i, j), True) and tools
    i += 1

# ---- where the dots go: springs along the lines, everything else pushes apart ----
rng, n = random.Random(7), len(nodes)
X = [(rng.uniform(-1, 1) * 1.6, rng.uniform(-1, 1)) for _ in range(n)]
STEPS, K = 260, 0.17
for step in range(STEPS):
    F = [[0.0, 0.0] for _ in range(n)]
    for a in range(n):
        ax, ay = X[a]
        for b in range(a):
            dx, dy = ax - X[b][0], ay - X[b][1]
            d2 = dx * dx + dy * dy + 1e-6
            f = K * K / d2
            F[a][0] += dx * f; F[a][1] += dy * f; F[b][0] -= dx * f; F[b][1] -= dy * f
        F[a][0] -= 0.55 * ax / 1.6; F[a][1] -= 0.55 * ay
    for (a, b), tools in edges.items():
        dx, dy = X[a][0] - X[b][0], X[a][1] - X[b][1]
        f = (0.25 if tools else 0.7) * math.hypot(dx, dy) / K * 0.25
        F[a][0] -= dx * f; F[a][1] -= dy * f; F[b][0] += dx * f; F[b][1] += dy * f
    heat = 0.08 * (1 - step / STEPS) + 0.001
    X = [(x + fx / m * min(m * 0.1, heat), y + fy / m * min(m * 0.1, heat))
         for (x, y), (fx, fy) in zip(X, F) for m in [math.hypot(fx, fy) + 1e-9]]


def even(v):
    """Half by place, half by rank: opens up the middle without losing the shape."""
    lo, hi = min(v), max(v)
    rank = {i: r / (len(v) - 1) for r, i in enumerate(sorted(range(len(v)), key=lambda i: (v[i], i)))}
    return [0.5 * (x - lo) / (hi - lo) + 0.5 * rank[i] for i, x in enumerate(v)]


xs, ys = even([p[0] for p in X]), even([p[1] for p in X])
for _ in range(200):  # no two dots on top of each other
    moved = False
    for a in range(n):
        for b in range(a):
            dx, dy = (xs[a] - xs[b]) * 1.6, ys[a] - ys[b]
            d = math.hypot(dx, dy) + 1e-9
            if d < 0.055:
                moved, push = True, (0.055 - d) / 2 / d
                xs[a] += dx * push / 1.6; xs[b] -= dx * push / 1.6; ys[a] += dy * push; ys[b] -= dy * push
    if not moved:
        break
for v in (xs, ys):
    lo, hi = min(v), max(v)
    v[:] = [(x - lo) / (hi - lo) for x in v]

out = [f"D\t{cat.get('updated_at', cat['generated_at'])[:10]}"]
for t, x, y in zip(nodes, xs, ys):
    row = ["N", t["name"], t["group"], f"{x:.4f}", f"{y:.4f}", t["made"], t["folder"].relative_to(ROOT).as_posix(),
           status(t["folder"]), t["words"]]
    out.append("\t".join(s.replace("\t", " ") for s in row))
out += [f"E\t{a}\t{b}\t{'tools' if tools else 'code'}" for (a, b), tools in sorted(edges.items())]
(HERE / "tiles" / "map.tsv").write_bytes(("\n".join(out) + "\n").encode())
print(f"{n} tiles, {len(edges)} lines ({sum(not t for t in edges.values())} in the tile itself)")
