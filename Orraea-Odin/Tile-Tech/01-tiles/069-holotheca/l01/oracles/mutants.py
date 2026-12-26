"""Plants one bug at a time in a copy of TIDEMARK and checks that the native tests or check_tidemark.py notice.

    python -B mutants.py <l01 folder> <work folder> [workers] [part of a name]
"""
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys

PKG, WORK = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
WORKERS = int(sys.argv[3]) if len(sys.argv) > 3 else 5
ONLY = sys.argv[4] if len(sys.argv) > 4 else ""
TIDE, FEED, AUD = "tidemark.odin", "feed.odin", "audition.odin"

BUGS = [
    ("collecting starts after the build", TIDE, "if b.phase != .Checking && !feed_push", "if b.phase == .Catching_Up && !feed_push"),
    ("pin kept while catching up", TIDE, "		crystal.unpin(&l.db.store, &l.snap)\n		l.holding = false\n		b.at", "		b.at"),
    ("pin kept after a failure", TIDE, "if l.holding { crystal.unpin(&l.db.store, &l.snap) }", ""),
    ("feed not emptied after a failure", TIDE, "	feed_clear(&l.feed)\n	l.turn = -1", "	l.turn = -1"),
    ("removals added when live", TIDE, "links^ += u64(by) // wraps for -1", "links^ += 1; _ = by"),
    ("removals counted as links when catching up", TIDE, "b.links += u64(by)", "b.links += 1"),
    ("mark not moved by a commit", TIDE, "		b.at = l.seen\n", ""),
    ("mark not moved when catching up", TIDE, "			b.at = mark\n", "			_ = mark\n"),
    ("mark of the build taken from now", TIDE, "b.at, b.phase = l.base, .Catching_Up", "b.at, b.phase = l.seen, .Catching_Up"),
    ("check says it checked now", TIDE, "b.tries, b.why = l.base, true", "b.tries, b.why = l.seen, true"),
    ("bank not updated while it is checked", TIDE, "(b.phase != .Live && b.phase != .Checking)", "(b.phase != .Live)"),
    ("published before the check", TIDE, "b.at, b.phase = l.base, .Catching_Up", "b.at, b.phase, b.published = l.base, .Catching_Up, true"),
    ("check compares nothing", TIDE, "if l.frozen_links != l.fresh_links || mem.compare(l.frozen[:size], l.fresh[:size]) != 0 {", "if size < 0 {"),
    ("check compares with the bank as it is now", TIDE, "mem.compare(l.frozen[:size], l.fresh[:size])", "mem.compare(b.bytes, l.fresh[:size])"),
    ("second bank not emptied", TIDE, "	mem.zero_slice(l.fresh)\n", ""),
    ("count not compared", TIDE, "	l.fresh_links = 0\n", ""),
    ("missed commits not noticed", TIDE, "	if current == l.seen { return }\n", "	if true { return }\n"),
    ("missed commits noticed by number only", TIDE, "	if current == l.seen { return }\n", "	if current.revision == l.seen.revision { return }\n"),
    ("missed commit before a commit", TIDE, "(revision: u64, status: chronicle.Status) {\n	sync(l)\n", "(revision: u64, status: chronicle.Status) {\n"),
    ("live banks kept after a missed commit", TIDE, "		empty(&b)\n		b.phase, b.why = .Waiting, .Missed_Commit", "		b.why = .Missed_Commit"),
    ("published bank blamed for a missed commit", TIDE, "if b.published { let_go(l); b.phase = .Live } else { fail(l, .Missed_Commit) }", "b.published = false; fail(l, .Missed_Commit)"),
    ("bytes left over from the last attempt", TIDE, "	mem.zero_slice(b.bytes)\n", ""),
    ("count left over from the last attempt", TIDE, "	b.links, b.at, b.checked, b.published, b.recheck = 0,", "	b.links, b.at, b.checked, b.published, b.recheck = b.links,"),
    ("failed commit reaches the banks", TIDE, "	if status != .Ok { return }\n	l.seen", "	if status == .No_Transaction { return }\n	l.seen"),
    ("old pin never let go", TIDE, "revision - l.base.revision > l.options.max_held", "false"),
    ("old pin let go too early", TIDE, "revision - l.base.revision > l.options.max_held", "revision - l.base.revision >= l.options.max_held"),
    ("tries for ever", TIDE, "b.tries >= l.options.max_tries ? .Given_Up", "false ? .Given_Up"),
    ("tries again after a difference", TIDE, "why == .Difference || b.tries", "b.tries"),
    ("difference in a later check forgiven", TIDE, "if b.published && why != .Difference {", "if b.published {"),
    ("tries never forgotten", TIDE, "true, .Live, 0, .None", "true, .Live, b.tries, .None"),
    ("lost pin not noticed", TIDE, "if l.holding && !crystal.pinned(&l.db.store, &l.snap) { fail(l, .Pin_Lost); return .Working }", ""),
    ("answers during a transaction", TIDE, "	if l.db.store.open { return {}, .Transaction_Open }\n", ""),
    ("answers when behind", TIDE, "	if v.at != now(l.db) { return {}, .Behind }\n", ""),
    ("answers before it is published", TIDE, "	if !b.published { return {}, .Not_Ready }\n	if b.maker", "	if b.maker"),
    ("answers when overfull", TIDE, "b.links > b.maker.most { return {}, .Overfull }", "b.links > b.maker.most + 1 { return {}, .Overfull }"),
    ("old handle still works", TIDE, "h.slot >= len(l.banks) || l.banks[h.slot].serial != h.serial", "h.slot >= len(l.banks)"),
    ("drop forgets the turn", TIDE, "	if l.turn == h.slot { let_go(l) }\n", ""),
    ("scratch loses a check under way", TIDE, "		copy(more, old^)\n", ""),
    ("only the first bank gets a turn", TIDE, "l.last + 1 < len(l.banks) ? l.last + 1 : 0", "0"),
    ("bank takes links it should not", TIDE, "	if m.takes != nil && !m.takes(m.user, t) { return }\n", ""),
    ("feed takes links it should not", FEED, "if m.takes == nil || m.takes(m.user, t) {", "if m != nil {"),
    ("feed overwrites itself", FEED, "return f.tail + cells - f.head <= f.cells &&", "return"),
    ("feed full one cell early", FEED, "f.tail + cells - f.head <= f.cells", "f.tail + cells - f.head < f.cells"),
    ("removal read as an addition", FEED, "b[0] == crystal.LOG_ADD ? 1 : -1", "1"),
    ("record names not stepped over", FEED, "12 + int(b[2]) + int(crystal.get32(b, 8))", "12 + int(crystal.get32(b, 8))"),
    ("half of the digest lost", FEED, "chain[0], chain[1]", "chain[0], chain[0]"),
    ("empty commit not collected", FEED, "	chain := transmute", "	if f.tail == heading + 3 { f.tail = heading; return true }\n	chain := transmute"),
    ("retry used up by an old miss", TIDE, "	sync(l) // a commit missed before this call must not use up the new attempt\n", ""),
    ("audition misses full counters", AUD, "	if !same(a, b) { return .Fills_Up }\n", ""),
    ("audition misses order", AUD, "	if !same(a, b) { return .Depends_On_Order }\n", ""),
]
CONTROL = ("no change", TIDE, "", "")


