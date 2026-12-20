"""Chunk-sealed append-only cold-H prototype and exact read-path accounting.

The byte counters mean bytes returned by unbuffered file reads. Windows may
serve those reads from its cache; this is not a physical-device-byte counter.
"""
from __future__ import annotations

import hashlib
import os
import random
import struct
import time
from fractions import Fraction as F
from pathlib import Path


FILE_MAGIC = b"MNEMH009"
CHUNK_MAGIC = b"MNCH0090"
INDEX_MAGIC = b"MNIX0090"
VERSION = 1
OBSERVATION = 0
RETRACTION = 1
# sequence, item id, kind, root, outcome, causal tick: fixed 24-byte record
RECORD = struct.Struct("<QIBBHQ")
FILE_HEADER = struct.Struct("<8sIIIIIIQQ32s32s32s")
CHUNK_HEADER = struct.Struct("<8sIIII32s8s")
INDEX_HEADER = struct.Struct("<8sII32s16s")
ENVELOPE_SIZE = 160
ENVELOPE_ABI = 0x00020500
FILE_HEADER_SIZE = FILE_HEADER.size
CHUNK_HEADER_SIZE = CHUNK_HEADER.size
INDEX_HEADER_SIZE = INDEX_HEADER.size
BIN_WIDTH = 8
THRESHOLD = F(1, 2)
N_EVENTS = 1000
N_RETRACTIONS = 50
CHUNK_CAPS = (64, 256, 1024, 4096)


def make_observations():
    rng = random.Random(20261219)
    out = []
    for item_id in range(N_EVENTS):
        root = item_id % 2
        p = 0.52 if root == 0 else 0.48
        outcome = int(rng.random() < p)
        out.append((item_id, root, outcome))
    return out


def make_stream(observations):
    """Return immutable observation/retraction records and 1,000 query cursors."""
    retract_schedule = {100 + 18 * j: 2 + 11 * j for j in range(N_RETRACTIONS)}
    records = []
    queries = []
    for prefix, (item_id, root, outcome) in enumerate(observations, start=1):
        seq = len(records)
        records.append((seq, item_id, OBSERVATION, root, outcome, seq))
        retract_id = retract_schedule.get(prefix)
        retract_seq = None
        if retract_id is not None:
            retract_seq = len(records)
            records.append((retract_seq, retract_id, RETRACTION, 255, 0, retract_seq))
        queries.append({
            "prefix": prefix,
            "root": root,
            "observation_seq": seq,
            "retraction_item_id": retract_id,
            "retraction_seq": retract_seq,
            "cursor_exclusive": len(records),
        })
    assert sum(q["retraction_item_id"] is not None for q in queries) == N_RETRACTIONS
    assert len(records) == N_EVENTS + N_RETRACTIONS
    return records, queries


def _chunk_digest(index, count, payload):
    prefix = struct.pack("<8sIIII", CHUNK_MAGIC, index, count, len(payload), 0)
    return hashlib.sha256(prefix + payload).digest()


def canonical_envelope(root_digest: bytes, event_count: int):
    """Serialize the a007 160-byte envelope explicitly; this is a test chain."""
    buf = bytearray(ENVELOPE_SIZE)
    buf[0:8] = b"CBWAGENV"
    struct.pack_into("<IQQ", buf, 8, ENVELOPE_ABI, 9, 8)
    buf[28:60] = hashlib.sha256(b"MNEM-BC01-B A009 synthetic parent envelope").digest()
    buf[60] = 3  # Revision_Capable_Crystal
    struct.pack_into("<IQQIII", buf, 64, 0, 0, event_count, event_count - 1, 2, 0)
    buf[96:128] = hashlib.sha256(b"MNEM-BC01-B A009 deterministic frontier summary").digest()
    buf[128:160] = root_digest
    return bytes(buf)


