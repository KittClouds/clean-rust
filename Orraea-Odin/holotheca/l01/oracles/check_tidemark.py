"""Checks TIDEMARK against a second account of the same work.

    python -B check_tidemark.py <tidemark.exe> <work folder> [seeds] [lines]

Writes random scripts, runs them, and after every line works out from SEMANTICS.md alone: the revision, the journal digest,
which banks may answer, and every byte of the banks that do. Nothing here calls the native engine except to run the script.
"""
import concurrent.futures
import hashlib
import os
import random
import struct
import subprocess
import sys

EXE, WORK = sys.argv[1:3]
SEEDS = int(sys.argv[3]) if len(sys.argv) > 3 else 96
LINES = int(sys.argv[4]) if len(sys.argv) > 4 else 2500
M = (1 << 64) - 1


def sha(*parts):
    return hashlib.sha256(b"".join(parts)).digest()


def mix(z):
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
    return z ^ (z >> 31)


def fold(h, v):
    return mix(((h ^ v) + 0x9E3779B97F4A7C15) & M)


class Bank:
    def __init__(self, bits, relation, most):
        self.bits, self.relation, self.most, self.places, self.cache = bits, relation, most, {}, {}

    def expect(self, links, key):
        """(count, digest of the bytes) of the bank for this set of links."""
        if key not in self.cache:
            cells, count = [0] * (4 << self.bits), 0
            for link in links:
                if self.relation and link[1] != self.relation:
                    continue
                count += 1
                if link not in self.places:
                    s, r, o = link
                    base = fold(s << 32 | r, o)
                    self.places[link] = [(row << self.bits) + (fold(base, row) >> (64 - self.bits)) for row in range(4)]
                for at in self.places[link]:
                    cells[at] += 1
            self.cache[key] = count, sha(struct.pack(f"<{len(cells)}I", *cells)).hex()[:16]
        return self.cache[key]


class Model:
    """The database as sets, and its journal digest."""

    def __init__(self):
        self.revision, self.chain, self.issued = 0, sha(b"HOLOTHECA L00 empty database"), 0
        self.saved = 0  # of issued: what the last commit wrote down
        self.records, self.links, self.open, self.log, self.ops = {}, set(), None, b"", 0
        self.states = {(0, self.chain.hex()[:16]): frozenset()}

    def now(self):
        return self.revision, self.chain.hex()[:16]

    def begin(self):
        self.open, self.log, self.ops = (dict(self.records), set(self.links)), b"", 0

    def put(self, log):
        self.log += log
        self.ops += 1

    def commit(self):
        if self.ops:
            self.revision += 1
            head = struct.pack("<8sIIQIIQQQ", b"HOLOFR01", 1, self.ops, self.revision, self.issued, 0, len(self.log), len(self.records), len(self.links))
            self.chain = sha(self.chain, head, sha(head)[:8], self.log)
            self.states[self.now()] = frozenset(self.links)
            self.saved = self.issued
        self.open = None

    def rollback(self):
        self.records, self.links = self.open
        self.open = None


def script(rng, bits):
    """Yields lines; the model is moved along with them, so that the lines make sense."""
    m = Model()
    yielded = 0

    def link():
        ids = list(m.records)
        relations = [i for i, k in m.records.items() if k == 2]
        return rng.choice(ids[:40]), rng.choice(relations[:6]), rng.choice(ids[:40])

    yield m, "B"
    m.begin()
    for i in range(24):
        kind = "L" if i % 8 == 7 else "E"
        yield m, f"{kind} r{i}"
    for n in range(3):
        yield m, f"BANK {bits[n]} {[0, 8, 16][n]} {[0, 0, 12][n]}"
    yield m, "C"
    while yielded < LINES:
        roll = rng.random()
        if roll < 0.42:
            yield m, f"P {rng.choice([0, 1, 3, 10, 40, 200])}"
        elif roll < 0.45:
            yield m, "K"
        elif roll < 0.47:
            yield m, f"V {rng.randrange(3)}"
        elif roll < 0.49:
            yield m, f"T {rng.randrange(3)}"
        elif roll < 0.493:
            yield m, "O"
        elif roll < 0.51:
            yield m, "S"
        else:
            yield m, "B"
            for _ in range(rng.choice([0, 1, 1, 2, 5, 12, 40])):
                what = rng.random()
                if what < 0.08:
                    yielded += 1
                    yield m, f"{'EEEL'[rng.randrange(4)]} n{yielded}-{rng.randrange(10**9)}"
                elif what < 0.12:
                    yield m, f"D {rng.choice([i for i in m.records if i not in (8, 16, 24)])}"
                elif what < 0.14:
                    yield m, f"P {rng.randrange(30)}"
                elif m.links and rng.random() < min(0.9, len(m.links) / 150):
                    yield m, "- %d %d %d" % rng.choice(sorted(m.links))
                else:
                    yield m, "+ %d %d %d" % link()
                yielded += 1
            end = rng.random()
            yield m, "R" if end < 0.1 else "X" if end < 0.13 else "C"
        yielded += 1
    for i in range(3):
        yield m, f"T {i}"
    yield m, "S"


