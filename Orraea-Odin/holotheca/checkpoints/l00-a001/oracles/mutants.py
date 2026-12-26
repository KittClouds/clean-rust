"""Plants one bug at a time in a copy of the source and checks that something notices.

    python -B mutants.py <package folder> <work folder> [workers] [part of a name]

Each copy goes through the native tests, then the damage sweep, then a short run of verify_l00.py, and stops at the first
one that fails. A bug nobody notices means a check is missing.
"""
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys

PKG, WORK = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
WORKERS = int(sys.argv[3]) if len(sys.argv) > 3 else 4
ONLY = sys.argv[4] if len(sys.argv) > 4 else ""
TREE, PAGES, STORE, CANON, ROWS = ("crystal/tree.odin", "crystal/pages.odin", "crystal/store.odin", "crystal/canon.odin", "crystal/rows.odin")
WIT, AUDIT, CHRON, FRAMES, FILE = ("witness/witness.odin", "witness/audit.odin", "chronicle/chronicle.odin", "chronicle/frames.odin", "chronicle/file.odin")

BUGS = [
    ("first bound goes stale", TREE, "if at == 0 && (k.hi < n.hi[0]", "if false && (k.hi < n.hi[0]"),
    ("page changed in place", TREE, "page = page_writable(p, n.child[at], until)", "page = n.child[at]"),
    ("list stops at the first leaf", STORE, "if end < to { return }", "return"),
    ("search is off by one", TREE, "int(l <= k.lo)", "int(l < k.lo)"),
    ("merged neighbour is not freed", TREE, "page_drop(p, up.child[at + 1], until)", ""),
    ("pages reused one revision early", PAGES, "list[p.retired_head].until <= oldest", "list[p.retired_head].until <= oldest + 1"),
    ("rollback keeps its pages", STORE, "for i in 0 ..< p.fresh.len { stack_push(&p.free, ([^]u32)(p.fresh.items.base)[i]) }", ""),
    ("rollback gives IDs back", STORE, "s.open, s.log_len, s.log_ops = false, 0, 0", "s.open, s.log_len, s.log_ops, s.issued = false, 0, 0, s.committed.issued"),
    ("commit forgets burned IDs", STORE, "s.working.issued = s.issued", "s.working.issued = max(s.working.issued, s.issued - 1)"),
    ("delete ignores incoming triples", STORE, "([2]Tree{st.forward, st.reverse})", "([2]Tree{st.forward, st.forward})"),
    ("delete ignores use as a relation", STORE, "if row.uses != 0 { return true }", ""),
    ("key found by hash alone", STORE, "row != nil && mem.compare(row_key(s, row), key) == 0", "row != nil"),
    ("reverse set not updated on insert", STORE, "tree_insert(&s.pool, &st.reverse, reverse_key(t), 0, false, st.revision)", ""),
    ("reverse set not updated on delete", STORE, "tree_delete(&s.pool, &st.reverse, reverse_key(t), st.revision)", ""),
    ("use count not lowered", STORE, "row_writable(&s.pool, st, t.r).uses -= 1", ""),
    ("update keeps the old revision", STORE, "row.revision, row.offset, row.payload_len = st.revision,", "row.revision, row.offset, row.payload_len = old.revision,"),
    ("expected revision ignored", STORE, "if expected != 0 && expected != row.revision { return .Stale }\n\treturn update_checked", "return update_checked"),
    ("upsert changes kinds silently", STORE, "if row_get(&s.pool, &s.working, id).kind != kind { return id, false, .Wrong_Kind }", ""),
    ("not enough room asked for", STORE, "pool_can(&s.pool, OP_PAGES)", "pool_can(&s.pool, 1)"),
    ("released snapshot still accepted", STORE, "s.pin_serial[snap.slot] == snap.serial && s.pins[snap.slot] == snap.state.revision + 1", "true"),
    ("snapshot does not hold its pages", STORE, "if pin != 0 { oldest = min(oldest, pin - 1) }", ""),
    ("compaction loses its place", STORE, "\t\tat += bytes\n", "\t\tat += bytes - 1\n"),
    ("last row clears the wrong page", ROWS, "if row.kind != .None { return }", "if row.kind == .Relation { return }"),
    ("rebuild leaks the old indexes", CANON, "for t in old { tree_free(&s.pool, t) }", "_ = old"),
    ("load accepts one key twice", CANON, "if mem.compare(row_key(s, a), row_key(s, b)) == 0 { return .Corrupt }", "_, _ = a, b"),
    ("load accepts dangling objects", CANON, "if row_get(&s.pool, &s.working, t.o) == nil { return .Corrupt }", ""),
    ("log leaves out deletes", STORE, "log_put(s, LOG_DELETE, 0, 0, {u32(id)})", ""),
    ("candidates checked one way only", WIT, "if found != mirrored || (found && !live)", "if (found && !live)"),
    ("missing answers not counted", WIT, "a.missing = total - a.members", "a.missing = 0"),
    ("repeats counted as members", WIT, "{ a.repeated += 1; continue }", "{ a.repeated += 1 }"),
    ("audit skips the reverse set", AUDIT, "{ a.fault = .Reverse_Index; return }", "{ }"),
    ("audit skips the sums", AUDIT, "if triple_sum != st.triple_sum { a.fault = .Triple_Sum; return }", ""),
    ("damage taken for a torn tail", CHRON, "if !options.salvage { return {}, r, .Damaged_Journal }", ""),
    ("frames not chained", FRAMES, "f.digest = sha256(b[:], h[:64], f.payload)", "f.digest = sha256(h[:64], f.payload); _ = b"),
    ("torn bytes stay in the file", CHRON, "!file_cut(db.journal, db.journal_bytes) || !file_flush(db.journal) { return .Io }", "!file_seek(db.journal, u64(len(journal))) { return .Io }"),
    ("journal need not fit the snapshot", CHRON, "if revision == r.snapshot_revision && chain != covered { return {}, r, .Foreign_Journal }\n\t}", "}"),
    ("covered frames applied again", CHRON, "if f.revision > r.snapshot_revision {", "if f.revision >= r.snapshot_revision {"),
    ("frame totals not checked", CHRON, "if s == .Ok && (store.working.records != f.records || store.working.triples != f.triples) { s = .Corrupt }", ""),
    ("burned IDs lost on replay", CHRON, "if s == .Ok { s = crystal.issued_restore(store, f.issued) }", ""),
    ("failed write still commits", CHRON, "\t\tcrystal.rollback(s)\n\t\treturn s.committed.revision, .Io", "\t\tcrystal.publish(s)\n\t\treturn s.committed.revision, .Io"),
    ("old snapshot accepted", CHRON, "if base > r.snapshot_revision { return {}, r, .Stale_Snapshot }", ""),
    ("two writers at once", FILE, "share = 0; how = windows.OPEN_ALWAYS", "share |= windows.FILE_SHARE_WRITE; how = windows.OPEN_ALWAYS"),
    ("snapshot published before it is whole", CHRON, "file_cut(f, size >> 1)\n\t\tfile_close(&f)\n", "file_cut(f, size >> 1)\n\t\tfile_close(&f)\n\t\tfile_publish(names[.New_Snapshot], names[.Snapshot])\n"),
]
CONTROL = ("no change", TREE, "", "")
CAUGHT_BY = ("compiler", "native tests", "damage sweep", "python verifier")