def attempt(job):
    n, (name, file, old, new) = job
    root = os.path.join(WORK, f"m{n:02}")
    shutil.rmtree(root, ignore_errors=True)
    here = os.path.join(root, "l01")
    shutil.copytree(os.path.join(PKG, "..", "src"), os.path.join(root, "src"))
    for part in ("tidemark", "standin", "tests", "cli", "oracles"):
        shutil.copytree(os.path.join(PKG, part), os.path.join(here, part), ignore=shutil.ignore_patterns("__pycache__"))
    changes = [(os.path.join(here, "tests", "tidemark_test.odin"), '"C:\\\\orraea-odin-target\\\\holotheca\\\\l01\\\\tests"', '"' + os.path.join(root, "disk").replace("\\", "\\\\") + '"')]
    if old:
        changes.append((os.path.join(here, "tidemark", file), old, new))
    for path, a, b in changes:
        with open(path, encoding="utf-8", newline="") as f:
            text = f.read()
        if text.count(a) < 1:
            return name, "PATTERN MISSING"
        with open(path, "w", encoding="utf-8", newline="") as f:
            f.write(text.replace(a, b, 1))
    exe, test = os.path.join(root, "tidemark.exe"), os.path.join(root, "test.exe")
    steps = [
        # the test program is started directly: ending `odin test` would leave a test that runs for ever behind
        ("compiler", ["odin", "build", os.path.join(here, "tests"), "-build-mode:test", "-o:speed", "-define:ODIN_TEST_THREADS=4", f"-out:{test}"]),
        ("native tests", [test]),
        ("compiler", ["odin", "build", os.path.join(here, "cli"), "-o:speed", f"-out:{exe}"]),
        ("python check", [sys.executable, "-B", os.path.join(here, "oracles", "check_tidemark.py"), exe, os.path.join(root, "check"), "24", "2500"]),
    ]
    caught = "NOBODY"
    for who, command in steps:
        try:
            p = subprocess.run(command, capture_output=True, timeout=40, cwd=root)
        except subprocess.TimeoutExpired:  # a bug that makes something run for ever is noticed as well
            caught = who + " (ran for ever)"
            break
        if p.returncode != 0:
            caught = who
            break
    shutil.rmtree(root, ignore_errors=True)
    return name, caught


def main():
    os.makedirs(WORK, exist_ok=True)
    jobs = list(enumerate([CONTROL, *(b for b in BUGS if ONLY in b[0])]))
    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        results = list(pool.map(attempt, jobs))
    control, results = results[0][1], dict(results[1:])
    missed = [k for k, v in results.items() if v in ("NOBODY", "PATTERN MISSING", "compiler")]
    with open(os.path.join(WORK, "MUTANTS.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(dict(planted=len(results), caught=len(results) - len(missed), complete=not ONLY, control_clean=control == "NOBODY", missed=missed, caught_by=results), f, indent=1)
        f.write("\n")
    for k, v in results.items():
        print(f"{v:<28} {k}")
    print(f"planted={len(results)} caught={len(results) - len(missed)} control={control}")
    return 1 if missed or control != "NOBODY" else 0


if __name__ == "__main__":
    sys.exit(main())
