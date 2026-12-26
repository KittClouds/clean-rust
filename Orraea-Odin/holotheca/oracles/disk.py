"""Reads the two files of a HOLOTHECA folder without the native engine, and forges damaged ones for the recovery checks."""
import hashlib
import os
import struct

from reference import State


def sha(*parts):
    h = hashlib.sha256()
    for p in parts:
        h.update(p)
    return h.digest()


GENESIS = sha(b"HOLOTHECA L00 empty database")


def need(ok, what):
    if not ok:
        raise ValueError(what)


def read(path):
    with open(path, "rb") as f:
        return f.read()


def write(path, data):
    with open(path, "wb") as f:
        f.write(data)


def read_snapshot(data):
    """Returns (state, chain digest)."""
    head, seal = data[:144], data[144:304]
    need(head[:8] == b"HOLOH001" and sha(head[:112], bytes(32)) == head[112:], "file header")
    version, cap, zero, records, chunks, flags, index_at, total = struct.unpack("<IIIIIIQQ", head[8:48])
    need((version, cap, zero, flags, total) == (1, 65536, 0, 0, len(data)), "file header fields")
    need(sha(seal) == head[80:112] and seal[:8] == b"HOLOSEAL" and seal[112:] == bytes(48), "seal")
    _, issued, revision, seal_records, triples, body_len = struct.unpack("<IIQQQQ", seal[8:48])
    index = data[index_at:index_at + 64]
    table = data[index_at + 64:]
    need(index == struct.pack("<8sII32s16x", b"HOLOIX01", chunks, 32 * chunks, sha(table)) and sha(table) == head[48:80], "index")
    at, body = 304, b""
    for i in range(chunks):
        length = min(65536, body_len - 65536 * i)
        payload = data[at + 64:at + 64 + length]
        prefix = struct.pack("<8sIIII", b"HOLOCH01", i, 0, length, 0)
        need(data[at:at + 64] == prefix + sha(prefix, payload) + bytes(8) and table[32 * i:32 * i + 32] == sha(prefix, payload), f"chunk {i}")
        body += payload
        at += 64 + length
    need(at == index_at and len(body) == body_len and sha(body) == seal[48:80], "body")

    state = State()
    magic, state.revision, state.issued, zero, n, m = struct.unpack("<8sQIIQQ", body[:40])
    need((magic, state.revision, state.issued, zero, n, m, records) == (b"HOLOST01", revision, issued, 0, seal_records, triples, n), "state header")
    at = 40
    for _ in range(n):
        i, payload_len, born, kind, key_len, zero = struct.unpack("<IIQBBH", body[at:at + 20])
        key = body[at + 20:at + 20 + key_len]
        payload = body[at + 20 + key_len:at + 20 + key_len + payload_len]
        state.records[i] = (kind, key, payload, born)
        at += 20 + key_len + payload_len
    for _ in range(m):
        s, r, o, born = struct.unpack("<IIIQ", body[at:at + 20])
        state.triples[s, r, o] = born
        at += 20
    need(at == len(body) and state.canonical() == body, "canonical order")
    return state, seal[80:112]


def frames(data):
    """Splits a journal into (base revision, start chain, [(offset, header, payload)])."""
    need(data[:8] == b"HOLOJN01" and sha(data[:64]) == data[64:96], "journal header")
    version, zero, base, zero2 = struct.unpack("<IIQQ", data[8:32])
    need((version, zero, zero2) == (1, 0, 0), "journal header fields")
    out, at = [], 96
    while at < len(data):
        header = data[at:at + 96]
        length = struct.unpack("<Q", header[32:40])[0]
        out.append((at, header, data[at + 96:at + 96 + length]))
        at += 96 + length
    need(at == len(data), "journal length")
    return base, data[32:64], out


def replay(state, payload, operations):
    at = 0
    for _ in range(operations):
        op, kind, key_len, zero, i = struct.unpack("<BBBBI", payload[at:at + 8])
        need(zero == 0, "operation header")
        if op in (1, 2):
            length = struct.unpack("<I", payload[at + 8:at + 12])[0]
            key = payload[at + 12:at + 12 + key_len]
            value = payload[at + 12 + key_len:at + 12 + key_len + length]
            if op == 2:
                kind, key = state.records[i][:2]
            else:
                need(i > state.issued, "insert reuses an ID")
                state.issued = i
            state.records[i] = (kind, key, value, state.revision)
            at += 12 + key_len + length if op == 1 else 12 + length
        elif op == 3:
            del state.records[i]
            at += 8
        else:
            r, o = struct.unpack("<II", payload[at + 8:at + 16])
            if op == 4:
                need((i, r, o) not in state.triples, "triple twice")
                state.triples[i, r, o] = state.revision
            else:
                del state.triples[i, r, o]
            at += 16
    need(at == len(payload), "payload length")


def load(folder):
    """The committed state a folder holds, computed without the native engine."""
    snapshot = os.path.join(folder, "snapshot.holo")
    state, covered = read_snapshot(read(snapshot)) if os.path.exists(snapshot) else (State(), GENESIS)
    base, chain, items = frames(read(os.path.join(folder, "journal.holo")))
    revision = base
    need(revision != state.revision or chain == covered, "journal does not continue the snapshot")
    for _, h, payload in items:
        magic, version, operations, r, issued, zero, length, records, triples = struct.unpack("<8sIIQIIQQQ", h[:56])
        need((magic, version, zero) == (b"HOLOFR01", 1, 0) and h[56:64] == sha(h[:56])[:8], "frame header")
        need(r == revision + 1 and sha(chain, h[:64], payload) == h[64:], "frame chain")
        revision, chain = r, h[64:]
        if r > state.revision:
            state.revision = r
            replay(state, payload, operations)
            state.issued = issued
            need((records, triples) == (len(state.records), len(state.triples)), "frame totals")
        elif r == state.revision:
            need(chain == covered, "journal does not lead to the snapshot")
    return state


# forgeries: every checksum is right again, so only the changed field can give them away


def reseal_snapshot(data):
    head = data[:80] + sha(data[144:304]) + bytes(32)
    return head[:112] + sha(head) + data[144:]


def forge_journal(data, header=None, frame=None):
    """Applies header(bytes) to the file header or frame(n, header, payload) to each frame, then repairs all checksums."""
    _, _, items = frames(data)
    top = bytearray(data[:64])
    if header:
        header(top)
    out, chain = [bytes(top) + sha(bytes(top))], bytes(top[32:64])
    for n, (_, h, payload) in enumerate(items):
        h = bytearray(h[:56])
        if frame:
            payload = frame(n, h, payload) or payload
        h[32:40] = struct.pack("<Q", len(payload))
        h += sha(bytes(h))[:8]
        chain = sha(chain, bytes(h), payload)
        out += [bytes(h), chain, payload]
    return b"".join(out)
