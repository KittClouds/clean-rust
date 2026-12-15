#!/usr/bin/env python3
"""Standard-library BLAKE3-256 with the same tree construction as the inherited reference.

The inherited reference (reference/scripts/verify_refinery_snapshot.py:blake3_32) is
correct but spends most of its time in per-call overhead: a Python function call and
four rotation calls for every mixing step, plus object construction for every chunk.
This module keeps the same algorithm and tree shape, with the mixing step written
inline on local integers. Equality with the inherited reference is tested, not assumed:
see self_test(), which compares both implementations on boundary lengths and on random
inputs, and checks the official BLAKE3 empty and "abc" vectors.

Run:  python -I scripts/assayer_blake3.py --self-test
"""
from __future__ import annotations

import argparse
import os
import random
import struct
import sys
import time
from pathlib import Path

IV = (0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
      0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19)
PERM = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
CHUNK_START, CHUNK_END, PARENT, ROOT = 1, 2, 4, 8
M = 0xFFFFFFFF
_WORDS = struct.Struct("<16I")

# Message schedule for each of the seven rounds: round r reads m[SCHEDULE[r][k]].
_SCHEDULE = []
_current = list(range(16))
for _round in range(7):
    _SCHEDULE.append(tuple(_current))
    _current = [_current[i] for i in PERM]
_SCHEDULE = tuple(_SCHEDULE)

# The eight G steps of one round: (a, b, c, d, index of x in round words, index of y).
# Order and index pairs match the reference's eight mix() calls exactly.
_G = ((0, 4, 8, 12, 0, 1), (1, 5, 9, 13, 2, 3), (2, 6, 10, 14, 4, 5), (3, 7, 11, 15, 6, 7),
      (0, 5, 10, 15, 8, 9), (1, 6, 11, 12, 10, 11), (2, 7, 8, 13, 12, 13), (3, 4, 9, 14, 14, 15))


def _compress(cv, words, counter: int, block_len: int, flags: int) -> tuple:
    """Return the 16-word compression output (same contract as the reference compress())."""
    s = [cv[0], cv[1], cv[2], cv[3], cv[4], cv[5], cv[6], cv[7],
         IV[0], IV[1], IV[2], IV[3],
         counter & M, (counter >> 32) & M, block_len, flags]
    for round_no in range(7):
        sched = _SCHEDULE[round_no]
        w = [words[i] for i in sched]
        for a, b, c, d, xi, yi in _G:
            x = w[xi]
            y = w[yi]
            sa = (s[a] + s[b] + x) & M
            sd = s[d] ^ sa
            sd = ((sd >> 16) | (sd << 16)) & M
            sc = (s[c] + sd) & M
            sb = s[b] ^ sc
            sb = ((sb >> 12) | (sb << 20)) & M
            sa = (sa + sb + y) & M
            sd = sd ^ sa
            sd = ((sd >> 8) | (sd << 24)) & M
            sc = (sc + sd) & M
            sb = sb ^ sc
            sb = ((sb >> 7) | (sb << 25)) & M
            s[a] = sa
            s[b] = sb
            s[c] = sc
            s[d] = sd
    return tuple((s[i] ^ s[i + 8]) & M for i in range(8)) + tuple(
        (s[i + 8] ^ cv[i]) & M for i in range(8))


def _block_words(block: bytes) -> tuple:
    if len(block) != 64:
        block = block + b"\0" * (64 - len(block))
    return _WORDS.unpack(block)


def _chunk(data: bytes, start: int, counter: int) -> tuple:
    """One chunk as (cv_before_last_block, last_words, counter, last_len, last_flags)."""
    chunk = data[start:start + 1024]
    n = len(chunk)
    blocks = [chunk[i:i + 64] for i in range(0, n, 64)] or [b""]
    cv = IV
    last_index = len(blocks) - 1
    for index in range(last_index):
        flags = CHUNK_START if index == 0 else 0
        cv = _compress(cv, _block_words(blocks[index]), counter, 64, flags)[:8]
    last = blocks[last_index]
    flags = CHUNK_END | (CHUNK_START if last_index == 0 else 0)
    return (cv, _block_words(last), counter, len(last), flags)


def _chaining(node: tuple) -> tuple:
    cv, words, counter, block_len, flags = node
    return _compress(cv, words, counter, block_len, flags)[:8]


def _parent(left: tuple, right: tuple) -> tuple:
    return (IV, _chaining(left) + _chaining(right), 0, 64, PARENT)


