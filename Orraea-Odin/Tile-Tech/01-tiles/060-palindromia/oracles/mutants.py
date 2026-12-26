"""Breaks a copy of the package in one place at a time and records which check notices.
Usage: python -I -B mutants.py    Results: C:/orraea-odin-target/palindromia/mutants/MUTANTS.json"""
import json, os, re, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

PKG = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = "C:/orraea-odin-target/palindromia/mutants"
FLAGS = ["-o:speed", "-microarch:native"]
E, C, R, S, T = ("src/pal_%s.odin" % n for n in ("engine", "codec", "retrodict", "store", "types"))
MUTANTS = [
    ("control", E, "", ""),
    ("hpp_collision_test", E, "m2 := (a ~ b) & ~(a ~ d) & ~(b ~ c)", "m2 := (a ~ b) & ~(a ~ d)"),
    ("odd_gather_wrong_way", E, "p[3], row_rot_r1(p[2])", "p[3], row_rot_l1(p[2])"),
    ("reverse_phase", E, "t_end & 1 == 1 { p = step_even", "t_end & 1 == 0 { p = step_even"),
    ("feistel_or_to_and", E, "b1 := b ~ (c | a1)", "b1 := b ~ (c & a1)"),
    ("momentum_sign", E, "{ px, py = -px, -py }", "{ px, py = -px, py }"),
    ("origin_table_entry", T, "{1, 14, 91, 364, 1001,", "{1, 14, 91, 365, 1001,"),
    ("receipt_field_uncovered", T, "if i != 2 { h", "if i > 2 { h"),
    ("tie_accepted", C, "accepted := n.ties == 1 && ", "accepted := "),
    ("radius_off_by_one", C, "n.dist <= int(radius)", "n.dist < int(radius)"),
    ("ties_not_counted", C, "n.ties += 1", "n.ties += 0"),
    ("census_skips_equal_rows", C, "if low > c.d_min ||", "if low >= c.d_min ||"),
    ("shortcut_wrong_index", C, "n = {0, 1, index}", "n = {0, 1, index ~ 1}"),
    ("bch_row_bit", C, None, None),
    ("worst_question", R, "worst := max(out.ones[j]", "worst := min(out.ones[j]"),
    ("vault_ignored", R, "if origin & ~vault_mask == {} && ", "if "),
    ("critters_odd_mass", R, "final = 256 - final", "final = final"),
    ("checksum_ignored", S, "+ i] != b {", "+ i] != b && false {"),
    ("vault_not_chained", E, ".OK_EVOLVED, planes_digest(vault_mask))", ".OK_EVOLVED, 0)"),
    ("replay_ignored", S, "if again != r { return false }", "if again != r { }"),
]


def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True).returncode


def trial(m):
    name, path, old, new = m
    d = f"{OUT}/{name}"
    for sub in ("src", "tests", "cli"):
        shutil.copytree(f"{PKG}/{sub}", f"{d}/{sub}")
    text = open(f"{d}/{path}", encoding="utf-8").read()
    if old is None:
        row = text.rindex("0x")
        changed = text[:row + 17] + ("0" if text[row + 17] != "0" else "1") + text[row + 18:]
    else:
        assert old == "" or text.count(old) == 1, name
        changed = text.replace(old, new) if old else text
    open(f"{d}/{path}", "w", encoding="utf-8", newline="\n").write(changed)
    r = {"name": name}
    r["tests"] = run(["odin", "test", f"{d}/tests", *FLAGS, f"-out:{d}/t.exe"]) != 0
    if run(["odin", "build", f"{d}/cli", *FLAGS, f"-out:{d}/c.exe"]):
        return r | {"cli": "does not build", "oracle": "not run"}
    r["cli"] = run([f"{d}/c.exe", "--out-dir", f"{d}/run"]) != 0
    r["oracle"] = run([sys.executable, "-I", "-B", f"{PKG}/oracles/verify_pal.py", f"{d}/run"]) != 0
    return r


if __name__ == "__main__":
    shutil.rmtree(OUT, ignore_errors=True)
    with ThreadPoolExecutor(3) as pool:
        rows = list(pool.map(trial, MUTANTS))
    broken = [r for r in rows if r["name"] != "control"]
    missed = [r["name"] for r in broken if not (r["tests"] or r["cli"] or r["oracle"])]
    clean = not any(rows[0][k] for k in ("tests", "cli", "oracle"))
    json.dump(dict(rows=rows, control_clean=clean, breakages=len(broken), caught=len(broken) - len(missed), missed=missed), open(f"{OUT}/MUTANTS.json", "w"), indent=1)
    for r in rows:
        print(f"{r['name']:<26} tests={r['tests']!s:<6} cli={r['cli']!s:<6} oracle={r['oracle']}")
    print(f"PAL_MUTANTS control_clean={clean} caught={len(broken) - len(missed)}/{len(broken)} missed={missed}")
    sys.exit(0 if clean and not missed else 1)