def apply(m, line, banks):
    """Moves the model over one line and returns the status it should have, or None where the phase decides."""
    op, *a = line.split()
    if op == "BANK":
        banks.append(Bank(*map(int, a)))
        return "Ok"
    if op == "B":
        m.begin()
        return "Ok"
    if op in "CX":
        status = "Ok" if m.ops else "Unchanged"
        m.commit()
        return status
    if op == "R":
        m.rollback()
        return "Ok"
    if op in "EL":
        m.issued += 1
        m.records[m.issued] = 1 if op == "E" else 2
        key = a[0].encode()
        m.put(struct.pack("<BBBBII", 1, m.records[m.issued], len(key), 0, m.issued, 0) + key)
        return "Ok"
    if op == "D":
        i = int(a[0])
        if any(i in t for t in m.links):
            return "In_Use"
        del m.records[i]
        m.put(struct.pack("<BBBBI", 3, 0, 0, 0, i))
        return "Ok"
    if op in "+-":
        t = tuple(map(int, a))
        if op == "+":
            if t in m.links:
                return "Exists"
            m.links.add(t)
        else:
            m.links.remove(t)
        m.put(struct.pack("<BBBBIII", 4 if op == "+" else 5, 0, 0, 0, *t))
        return "Ok"
    if op == "O":  # IDs that only rolled-back transactions used are given out again after this
        m.issued = m.saved
    return "Ok" if op in "OSK" else None


def run(seed):
    rng = random.Random(seed)
    folder = os.path.join(WORK, f"s{seed}")
    os.makedirs(folder, exist_ok=True)
    for name in ("snapshot.holo", "journal.holo", "lock.holo", "snapshot.new", "journal.new"):
        if os.path.exists(os.path.join(folder, name)):
            os.remove(os.path.join(folder, name))
    bits = [rng.randrange(3, 9) for _ in range(3)]
    options = [rng.choice([1024, 4096, 65536]), rng.choice([3, 20, 1000]), rng.choice([1, 3, 1000])]
    lines, want, banks = [], [], []
    for m, line in script(rng, bits):
        status = apply(m, line, banks)
        lines.append(line)
        want.append((status, m.now(), m.open is not None))
    path = os.path.join(folder, "script.txt")
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    done = subprocess.run([EXE, folder, path, *map(str, options)], capture_output=True, text=True, timeout=300)
    out = done.stdout.splitlines()
    count = dict(lines=len(lines), current=0, stated_only=0, refused=0, overfull=0, bytes_compared=0, given_up=0, bad=[])

    def bad(n, text):
        count["bad"].append(f"seed {seed} line {n + 1} {lines[n]!r}: {text}")

    if done.returncode or len(out) != len(lines):
        bad(len(out) - 1, f"exit {done.returncode}, {len(out)} of {len(lines)} lines: {done.stderr[:300]}")
        return count
    past, missed = {(0, sha(b"HOLOTHECA L00 empty database").hex()[:16])}, False
    for n, (text, (status, now, is_open)) in enumerate(zip(out, want)):
        past.add(now)
        head, *each = text.split(" | ")
        s, revision, chain = head.split()
        op = lines[n].split()[0]
        if status and s != status:
            bad(n, f"status {s}, not {status}")
        if (int(revision), chain) != now:
            bad(n, f"state {revision} {chain}, not {now}")
        missed = (missed or (op == "X" and status == "Ok")) and op not in "CPSO"
        for bank, t in zip(banks, each):
            f = t.split()
            phase, current, stated, links = *f[:3], int(f[3])
            count["given_up"] += phase == "Given_Up"
            if stated != "Ok":
                if current != stated or stated not in ("Not_Ready", "Overfull"):
                    bad(n, f"{current} and {stated}")
                if stated == "Overfull" and not 0 < bank.most < links:
                    bad(n, "overfull without cause")
                if stated == "Not_Ready" and phase == "Live":
                    bad(n, "live but not ready")
                count["overfull" if stated == "Overfull" else "refused"] += 1
                continue
            if len(f) != 9:
                bad(n, "two answers")
                continue
            at, checked = (int(f[4]), f[5]), (int(f[6]), f[7])
            if at not in past or checked not in past or checked[0] > at[0]:
                bad(n, f"marks {at} {checked}")
                continue
            should = "Transaction_Open" if is_open else "Ok" if at == now else "Behind"
            if current != should:
                bad(n, f"{current}, not {should}")
            if at != now and not missed:
                bad(n, "behind although nothing was missed")
            if bank.most and links > bank.most:
                bad(n, "answers although overfull")
            if (links, f[8]) != bank.expect(m.states[at], at):
                bad(n, f"bytes or count differ at {at}")
            count["bytes_compared"] += 1
            count["current" if current == "Ok" else "stated_only"] += 1
    for bank, t in zip(banks, out[-1].split(" | ")[1:]):
        f = t.split()
        if f[0] != "Live" or f[1] != ("Overfull" if bank.most and bank.expect(m.links, now)[0] > bank.most else "Ok"):
            bad(len(lines) - 1, f"not live at the end: {t}")
    return count


def main():
    os.makedirs(WORK, exist_ok=True)
    with concurrent.futures.ProcessPoolExecutor(min(6, os.cpu_count() or 1)) as pool:
        results = list(pool.map(run, range(1, SEEDS + 1)))
    total = {k: sum(r[k] for r in results) for k in results[0] if k != "bad"}
    failures = [b for r in results for b in r["bad"]]
    for b in failures[:20]:
        print(b)
    # a check that never saw a case has not checked it
    thin = [k for k in ("current", "stated_only", "refused", "overfull", "given_up") if total[k] == 0]
    print(f"scripts={SEEDS} " + " ".join(f"{k}={v}" for k, v in total.items()) + f" wrong={len(failures)}" + (f" never_seen={thin}" if thin else ""))
    return 1 if failures or thin else 0


if __name__ == "__main__":
    sys.exit(main())
