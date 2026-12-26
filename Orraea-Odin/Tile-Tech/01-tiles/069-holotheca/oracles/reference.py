"""A second HOLOTHECA L00, written from fixtures/SEMANTICS.md with plain dicts and sets.

It is slow and obvious on purpose. It shares no layout, index or code with the native engine. Import `Reference`, or run
    python reference.py <trace file> [max_records=N] [max_triples=N] [max_ids=N]
to print the expected result of a trace.
"""
import hashlib
import struct
import sys

MAX_ID = 4294967294
ENTITY, RELATION = 1, 2
MAX_PAYLOAD = 1048576


class State:
    def __init__(self):
        self.revision = 0
        self.issued = 0
        self.records = {}  # id -> (kind, key, payload, revision)
        self.triples = {}  # (s, r, o) -> born

    def copy(self):
        c = State()
        c.revision, c.issued = self.revision, self.issued
        c.records, c.triples = dict(self.records), dict(self.triples)
        return c

    def canonical(self):
        out = [b"HOLOST01", struct.pack("<QIIQQ", self.revision, self.issued, 0, len(self.records), len(self.triples))]
        for i in sorted(self.records):
            kind, key, payload, revision = self.records[i]
            out.append(struct.pack("<IIQBBH", i, len(payload), revision, kind, len(key), 0) + key + payload)
        for (s, r, o) in sorted(self.triples):
            out.append(struct.pack("<IIIQ", s, r, o, self.triples[s, r, o]))
        return b"".join(out)

    def digest(self):
        return hashlib.sha256(self.canonical()).hexdigest()


def unhex(text):
    return b"" if text == "-" else bytes.fromhex(text)


def tohex(data):
    return data.hex() if data else "-"


