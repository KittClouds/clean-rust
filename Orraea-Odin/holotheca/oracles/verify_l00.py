"""Compares the native HOLOTHECA L00 with the Python reference.

    python -B verify_l00.py <holotheca.exe> <work folder> [seeds] [operations per trace]

1. Random operation traces in several populations: every result line and every state digest must agree.
2. The files each trace leaves are read by Python alone and must hold the same state.
3. Damaged, forged, swapped and missing files: recovery must give the committed state or refuse by name.
4. Checkpoints cut short at every step, and the program killed while it commits.
A trace that disagrees is cut down to a small one and kept in <work folder>/failures.
"""
import concurrent.futures
import json
import os
import random
import shutil
import struct
import subprocess
import sys

import disk
from reference import Reference, run

EXE = os.path.abspath(sys.argv[1])
WORK = os.path.abspath(sys.argv[2])
SEEDS = int(sys.argv[3]) if len(sys.argv) > 3 else 3
LENGTH = int(sys.argv[4]) if len(sys.argv) > 4 else 3000
LOGICAL = ("max_records", "max_triples", "max_ids")

BASE = dict(keys=400, new=6, update=4, upsert=6, drop=3, link=34, unlink=14, read=24, wrong=4, tx=25, abandon=8, checkpoint=4, reopen=4, payload=24, skew=0.0, hub=0.0, relations=6, options={})
POPULATIONS = {
    "uniform": {},
    "skewed": dict(skew=1.4, relations=12),
    "hub": dict(hub=0.8, link=60, unlink=4, relations=2, keys=900, new=20),
    "churn": dict(keys=30, new=14, drop=14, unlink=30, link=30),
    "repeated_updates": dict(keys=12, update=40, upsert=25, link=8, unlink=4, payload=200),
    "all_keys_collide": dict(options=dict(hash_bits=0), new=14, drop=6, keys=150),
    "few_hash_bits": dict(options=dict(hash_bits=4), new=14, drop=6),
    "tight_limits": dict(options=dict(max_records=40, max_triples=60, max_ids=130), new=14, drop=10, keys=120),
    "bad_arguments": dict(wrong=45),
    "rollback_heavy": dict(abandon=55, tx=8),
    "restart_heavy": dict(checkpoint=25, reopen=35, tx=6),
    "large_payloads": dict(payload=60000, link=10, unlink=4, tx=10),
    "wide": dict(keys=2500, new=40, link=300, unlink=12, drop=0, read=10, tx=250, relations=3),
}
LENGTHS = {"large_payloads": 0.25, "wide": 6}  # as a share of the usual length