def blake3_32(data: bytes) -> bytes:
    """32-byte BLAKE3 digest, identical in output to the inherited reference."""
    n = len(data)
    count = max(1, (n + 1023) // 1024)
    outputs = [_chunk(data, i * 1024, i) for i in range(count)]
    while len(outputs) > 1:
        split = 1 << ((len(outputs) - 1).bit_length() - 1)
        if split == len(outputs):
            split //= 2
        left = outputs[:split]
        right = outputs[split:]
        while len(left) > 1:
            left = [_parent(left[i], left[i + 1]) for i in range(0, len(left), 2)]
        while len(right) > 1:
            paired = len(right) - (len(right) % 2)
            nxt = [_parent(right[i], right[i + 1]) for i in range(0, paired, 2)]
            if paired != len(right):
                nxt.append(right[-1])
            right = nxt
        outputs = [_parent(left[0], right[0])]
    cv, words, counter, block_len, flags = outputs[0]
    return _WORDS.pack(*_compress(cv, words, 0, block_len, flags | ROOT))[:32]


def _leaf_chaining_values(path: str, offset: int, length: int, first: int, last: int) -> list:
    """Chaining values (non-root) for chunks [first, last) of the file section at offset."""
    out = []
    with open(path, "rb") as handle:
        for index in range(first, last):
            position = index * 1024
            handle.seek(offset + position)
            chunk = handle.read(min(1024, length - position))
            out.append(_chaining(_chunk(chunk, 0, index)))
    return out


def _root_from_chaining_values(cvs: list) -> tuple:
    """Reduce leaf chaining values with the reference's tree shape; return the 8-word root."""
    count = len(cvs)
    split = 1 << ((count - 1).bit_length() - 1)
    if split == count:
        split //= 2
    left = cvs[:split]
    right = cvs[split:]

    def join(a: tuple, b: tuple) -> tuple:
        return _compress(IV, a + b, 0, 64, PARENT)[:8]

    while len(left) > 1:
        left = [join(left[i], left[i + 1]) for i in range(0, len(left), 2)]
    while len(right) > 1:
        paired = len(right) - (len(right) % 2)
        nxt = [join(right[i], right[i + 1]) for i in range(0, paired, 2)]
        if paired != len(right):
            nxt.append(right[-1])
        right = nxt
    return _compress(IV, left[0] + right[0], 0, 64, PARENT | ROOT)[:8]


def _range_job(args: tuple) -> list:
    return _leaf_chaining_values(*args)


def blake3_32_file_section(path: Path, offset: int, length: int, workers: int = 1) -> bytes:
    """BLAKE3-256 of one file section, computed by up to `workers` processes.

    Each worker reads only its own chunk range, so no process holds the whole section.
    The tree is reduced in the calling process with the reference's shape. For a
    single-chunk section the result is the single-chunk root, as in blake3_32.
    """
    count = max(1, (length + 1023) // 1024)
    if count == 1:
        with open(path, "rb") as handle:
            handle.seek(offset)
            return blake3_32(handle.read(length))
    span = 1024  # chunks per job: 1 MiB of input
    jobs = [(str(path), offset, length, first, min(first + span, count))
            for first in range(0, count, span)]
    if workers <= 1:
        results = [_range_job(job) for job in jobs]
    else:
        from concurrent.futures import ProcessPoolExecutor
        with ProcessPoolExecutor(max_workers=workers) as pool:
            results = list(pool.map(_range_job, jobs, chunksize=4))
    cvs = [cv for part in results for cv in part]
    return struct.pack("<8I", *_root_from_chaining_values(cvs))


def self_test_file_section(workers: int, scratch: Path) -> dict:
    here = Path(__file__).resolve().parent
    sys.path.insert(0, str(here / "casting-v01-reference"))
    import verify_refinery_snapshot as reference  # inherited, unmodified

    checked = []
    scratch.mkdir(parents=True, exist_ok=True)
    rng = random.Random(7)
    for length in (1, 1024, 1025, 3 * 1024 + 5, 1024 * 1024 + 1, 5 * 1024 * 1024 + 17):
        data = bytes(rng.getrandbits(8) for _ in range(length)) if length < 100000 else os.urandom(length)
        padded = b"\x55" * 13 + data  # non-zero offset within the file
        target = scratch / f"section-{length}.bin"
        target.write_bytes(padded)
        got = blake3_32_file_section(target, 13, length, workers=workers)
        assert got == reference.blake3_32(data), f"file-section mismatch at length {length}"
        checked.append(length)
    return {"workers": workers, "file_section_lengths_equal": checked}


def self_test(reference_path: Path | None = None) -> dict:
    assert blake3_32(b"").hex() == "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262"
    assert blake3_32(b"abc").hex() == "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85"
    here = Path(__file__).resolve().parent
    sys.path.insert(0, str(here / "casting-v01-reference"))
    import verify_refinery_snapshot as reference  # inherited, unmodified

    lengths = [0, 1, 63, 64, 65, 127, 128, 1023, 1024, 1025, 2047, 2048, 2049,
               3072, 4096, 5000, 8193, 65536, 65537, 100003]
    rng = random.Random(20261205)
    checked = 0
    for length in lengths:
        data = bytes(rng.getrandbits(8) for _ in range(length))
        assert blake3_32(data) == reference.blake3_32(data), f"mismatch at length {length}"
        checked += 1
    assert blake3_32(os.urandom(3)) is not None
    return {"official_vectors": 2, "reference_equal_lengths": lengths, "checked": checked}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--bench-mib", type=float, default=0.0)
    args = parser.parse_args()
    if args.self_test:
        result = self_test()
        print("self-test passed:", result["checked"], "in-memory cases equal to the inherited reference")
        scratch = Path(os.environ.get("TEMP", ".")) / "assayer-blake3-selftest"
        for workers in (1, 4):
            section = self_test_file_section(workers, scratch)
            print("file-section self-test passed:", section)
    if args.bench_mib > 0:
        data = os.urandom(int(args.bench_mib * 1024 * 1024))
        started = time.perf_counter()
        blake3_32(data)
        elapsed = time.perf_counter() - started
        print(f"blake3 in-memory {args.bench_mib} MiB in {elapsed:.3f} s = {args.bench_mib / elapsed:.3f} MiB/s")
        scratch = Path(os.environ.get("TEMP", ".")) / "assayer-blake3-bench"
        scratch.mkdir(parents=True, exist_ok=True)
        target = scratch / "bench.bin"
        target.write_bytes(data)
        for workers in (1, 8):
            started = time.perf_counter()
            blake3_32_file_section(target, 0, len(data), workers=workers)
            elapsed = time.perf_counter() - started
            print(f"blake3 file-section workers={workers}: {args.bench_mib / elapsed:.3f} MiB/s ({elapsed:.2f} s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