class Reference:
    def __init__(self, max_records=MAX_ID, max_triples=MAX_ID, max_ids=MAX_ID):
        self.max_records, self.max_triples, self.max_ids = max_records, max_triples, max_ids
        self.committed = State()
        self.working = None
        self.changed = False
        self.issued = 0

    def view(self):
        return self.committed if self.working is None else self.working

    def check(self, *ids):
        for i in ids:
            if i == 0:
                return "INVALID"
            if i > self.issued:
                return "UNKNOWN"
            if i not in self.view().records:
                return "RETIRED"
        return None

    def check_triple(self, s, r, o):
        return self.check(s, r, o) or (None if self.view().records[r][0] == RELATION else "WRONG_KIND")

    def find(self, key):
        for i, record in self.view().records.items():
            if record[1] == key:
                return i
        return 0

    def step(self, line):
        name, *f = line.split(" ")
        return getattr(self, "op_" + name.lower())(*f)

    # transactions

    def op_begin(self):
        if self.working is not None:
            return "TRANSACTION_OPEN"
        self.working = self.committed.copy()
        self.working.revision += 1
        self.changed = False
        return "OK"

    def op_commit(self):
        if self.working is None:
            return "NO_TRANSACTION"
        working, self.working = self.working, None
        if not self.changed:
            return f"UNCHANGED {self.committed.revision}"
        working.issued = self.issued
        self.committed = working
        return f"OK {working.revision}"

    def op_rollback(self):
        if self.working is None:
            return "NO_TRANSACTION"
        self.working = None
        return f"OK {self.committed.revision}"

    def op_checkpoint(self):
        return "TRANSACTION_OPEN" if self.working is not None else f"OK {self.committed.revision}"

    def op_reopen(self):
        self.working = None
        self.issued = self.committed.issued
        return f"OK {self.committed.revision}"

    # records

    def new_record(self, kind, key, payload):
        w = self.working
        if len(w.records) >= self.max_records or self.issued >= self.max_ids:
            return None
        self.issued += 1
        w.records[self.issued] = (kind, key, payload, w.revision)
        self.changed = True
        return self.issued

    def record_fields(self, kind, key, payload):
        if self.working is None:
            return "NO_TRANSACTION"
        if kind not in (ENTITY, RELATION) or not 1 <= len(key) <= 255:
            return "INVALID"
        return "TOO_LARGE" if len(payload) > MAX_PAYLOAD else None

    def op_insert_record(self, kind, key, payload):
        kind, key, payload = int(kind), unhex(key), unhex(payload)
        bad = self.record_fields(kind, key, payload)
        if bad:
            return bad
        held = self.find(key)
        if held:
            return f"EXISTS {held}"
        i = self.new_record(kind, key, payload)
        return "CAPACITY" if i is None else f"OK {i}"

    def set_payload(self, i, payload):
        kind, key, old, _ = self.working.records[i]
        if old == payload:
            return False
        self.working.records[i] = (kind, key, payload, self.working.revision)
        self.changed = True
        return True

    def op_update_record(self, i, expected, payload):
        i, expected, payload = int(i), int(expected), unhex(payload)
        if self.working is None:
            return "NO_TRANSACTION"
        if len(payload) > MAX_PAYLOAD:
            return "TOO_LARGE"
        bad = self.check(i)
        if bad:
            return bad
        if expected not in (0, self.working.records[i][3]):
            return "STALE"
        return "OK" if self.set_payload(i, payload) else "UNCHANGED"

    def op_upsert_record(self, kind, key, payload):
        kind, key, payload = int(kind), unhex(key), unhex(payload)
        bad = self.record_fields(kind, key, payload)
        if bad:
            return bad
        i = self.find(key)
        if i:
            if self.working.records[i][0] != kind:
                return "WRONG_KIND"
            return f"OK {i} 0" if self.set_payload(i, payload) else f"UNCHANGED {i}"
        i = self.new_record(kind, key, payload)
        return "CAPACITY" if i is None else f"OK {i} 1"

    def op_delete_record(self, i, expected):
        i, expected = int(i), int(expected)
        if self.working is None:
            return "NO_TRANSACTION"
        bad = self.check(i)
        if bad:
            return bad
        if expected not in (0, self.working.records[i][3]):
            return "STALE"
        if any(i in t for t in self.working.triples):
            return "IN_USE"
        del self.working.records[i]
        self.changed = True
        return "OK"

    def op_get_record(self, i):
        i = int(i)
        bad = self.check(i)
        if bad:
            return bad
        kind, key, payload, revision = self.view().records[i]
        return f"OK {kind} {revision} {tohex(key)} {tohex(payload)}"

    def op_find_record(self, key):
        key = unhex(key)
        if not 1 <= len(key) <= 255:
            return "INVALID"
        i = self.find(key)
        return f"OK {i}" if i else "ABSENT"

    # triples

    def op_insert_triple(self, s, r, o):
        t = int(s), int(r), int(o)
        if self.working is None:
            return "NO_TRANSACTION"
        bad = self.check_triple(*t)
        if bad:
            return bad
        if t in self.working.triples:
            return "EXISTS"
        if len(self.working.triples) >= self.max_triples:
            return "CAPACITY"
        self.working.triples[t] = self.working.revision
        self.changed = True
        return "OK"

    def op_delete_triple(self, s, r, o):
        t = int(s), int(r), int(o)
        if self.working is None:
            return "NO_TRANSACTION"
        bad = self.check_triple(*t)
        if bad:
            return bad
        if t not in self.working.triples:
            return "ABSENT"
        del self.working.triples[t]
        self.changed = True
        return "OK"

    def op_has_triple(self, s, r, o):
        t = int(s), int(r), int(o)
        return self.check_triple(*t) or (f"OK {self.view().triples[t]}" if t in self.view().triples else "ABSENT")

    def listing(self, first, r, found):
        bad = self.check(first, r)
        if bad:
            return bad
        if self.view().records[r][0] != RELATION:
            return "WRONG_KIND"
        return " ".join(["OK", str(len(found)), *map(str, sorted(found))])

    def op_forward(self, s, r):
        s, r = int(s), int(r)
        return self.listing(s, r, [o for (a, b, o) in self.view().triples if a == s and b == r])

    def op_reverse(self, o, r):
        o, r = int(o), int(r)
        return self.listing(o, r, [a for (a, b, c) in self.view().triples if c == o and b == r])

    # the committed state

    def op_state_digest(self):
        return f"OK {self.committed.revision} {self.committed.digest()}"

    def op_verify(self):
        return f"OK {self.committed.revision}"

    def invalid(self, relation, *ids):
        c = self.committed
        return any(i == 0 or i > c.issued for i in ids) or (relation in c.records and c.records[relation][0] != RELATION)

    def op_verify_record(self, i, expected):
        i, expected, c = int(i), int(expected), self.committed
        if i == 0 or i > c.issued:
            return "INVALID_IDENTITY"
        if i not in c.records:
            return "VERIFIED_ABSENT"
        revision = c.records[i][3]
        return "STALE_REVISION" if expected not in (0, revision) else f"VERIFIED_MEMBER {revision}"

    def op_verify_triple(self, s, r, o, expected):
        t, expected, c = (int(s), int(r), int(o)), int(expected), self.committed
        if self.invalid(t[1], *t):
            return "INVALID_IDENTITY"
        if t not in c.triples:
            return "VERIFIED_ABSENT"
        return "STALE_REVISION" if expected not in (0, c.triples[t]) else f"VERIFIED_MEMBER {c.triples[t]}"

    def op_verify_answer(self, s, r, *candidates):
        s, r, c = int(s), int(r), self.committed
        given = [int(x) for x in candidates]
        if self.invalid(r, s, r):
            return "INVALID_IDENTITY"
        if s not in c.records or r not in c.records:
            return "VERIFIED_ABSENT"
        truth = {o for (a, b, o) in c.triples if a == s and b == r}
        distinct = set(given)
        missing = truth - distinct
        word = "INCOMPLETE" if missing else "COMPLETE"
        return f"{word} {len(distinct & truth)} {len(distinct - truth)} {len(given) - len(distinct)} {len(missing)}"


def run(lines, **limits):
    ref = Reference(**limits)
    return [f"{n} {ref.step(line)}" for n, line in enumerate(lines, 1) if line and not line.startswith("#")]


if __name__ == "__main__":
    options = dict(a.split("=") for a in sys.argv[2:])
    with open(sys.argv[1], encoding="ascii") as file:
        for result in run(file.read().splitlines(), **{k: int(v) for k, v in options.items()}):
            print(result)