def write_append_only_archive(path: Path, records, payload_cap: int):
    records_per_chunk = max(1, payload_cap // RECORD.size)
    chunks = []
    for start in range(0, len(records), records_per_chunk):
        chunk_records = records[start:start + records_per_chunk]
        payload = b"".join(RECORD.pack(*record) for record in chunk_records)
        chunks.append((chunk_records, payload))
    digests = [_chunk_digest(i, len(rows), payload) for i, (rows, payload) in enumerate(chunks)]
    root_digest = hashlib.sha256(b"".join(digests)).digest()
    chunk_bytes = sum(CHUNK_HEADER_SIZE + len(payload) for _, payload in chunks)
    index_offset = FILE_HEADER_SIZE + ENVELOPE_SIZE + chunk_bytes
    index_size = INDEX_HEADER_SIZE + 32 * len(digests)
    file_size = index_offset + index_size
    envelope = canonical_envelope(root_digest, len(records))
    envelope_digest = hashlib.sha256(envelope).digest()
    header_zero = FILE_HEADER.pack(
        FILE_MAGIC, VERSION, payload_cap, RECORD.size, len(records), len(chunks), 0,
        index_offset, file_size, root_digest, envelope_digest, bytes(32),
    )
    header_digest = hashlib.sha256(header_zero).digest()
    header = FILE_HEADER.pack(
        FILE_MAGIC, VERSION, payload_cap, RECORD.size, len(records), len(chunks), 0,
        index_offset, file_size, root_digest, envelope_digest, header_digest,
    )
    index_header = INDEX_HEADER.pack(INDEX_MAGIC, len(digests), 32 * len(digests), root_digest, bytes(16))
    path.parent.mkdir(parents=True, exist_ok=True)
    whole_digest = hashlib.sha256()
    refs = []
    offset = FILE_HEADER_SIZE + ENVELOPE_SIZE
    with open(path, "wb", buffering=0) as stream:
        stream.write(header)
        whole_digest.update(header)
        stream.write(envelope)
        whole_digest.update(envelope)
        for index, ((chunk_records, payload), digest) in enumerate(zip(chunks, digests)):
            chunk_header = CHUNK_HEADER.pack(
                CHUNK_MAGIC, index, len(chunk_records), len(payload), 0, digest, bytes(8)
            )
            stream.write(chunk_header)
            stream.write(payload)
            whole_digest.update(chunk_header)
            whole_digest.update(payload)
            refs.append({
                "index": index,
                "first_seq": chunk_records[0][0],
                "record_count": len(chunk_records),
                "payload_len": len(payload),
                "offset": offset,
                "digest": digest,
            })
            offset += CHUNK_HEADER_SIZE + len(payload)
        table = b"".join(digests)
        stream.write(index_header)
        stream.write(table)
        whole_digest.update(index_header)
        whole_digest.update(table)
        stream.flush()
        os.fsync(stream.fileno())
    assert offset == index_offset and path.stat().st_size == file_size
    return refs, whole_digest.hexdigest(), root_digest.hex(), envelope_digest.hex(), file_size


class ColdReader:
    """Positional-by-seek, unbuffered reads; every read contributes to counters."""

    def __init__(self, path: Path):
        self.path = path
        self.stream = open(path, "rb", buffering=0)
        self.bytes_read = 0
        self.sha_checks = 0
        raw_header = self._read(FILE_HEADER_SIZE)
        if len(raw_header) != FILE_HEADER_SIZE:
            raise ValueError("truncated cold-H header")
        fields = FILE_HEADER.unpack(raw_header)
        (magic, version, payload_cap, record_size, record_count, chunk_count,
         flags, index_offset, file_size, root, envelope_hash, header_hash) = fields
        zeroed = FILE_HEADER.pack(
            magic, version, payload_cap, record_size, record_count, chunk_count,
            flags, index_offset, file_size, root, envelope_hash, bytes(32),
        )
        self.sha_checks += 1
        if (magic != FILE_MAGIC or version != VERSION or record_size != RECORD.size
                or hashlib.sha256(zeroed).digest() != header_hash):
            raise ValueError("invalid or unauthenticated cold-H header")
        if file_size != path.stat().st_size or index_offset >= file_size:
            raise ValueError("cold-H extent mismatch")
        envelope = self._read(ENVELOPE_SIZE)
        self.sha_checks += 1
        if len(envelope) != ENVELOPE_SIZE or hashlib.sha256(envelope).digest() != envelope_hash:
            raise ValueError("cold-H generation envelope digest mismatch")
        if (envelope[:8] != b"CBWAGENV"
                or struct.unpack_from("<I", envelope, 8)[0] != ENVELOPE_ABI
                or envelope[128:160] != root):
            raise ValueError("cold-H generation envelope does not bind archive root")
        self.envelope_digest = envelope_hash.hex()
        self.stream.seek(index_offset)
        raw_index = self._read(INDEX_HEADER_SIZE)
        if len(raw_index) != INDEX_HEADER_SIZE:
            raise ValueError("truncated cold-H index header")
        index_magic, index_count, table_len, index_root, _reserved = INDEX_HEADER.unpack(raw_index)
        table = self._read(table_len)
        self.sha_checks += 1
        if (index_magic != INDEX_MAGIC or index_count != chunk_count
                or table_len != 32 * chunk_count or index_root != root):
            raise ValueError("cold-H index does not match file header")
        if len(table) != table_len or hashlib.sha256(table).digest() != root:
            raise ValueError("cold-H index root mismatch")
        digests = tuple(table[i:i + 32] for i in range(0, len(table), 32))
        records_per_chunk = max(1, payload_cap // RECORD.size)
        self.refs = []
        offset = FILE_HEADER_SIZE + ENVELOPE_SIZE
        first_seq = 0
        for index, digest in enumerate(digests):
            count = min(records_per_chunk, record_count - first_seq)
            payload_len = count * RECORD.size
            self.refs.append({
                "index": index, "first_seq": first_seq, "record_count": count,
                "payload_len": payload_len, "offset": offset, "digest": digest,
            })
            offset += CHUNK_HEADER_SIZE + payload_len
            first_seq += count
        if first_seq != record_count or offset != index_offset:
            raise ValueError("cold-H chunk directory extent mismatch")
        self.record_count = record_count
        self.chunk_count = chunk_count
        self.file_size = file_size
        self.payload_cap = payload_cap

    def _read(self, count):
        data = self.stream.read(count)
        self.bytes_read += len(data)
        return data

    def close(self):
        self.stream.close()

    def ref_for_seq(self, seq):
        if not 0 <= seq < self.record_count:
            raise IndexError(seq)
        per_chunk = max(1, self.payload_cap // RECORD.size)
        return self.refs[seq // per_chunk]

    def read_chunk(self, ref):
        self.stream.seek(ref["offset"])
        header = self._read(CHUNK_HEADER_SIZE)
        payload = self._read(ref["payload_len"])
        self.sha_checks += 1
        if len(header) != CHUNK_HEADER_SIZE or len(payload) != ref["payload_len"]:
            raise ValueError("truncated cold-H chunk")
        magic, index, count, payload_len, flags, stored_digest, _reserved = CHUNK_HEADER.unpack(header)
        digest = _chunk_digest(index, count, payload)
        if (magic != CHUNK_MAGIC or index != ref["index"] or count != ref["record_count"]
                or payload_len != len(payload) or stored_digest != ref["digest"]
                or digest != ref["digest"]):
            raise ValueError("cold-H chunk integrity failure")
        return [RECORD.unpack_from(payload, offset) for offset in range(0, len(payload), RECORD.size)]

    def read_record(self, seq):
        ref = self.ref_for_seq(seq)
        records = self.read_chunk(ref)
        return records[seq - ref["first_seq"]]

    def read_item(self, item_id):
        # Observations are the even/odd item IDs; their position is indexed by seq
        # only indirectly because retraction rows are interleaved. Find the known
        # observation sequence from the deterministic stream's item-to-seq table.
        raise NotImplementedError


def observation_seq_by_item(records):
    return {record[1]: record[0] for record in records if record[2] == OBSERVATION}


def quantize_interval(count, lo, hi):
    if count <= 0:
        return 0, 0
    lo = max(0, min(count, lo))
    hi = max(lo, min(count, hi))
    low_bin = (lo // BIN_WIDTH) * BIN_WIDTH
    high_bin = min(count, ((hi // BIN_WIDTH) + 1) * BIN_WIDTH - 1)
    return low_bin, high_bin


def update_summary(state, outcome, direction):
    count, lo, hi = state
    if direction > 0:
        count += 1
        lo += outcome
        hi += outcome
    else:
        count -= 1
        if outcome:
            lo = max(0, lo - 1)
            hi = max(0, hi - 1)
    return (count, *quantize_interval(count, lo, hi))


def margin_decision(summary):
    count, lo, hi = summary
    if count == 0:
        return "UNKNOWN"
    lower = F(lo + 1, count + 2)
    upper = F(hi + 1, count + 2)
    if lower >= THRESHOLD:
        return "SAFE"
    if upper < THRESHOLD:
        return "UNSAFE"
    return "RECONSTITUTE"


def exact_decision(successes, count):
    if count == 0:
        return "UNKNOWN"
    return "SAFE" if F(successes + 1, count + 2) >= THRESHOLD else "UNSAFE"


def replay_prefix(reader, cursor_exclusive, target_root):
    """Cold replay using only history records before the query cursor."""
    active = {}
    for ref in reader.refs:
        if ref["first_seq"] >= cursor_exclusive:
            break
        rows = reader.read_chunk(ref)
        for row in rows:
            seq, item_id, kind, root, outcome, tick = row
            if seq >= cursor_exclusive:
                continue
            if kind == OBSERVATION:
                active[item_id] = (root, outcome)
            elif kind == RETRACTION:
                active.pop(item_id, None)
            else:
                raise ValueError(f"unknown cold-H record kind {kind}")
    count = sum(1 for root, _ in active.values() if root == target_root)
    successes = sum(outcome for root, outcome in active.values() if root == target_root)
    return successes, count


def run_layout(path: Path, refs, records, queries, item_seq):
    router = ColdReader(path)
    oracle = ColdReader(path)
    router_init_bytes, router_init_sha = router.bytes_read, router.sha_checks
    oracle_init_bytes, oracle_init_sha = oracle.bytes_read, oracle.sha_checks
    summaries = [(0, 0, 0), (0, 0, 0)]
    active = {}
    retracted = set()
    counters = {"retraction": [0, 0], "reconstitution": [0, 0]}
    reconstitutions = fast_safe = fast_unsafe = parity = 0
    trace = hashlib.sha256()
    for query in queries:
        obs = records[query["observation_seq"]]
        _, item_id, kind, root, outcome, _tick = obs
        if kind != OBSERVATION or item_id in active:
            raise AssertionError("invalid live observation sequence")
        active[item_id] = (root, outcome)
        summaries[root] = update_summary(summaries[root], outcome, +1)

        retract_id = query["retraction_item_id"]
        if retract_id is not None:
            before_bytes, before_sha = router.bytes_read, router.sha_checks
            target = router.read_record(item_seq[retract_id])
            counters["retraction"][0] += router.bytes_read - before_bytes
            counters["retraction"][1] += router.sha_checks - before_sha
            rseq, rid, rkind, rroot, routcome, _rtick = target
            if rkind != OBSERVATION or rid != retract_id or rid not in active or rid in retracted:
                raise AssertionError("cold-H retraction target mismatch")
            del active[rid]
            retracted.add(rid)
            summaries[rroot] = update_summary(summaries[rroot], routcome, -1)
            retract_row = records[query["retraction_seq"]]
            if retract_row[2] != RETRACTION or retract_row[1] != retract_id:
                raise AssertionError("append-only retraction record mismatch")

        target_root = query["root"]
        selected = margin_decision(summaries[target_root])
        did_reconstitute = selected in ("RECONSTITUTE", "UNKNOWN")
        if selected == "SAFE":
            fast_safe += 1
        elif selected == "UNSAFE":
            fast_unsafe += 1
        else:
            reconstitutions += 1
            before_bytes, before_sha = router.bytes_read, router.sha_checks
            successes, count = replay_prefix(router, query["cursor_exclusive"], target_root)
            counters["reconstitution"][0] += router.bytes_read - before_bytes
            counters["reconstitution"][1] += router.sha_checks - before_sha
            if count != summaries[target_root][0]:
                raise AssertionError(f"cold-H count mismatch at prefix {query['prefix']}")
            selected = exact_decision(successes, count)
            summaries[target_root] = (count, *quantize_interval(count, successes, successes))

        before_bytes, before_sha = oracle.bytes_read, oracle.sha_checks
        oracle_successes, oracle_count = replay_prefix(
            oracle, query["cursor_exclusive"], target_root
        )
        oracle_chunk_bytes = oracle.bytes_read - before_bytes
        oracle_chunk_sha = oracle.sha_checks - before_sha
        expected = exact_decision(oracle_successes, oracle_count)
        if selected != expected:
            raise AssertionError(
                f"decision mismatch at prefix {query['prefix']}: {selected} != {expected}"
            )
        parity += 1
        trace.update(
            f"{query['prefix']}:{target_root}:{selected}:{int(did_reconstitute)}\n".encode()
        )
    router_total = router_init_bytes + sum(v[0] for v in counters.values())
    oracle_total = oracle_init_bytes + (oracle.bytes_read - oracle_init_bytes)
    result = {
        "payload_chunk_cap_bytes": int(path.parent.name.removesuffix("B").removeprefix("layout-")),
        "archive_bytes": router.file_size,
        "archive_records": router.record_count,
        "chunk_count": router.chunk_count,
        "queries": len(queries),
        "append_only_retractions": sum(q["retraction_item_id"] is not None for q in queries),
        "router_reconstitutions": reconstitutions,
        "router_fast_safe": fast_safe,
        "router_fast_unsafe": fast_unsafe,
        "router_bytes_read": router_total,
        "router_bytes_initial_header_index": router_init_bytes,
        "router_bytes_retraction_item_reads": counters["retraction"][0],
        "router_bytes_reconstitution_reads": counters["reconstitution"][0],
        "router_sha256_checks": router_init_sha + sum(v[1] for v in counters.values()),
        "oracle_full_replay_bytes_read": oracle_total,
        "oracle_sha256_checks": oracle_init_sha + (oracle.sha_checks - oracle_init_sha),
        "oracle_bytes_initial_header_index": oracle_init_bytes,
        "oracle_bytes_replay_chunks": oracle.bytes_read - oracle_init_bytes,
        "decision_parity_queries": parity,
        "decision_trace_sha256": trace.hexdigest(),
        "treatment_bytes_vs_oracle_fraction": str(F(router_total, oracle_total)),
        "counter_semantics": "unbuffered file API bytes returned; Windows OS cache may satisfy reads",
    }
    router.close()
    oracle.close()
    return result


def run_cold_h(root_dir: Path):
    observations = make_observations()
    records, queries = make_stream(observations)
    item_seq = observation_seq_by_item(records)
    results = []
    timings = []
    for cap in CHUNK_CAPS:
        path = root_dir / f"layout-{cap}B" / "cold_H.bin"
        t0 = time.perf_counter_ns()
        refs, file_sha, root_sha, envelope_sha, size = write_append_only_archive(path, records, cap)
        build_ns = time.perf_counter_ns() - t0
        t1 = time.perf_counter_ns()
        query_result = run_layout(path, refs, records, queries, item_seq)
        query_ns = time.perf_counter_ns() - t1
        if query_result["archive_bytes"] != size:
            raise AssertionError("archive size receipt mismatch")
        if query_result["decision_parity_queries"] != N_EVENTS:
            raise AssertionError("not all cold-H queries were checked")
        if query_result["append_only_retractions"] != N_RETRACTIONS:
            raise AssertionError("not all retractions were written into H")
        results.append({
            **query_result,
            "file_sha256": file_sha,
            "chunk_root_sha256": root_sha,
            "sealed_generation_envelope_sha256": envelope_sha,
        })
        timings.append({
            "payload_chunk_cap_bytes": cap,
            "build_wall_ns": build_ns,
            "query_and_replay_wall_ns": query_ns,
        })
    return results, timings