class Generator:
    """Writes a trace while the reference runs it, so that most operations hit something."""

    def __init__(self, name, seed, length):
        self.p = {**BASE, **POPULATIONS[name]}
        self.rng = random.Random(f"{name}/{seed}")
        self.ref = Reference(**{k: v for k, v in self.p["options"].items() if k in LOGICAL})
        self.lines, self.expected = [], []
        while len(self.lines) < length:
            self.transaction()

    def emit(self, *fields):
        line = " ".join(map(str, fields))
        self.lines.append(line)
        self.expected.append(f"{len(self.lines)} {self.ref.step(line)}")
        return self.expected[-1].split(" ")[1:]

    def chance(self, percent):
        return self.rng.random() * 100 < percent

    def key(self):
        k = self.rng.randrange(self.p["keys"])
        return (b"k%d" % k + b"." * (k % 9 if k % 50 else 250)).hex()

    def payload(self):
        n = self.rng.choice((0, 1, 8, self.rng.randrange(self.p["payload"] + 1)))
        return self.rng.randbytes(n).hex() or "-"

    def pick(self, kind=None):
        records = self.ref.view().records
        ids = [i for i, r in records.items() if kind in (None, r[0])]
        if not ids or self.chance(self.p["wrong"]):
            return self.rng.choice((0, 1, self.ref.issued, self.ref.issued + 1, 4294967295, 4294967296, self.rng.randrange(1, self.ref.issued + 2)))
        if self.p["skew"]:
            return ids[min(int(self.rng.paretovariate(self.p["skew"])) - 1, len(ids) - 1)]
        return self.rng.choice(ids)

    def triple(self):
        relations = [i for i, r in self.ref.view().records.items() if r[0] == 2][: self.p["relations"]]
        r = self.rng.choice(relations) if relations and not self.chance(self.p["wrong"]) else self.pick()
        return (1 if self.rng.random() < self.p["hub"] else self.pick()), r, self.pick()

    def known_triple(self):
        triples = self.ref.view().triples
        if not triples or self.chance(self.p["wrong"] + 5):
            return self.triple()
        return self.rng.choice(list(triples))

    def revision_of(self, i):
        record = self.ref.view().records.get(i)
        return self.rng.choice((0, 0, record[3], max(record[3] - 1, 0))) if record else self.rng.randrange(3)

    def kind(self):
        if self.chance(self.p["wrong"]):
            return self.rng.choice((0, 3, 9))
        relations = sum(r[0] == 2 for r in self.ref.view().records.values())
        return 2 if relations < self.p["relations"] or self.chance(5) else 1

    def mutate(self):
        p = self.p
        what = self.rng.choices(("new", "update", "upsert", "drop", "link", "unlink", "read"), [p[k] for k in ("new", "update", "upsert", "drop", "link", "unlink", "read")])[0]
        if what == "new":
            key = self.key() if not self.chance(p["wrong"]) else self.rng.choice(("-", "61" * 256))
            self.emit("INSERT_RECORD", self.kind(), key, self.payload())
        elif what == "upsert":
            self.emit("UPSERT_RECORD", self.kind(), self.key(), self.payload())
        elif what == "update":
            i = self.pick()
            same = self.ref.view().records.get(i)
            self.emit("UPDATE_RECORD", i, self.revision_of(i), (same[2].hex() or "-") if same and self.chance(15) else self.payload())
        elif what == "drop":
            i = self.pick()
            if self.chance(70):  # clear the way first, or the delete is almost always refused
                for t in [t for t in self.ref.view().triples if i in t][:40]:
                    self.emit("DELETE_TRIPLE", *t)
            self.emit("DELETE_RECORD", i, self.revision_of(i))
        elif what == "link":
            self.emit("INSERT_TRIPLE", *(self.triple() if self.chance(94) else self.known_triple()))
        elif what == "unlink":
            self.emit("DELETE_TRIPLE", *self.known_triple())
        else:
            self.read()

    def read(self):
        s, r, o = self.known_triple()
        what = self.rng.randrange(9)
        if what == 0:
            self.emit("GET_RECORD", self.pick())
        elif what == 1:
            self.emit("FIND_RECORD", self.key())
        elif what == 2:
            self.emit("HAS_TRIPLE", s, r, o)
        elif what == 3:
            self.emit("HAS_TRIPLE", *self.triple())
        elif what in (4, 5):
            self.emit(*(("FORWARD", s, r) if what == 4 else ("REVERSE", o, r)))
        elif what == 6:
            i = self.pick()
            self.emit("VERIFY_RECORD", i, self.revision_of(i))
        elif what == 7:
            born = self.ref.committed.triples.get((s, r, o), 1)
            self.emit("VERIFY_TRIPLE", s, r, o, self.rng.choice((0, born, born + 1)))
        else:
            truth = [c for (a, b, c) in self.ref.committed.triples if (a, b) == (s, r)]
            asked = [c for c in truth if self.chance(80)] + [self.pick() for _ in range(self.rng.randrange(3))]
            asked += asked[: self.rng.randrange(2)]
            self.rng.shuffle(asked)
            self.emit("VERIFY_ANSWER", s, r, *asked[:300])

    def transaction(self):
        if self.chance(self.p["wrong"]):
            self.mutate()  # outside a transaction
        self.emit("BEGIN")
        for _ in range(self.rng.randrange(2 * self.p["tx"])):
            self.mutate()
        if self.chance(3):
            self.emit(self.rng.choice(("BEGIN", "CHECKPOINT", "STATE_DIGEST", "VERIFY")))  # while one is open
        if self.chance(self.p["reopen"] / 3):
            self.emit("REOPEN")  # the open transaction is lost
        elif self.chance(self.p["abandon"]):
            self.emit("ROLLBACK")
        else:
            self.emit("COMMIT")
        self.emit("STATE_DIGEST")
        for _ in range(self.rng.randrange(4)):
            self.read()
        if self.chance(self.p["checkpoint"]):
            self.emit("CHECKPOINT")
        if self.chance(self.p["reopen"]):
            self.emit("REOPEN")
            self.emit("STATE_DIGEST")
        if self.chance(4):
            self.emit("VERIFY")