def attempt(job):
    n, (name, file, old, new) = job
    root = os.path.join(WORK, f"m{n:02}")
    shutil.rmtree(root, ignore_errors=True)
    for part in ("src", "tests", "cli", "oracles", "fixtures"):
        shutil.copytree(os.path.join(PKG, part), os.path.join(root, part), ignore=shutil.ignore_patterns("__pycache__"))
    path = os.path.join(root, "src", file)
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    if old:
        if text.count(old) < 1:
            return name, "PATTERN MISSING"
        with open(path, "w", encoding="utf-8", newline="") as f:
            f.write(text.replace(old, new, 1))
    # the native tests write to one fixed folder; give each copy its own
    path = os.path.join(root, "tests", "l00_test.odin")
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    folder = os.path.join(root, "disk").replace("\\", "\\\\")
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text.replace('"C:\\\\orraea-odin-target\\\\holotheca\\\\l00\\\\tests"', f'"{folder}"'))
    exe = os.path.join(root, "holotheca.exe")
    os.makedirs(os.path.join(root, "damage"))
    steps = [
        ("native tests", ["odin", "test", os.path.join(root, "tests"), "-o:speed", "-define:ODIN_TEST_THREADS=2", f"-out:{os.path.join(root, 'test.exe')}"]),
        ("compiler", ["odin", "build", os.path.join(root, "cli"), "-o:speed", f"-out:{exe}"]),
        ("damage sweep", [exe, "damage", os.path.join(root, "damage")]),
        ("python verifier", [sys.executable, "-B", os.path.join(root, "oracles", "verify_l00.py"), exe, os.path.join(root, "oracle"), "1", "700"]),
    ]
    caught = "NOBODY"
    for who, command in steps:
        try:
            p = subprocess.run(command, capture_output=True, timeout=90, cwd=root)
        except subprocess.TimeoutExpired:  # a bug that makes something run for ever is noticed as well
            caught = who + " (ran for ever)"
            break
        if p.returncode != 0:
            # a copy that does not compile says nothing about the checks
            caught = "compiler" if who == "native tests" and b"Finished" not in p.stdout + p.stderr and b"Error:" in p.stdout + p.stderr else who
            break
    shutil.rmtree(root, ignore_errors=True)
    return name, caught


def main():
    os.makedirs(WORK, exist_ok=True)
    jobs = list(enumerate([CONTROL, *(b for b in BUGS if ONLY in b[0])]))
    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        results = list(pool.map(attempt, jobs))
    control = results[0][1]
    results = dict(results[1:])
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