def native(folder, lines, options, fresh=True):
    if fresh and os.path.exists(folder):
        shutil.rmtree(folder)
    trace = folder + ".trace"
    with open(trace, "w", encoding="ascii", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    p = subprocess.run([EXE, "trace", folder, trace, *(f"{k}={v}" for k, v in options.items())], capture_output=True, text=True)
    return p.stdout.splitlines(), p.returncode, p.stderr


def shrink(lines, options, folder):
    """Drops whatever can go while the two engines still disagree."""
    logical = {k: v for k, v in options.items() if k in LOGICAL}

    def differs(some):
        return native(folder, some, options)[0] != run(some, **logical)

    step, tries = max(len(lines) // 2, 1), 0
    while step and tries < 400:
        at = 0
        while at < len(lines) and tries < 400:
            shorter = lines[:at] + lines[at + step:]
            tries += 1
            if shorter and differs(shorter):
                lines = shorter
            else:
                at += step
        step //= 2
    return lines


def one_trace(job):
    name, seed, length = job
    g = Generator(name, seed, length)
    options = {"sync": 0, **g.p["options"]}
    folder = os.path.join(WORK, f"{name}-{seed}")
    got, code, errors = native(folder, g.lines, options)
    statuses = {}
    for line, result in zip(g.lines, g.expected):
        k = f"{line.split(' ')[0]} {result.split(' ')[1]}"
        statuses[k] = statuses.get(k, 0) + 1
    result = dict(population=name, seed=seed, operations=len(g.lines), commits=g.ref.committed.revision, records=len(g.ref.committed.records), triples=len(g.ref.committed.triples), statuses=statuses)
    if got != g.expected or code != 0:
        small = shrink(g.lines, options, folder + "-shrink")
        kept = os.path.join(WORK, "failures", f"{name}-{seed}.trace")
        with open(kept, "w", encoding="ascii", newline="\n") as f:
            f.write(f"# options {options}\n" + "\n".join(small) + "\n")
        at = next((i for i, (a, b) in enumerate(zip(got, g.expected)) if a != b), min(len(got), len(g.expected)))
        result["failure"] = f"line {at + 1}: {g.lines[at][:200]} | native {got[at][:200] if at < len(got) else 'nothing'} | reference {g.expected[at][:200]} | kept {kept} | {errors[-300:]}"
        return result
    try:
        on_disk = disk.load(folder)
        if on_disk.digest() != g.ref.committed.digest():
            result["failure"] = "Python reads another state from the files"
    except Exception as e:  # any refusal by the independent reader is a finding
        result["failure"] = f"Python cannot read the files: {e!r}"
    shutil.rmtree(folder, ignore_errors=True)
    os.remove(folder + ".trace")
    return result


class Checks:
    def __init__(self):
        self.done, self.failed = {}, []

    def __call__(self, name, ok, detail=""):
        self.done[name] = self.done.get(name, 0) + 1
        if not ok:
            self.failed.append(f"{name}: {detail}")


def look(folder, **options):
    """Opens a folder and asks for its state. Returns the first status, or the digest line."""
    out, _, err = native(folder, ["STATE_DIGEST", "VERIFY"], options, fresh=False)
    if out and out[0].startswith("0 "):
        return out[0][2:], err
    return (out[0][2:] if len(out) == 2 and out[1].startswith("2 OK") else f"UNSOUND {out}"), err


def recovery_checks(check):
    g = Generator("uniform", "recovery", 700)
    lines = [x for x in g.lines if x not in ("CHECKPOINT", "REOPEN")]
    ref = Reference()
    digests = {0: ref.op_state_digest()}
    for line in lines:
        ref.step(line)
        digests[ref.committed.revision] = ref.op_state_digest()
    half = len(lines) // 2
    while lines[half - 1] != "STATE_DIGEST":
        half += 1
    base = os.path.join(WORK, "recovery")
    native(base, lines[:half], {"sync": 0})
    before = disk.load(base).revision
    # A holds a journal only; B a snapshot and later frames; C an older snapshot of the same history.
    a, b, c = (os.path.join(WORK, n) for n in ("rec-a", "rec-b", "rec-c"))
    for x in (a, b, c):
        shutil.rmtree(x, ignore_errors=True)
    native(a, lines, {"sync": 0})
    native(c, lines[:half] + ["CHECKPOINT"], {"sync": 0})
    native(b, lines[:half] + ["CHECKPOINT"] + lines[half:] + ["CHECKPOINT", "BEGIN", "INSERT_RECORD 1 7a7a7a -", "COMMIT"], {"sync": 0})
    ref.step("BEGIN"), ref.step("INSERT_RECORD 1 7a7a7a -"), ref.step("COMMIT")
    last = ref.committed.revision
    digests[last] = ref.op_state_digest()
    snap, jour = "snapshot.holo", "journal.holo"

    def case(name, source, change, want, **options):
        folder = os.path.join(WORK, "case")
        shutil.rmtree(folder, ignore_errors=True)
        shutil.copytree(source, folder)
        change(folder)
        got, err = look(folder, **options)
        check(name, got == want, f"got {got}, want {want}; {err.strip()[-200:]}")
        return folder

    def edit(file, f):
        def change(folder):
            p = os.path.join(folder, file)
            disk.write(p, f(disk.read(p)))
        return change

    case("untouched journal", a, lambda d: None, digests[last - 1])
    case("untouched snapshot and journal", b, lambda d: None, digests[last])
    data = disk.read(os.path.join(a, jour))
    _, _, items = disk.frames(data)
    rng = random.Random(5)
    # interrupted journal write
    for n in sorted(rng.sample(range(len(items)), 12)):
        at, _, payload = items[n]
        for cut in {at + 1, at + 50, at + 95, at + 96 + len(payload) // 2, at + 95 + len(payload)}:
            folder = case("interrupted journal write", a, edit(jour, lambda d, cut=cut: d[:cut]), digests[n])
        # the unfinished frame is gone from the file, and the next commit takes its place
        out, _, _ = native(folder, ["BEGIN", "INSERT_RECORD 1 7a7a7a -", "COMMIT", "REOPEN", "STATE_DIGEST"], {"sync": 0}, fresh=False)
        check("work continues after an interrupted write", len(out) == 5 and out[3] == f"4 OK {n + 1}" and disk.load(folder).digest() == out[4].split(" ")[-1], out[-2:])
    case("journal cut in its own header", a, edit(jour, lambda d: d[:40]), "DAMAGED_JOURNAL")
    # damage inside finished frames
    for _ in range(25):
        at = rng.randrange(len(data))
        flip = lambda d, at=at: d[:at] + bytes([d[at] ^ (1 << rng.randrange(8))]) + d[at + 1:]
        folder = case("flipped journal bit", a, edit(jour, flip), "DAMAGED_JOURNAL")
        n = sum(1 for start, _, p in items if start + 96 + len(p) <= at)
        if at >= 96:
            got, _ = look(folder, salvage=1)
            check("salvage keeps the frames before the damage", got == digests[n], f"byte {at}: {got}")
    case("zeros after the last frame", a, edit(jour, lambda d: d + bytes(300)), "DAMAGED_JOURNAL")
    # a frame that appears twice
    at, h, p = items[-1]
    case("last frame repeated", a, edit(jour, lambda d: d + h + p), "DAMAGED_JOURNAL")
    at, h, p = items[5]
    case("frame repeated in the middle", a, edit(jour, lambda d: d[:at] + h + p + d[at:]), "DAMAGED_JOURNAL")
    case("repeated frame with repaired checksums", a, edit(jour, lambda d: disk.forge_journal(d + h + p)), "DAMAGED_JOURNAL")
    case("frame missing", a, edit(jour, lambda d: d[:at] + d[at + 96 + len(p):]), "DAMAGED_JOURNAL")
    # a frame with good checksums of its own, taken from another history at the same revision
    twin = os.path.join(WORK, "rec-twin")
    shutil.rmtree(twin, ignore_errors=True)
    native(twin, ["BEGIN", "INSERT_RECORD 1 7a -", "COMMIT"] + lines, {"sync": 0})
    foreign = disk.frames(disk.read(os.path.join(twin, jour)))[2][5]
    case("frame from another database", a, edit(jour, lambda d: d[:at] + foreign[1] + foreign[2] + d[at + 96 + len(p):]), "DAMAGED_JOURNAL")
    # journal written by something else: checksums right, content wrong
    def set_version(b):
        b[8:12] = struct.pack("<I", 2)
    case("journal of another format", a, edit(jour, lambda d: disk.forge_journal(d, header=set_version)), "UNSUPPORTED_FORMAT")
    case("forged journal, nothing changed", a, edit(jour, disk.forge_journal), digests[last - 1])
    def wrong_total(n, h, payload):
        if n == 3:
            h[40:48] = struct.pack("<Q", struct.unpack("<Q", h[40:48])[0] + 1)
    case("frame with wrong totals", a, edit(jour, lambda d: disk.forge_journal(d, frame=wrong_total)), "BROKEN_LOG")
    case("frame with half its operations", a, edit(jour, lambda d: disk.forge_journal(d, frame=lambda n, h, p: p[: len(p) // 2] if n == 4 else p)), "BROKEN_LOG")
    # snapshots
    good = disk.read(os.path.join(b, snap))
    for cut in sorted({0, 1, 143, 304, len(good) // 2, len(good) - 33, len(good) - 1}):
        case("truncated snapshot", b, edit(snap, lambda d, cut=cut: d[:cut]), "DAMAGED_SNAPSHOT")
    case("snapshot with a byte added", b, edit(snap, lambda d: d + b"\0"), "DAMAGED_SNAPSHOT")
    for _ in range(25):
        at = rng.randrange(len(good))
        case("flipped snapshot bit", b, edit(snap, lambda d, at=at: d[:at] + bytes([d[at] ^ (1 << rng.randrange(8))]) + d[at + 1:]), "DAMAGED_SNAPSHOT")
    case("snapshot of another format", b, edit(snap, lambda d: disk.reseal_snapshot(d[:8] + struct.pack("<I", 2) + d[12:])), "UNSUPPORTED_FORMAT")
    case("snapshot resealed, nothing changed", b, edit(snap, disk.reseal_snapshot), digests[last])
    case("snapshot with a forged revision", b, edit(snap, lambda d: disk.reseal_snapshot(d[:160] + struct.pack("<Q", last + 5) + d[168:])), "DAMAGED_SNAPSHOT")
    # files that do not belong together
    case("snapshot older than the journal", b, lambda d: shutil.copy(os.path.join(c, snap), d), "STALE_SNAPSHOT")
    other = os.path.join(WORK, "rec-other")
    shutil.rmtree(other, ignore_errors=True)
    history = ["BEGIN", "INSERT_RECORD 1 61 -", "COMMIT", "BEGIN", "UPDATE_RECORD 1 0 62", "COMMIT"] + ["BEGIN", "UPDATE_RECORD 1 0 63", "COMMIT", "BEGIN", "UPDATE_RECORD 1 0 64", "COMMIT"] * 200
    native(other, history, {"sync": 0})
    case("journal of another database", b, lambda d: shutil.copy(os.path.join(other, jour), d), "FOREIGN_JOURNAL")
    case("snapshot gone", b, lambda d: os.remove(os.path.join(d, snap)), "MISSING_FILE")
    case("journal gone", b, lambda d: os.remove(os.path.join(d, jour)), "MISSING_FILE")
    got, _ = look(os.path.join(WORK, "no-such-folder"), create=0)
    check("no database there", got == "NOT_FOUND", got)
    # the last checkpoint published its snapshot but not its journal: the old journal covers the snapshot
    case("snapshot newer than the journal", a, lambda d: shutil.copy(os.path.join(c, snap), d), digests[last - 1])
    # checkpoints cut short, then work goes on
    for stop in range(1, 6):
        folder = os.path.join(WORK, "case")
        shutil.rmtree(folder, ignore_errors=True)
        out, _, _ = native(folder, lines[:half] + ["CHECKPOINT"], {"sync": 0, "stop": stop})
        first_run = out == ["0 FAILED"]  # stops 4 and 5 also cut the very first journal short
        want = digests[0] if first_run else digests[before]
        got, err = look(folder)
        check("checkpoint cut short", got == want, f"stop {stop}: {got}; {err}")
        if first_run:
            native(folder, lines[:half], {"sync": 0}, fresh=False)
            out, _, _ = native(folder, ["CHECKPOINT"], {"sync": 0, "stop": stop}, fresh=False)
            got, err = look(folder)
            check("checkpoint cut short", got == digests[before], f"stop {stop}, second run: {out} {got}; {err}")
        native(folder, lines[half:], {"sync": 0}, fresh=False)
        got, err = look(folder)
        # IDs burned by rollbacks before the restart are issued again, so compare with a reference that restarted too
        again = Reference()
        for line in lines[:half] + ["REOPEN"] + lines[half:]:
            again.step(line)
        check("work continues after a cut checkpoint", got == again.op_state_digest(), f"stop {stop}: {got}")


def kill_checks(check, rounds):
    """Kills the program while it commits. Every commit it reported must be there afterwards."""
    lines, ref = [], Reference()
    digests = {0: ref.op_state_digest()}
    rng = random.Random(11)
    for n in range(1500):
        block = ["BEGIN", f"UPSERT_RECORD {2 if n == 0 else 1} {(b'n%d' % (n % 90)).hex()} {rng.randbytes(rng.randrange(1, 900)).hex()}"]
        if n > 2:
            block.append(f"INSERT_TRIPLE {rng.randrange(1, min(n, 80) + 1)} 1 {rng.randrange(1, min(n, 80) + 1)}")
        block.append("COMMIT")
        if n % 97 == 50:
            block.append("CHECKPOINT")
        for line in block:
            ref.step(line)
        digests[ref.committed.revision] = ref.op_state_digest()
        lines += block
    trace = os.path.join(WORK, "commits.trace")
    with open(trace, "w", encoding="ascii", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    survived = []
    for n in range(rounds):
        folder = os.path.join(WORK, "kill")
        shutil.rmtree(folder, ignore_errors=True)
        p = subprocess.Popen([EXE, "trace", folder, trace], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        stop_after, seen, told = rng.randrange(1, 900), 0, 0
        for line in p.stdout:
            number, status, *rest = line.split()
            if lines[int(number) - 1] == "COMMIT":
                seen, told = seen + 1, int(rest[0])
                if seen >= stop_after:
                    break
        p.kill()
        for line in p.stdout:  # what it had already said before it died
            parts = line.split()
            if len(parts) == 3 and lines[int(parts[0]) - 1] == "COMMIT" and line.endswith("\n"):
                told = int(parts[2])
        p.wait()
        got, err = look(folder)
        revision = int(got.split()[1]) if got.startswith("OK ") else -1
        check("killed while committing", 0 < told <= revision < ref.committed.revision and got == digests.get(revision), f"told {told}, got {got}; {err}")
        survived.append((told, revision))
    p1 = subprocess.Popen([EXE, "trace", os.path.join(WORK, "kill"), trace], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    p1.stdout.readline()
    got, _ = look(os.path.join(WORK, "kill"))
    p1.kill()
    p1.stdout.close()
    p1.wait()
    check("second program is refused", got == "LOCKED", got)
    return survived


def fixture_checks(check):
    folder = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "fixtures")
    for name in sorted(x for x in os.listdir(folder) if x.endswith(".trace")):
        lines = open(os.path.join(folder, name), encoding="ascii").read().splitlines()
        want = open(os.path.join(folder, name[:-6] + ".expected"), encoding="ascii").read().splitlines()
        options = dict(x.split("=") for x in lines[0].split()[2:]) if lines[0].startswith("# options") else {}
        got = native(os.path.join(WORK, "fixture"), lines, options)[0]
        check("fixture, native", got == want, name)
        check("fixture, reference", run(lines, **{k: int(v) for k, v in options.items() if k in LOGICAL}) == want, name)


def main():
    shutil.rmtree(WORK, ignore_errors=True)
    os.makedirs(os.path.join(WORK, "failures"))
    jobs = [(name, seed, int(LENGTH * LENGTHS.get(name, 1))) for name in POPULATIONS for seed in range(SEEDS)]
    jobs.sort(key=lambda j: -j[2])
    with concurrent.futures.ProcessPoolExecutor(max_workers=max(2, (os.cpu_count() or 4) // 2)) as pool:
        results = list(pool.map(one_trace, jobs))
    check = Checks()
    empty = os.path.join(WORK, "empty")
    want = run(["STATE_DIGEST", "VERIFY", "CHECKPOINT", "REOPEN", "STATE_DIGEST", "GET_RECORD 1", "FORWARD 1 1", "BEGIN", "COMMIT", "VERIFY"])
    check("empty database", native(empty, ["STATE_DIGEST", "VERIFY", "CHECKPOINT", "REOPEN", "STATE_DIGEST", "GET_RECORD 1", "FORWARD 1 1", "BEGIN", "COMMIT", "VERIFY"], {})[0] == want, "")
    fixture_checks(check)
    recovery_checks(check)
    survived = kill_checks(check, 12)
    statuses = {}
    for r in results:
        for k, v in r.pop("statuses").items():
            statuses[k] = statuses.get(k, 0) + v
    failures = [f"{r['population']}-{r['seed']}: {r['failure']}" for r in results if "failure" in r] + check.failed
    report = dict(traces=results, operations=sum(r["operations"] for r in results), digests_compared=statuses.get("STATE_DIGEST OK", 0), statuses=dict(sorted(statuses.items())),
                  checks=check.done, killed_told_found=survived, failures=failures)
    with open(os.path.join(WORK, "ORACLE.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(report, f, indent=1)
        f.write("\n")
    for f in failures:
        print("FAILED", f[:900])
    print(f"traces={len(results)} operations={report['operations']} digests={report['digests_compared']} result_kinds={len(statuses)} recovery_checks={sum(check.done.values())} failures={len(failures)}")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
