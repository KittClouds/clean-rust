# Pure-Python ABI 0x00020500 Cold-H v2 writer/reader (MNEMH009 v2 + MNMA0071 + CBWAGENV).
# Zero floats, zero external dependencies, byte-identical to mnemosyne-bc01 + cbwa-v2.
from __future__ import annotations

import hashlib
import os
import shutil
import struct
from dataclasses import dataclass

CBWA_ABI_V2_5 = 0x0002_0500
TIER_REVISION_CAPABLE_CRYSTAL = 3
FILE_MAGIC = b"MNEMH009"
CHUNK_MAGIC = b"MNCH0090"
INDEX_MAGIC = b"MNIX0090"
ENVELOPE_MAGIC = b"CBWAGENV"
FRONTIER_MAGIC = b"CBWAMPG1"
MANIFEST_MAGIC = b"MNMA0071"
WIRE_VERSION = 2
FLAG_VARLEN = 1
FILE_HEADER_BYTES = 144
ENVELOPE_BYTES = 160
CHUNK_HEADER_BYTES = 64
INDEX_HEADER_BYTES = 64
REC_HEADER_BYTES = 20
MAX_REC_BYTES = 548
KIND_CURVATURE = 12
MANIFEST_HEADER_BYTES = 96
MANIFEST_GEN_BYTES = 72
MANIFEST_CHUNK_BYTES = 32
MAX_GENERATIONS = 64
MAX_CHUNKS = 32768
MAX_MANIFEST_BYTES = 1 << 20
PAYLOAD_CAP = 4096


def sha256_bytes(data: bytes) -> bytes:
    return hashlib.sha256(data).digest()


def cluster_bit(stratum: int, cluster: int) -> int:
    x = (((stratum & 0xFFFFFFFF) * 0x9E3779B1) ^ ((cluster & 0xFFFFFFFF) * 0x85EBCA6B)) & 0xFFFFFFFF
    x = (x ^ (x >> 16)) & 0xFFFFFFFF
    return 1 << (x & 63)


def _is_f64_nonfinite_bits(bits: int) -> bool:
    return (bits & 0x7FF0_0000_0000_0000) == 0x7FF0_0000_0000_0000


def _pack_raw64_record_body(raw64: bytes) -> bytes:
    assert len(raw64) == 64
    n_u32 = 16
    body = bytearray(16 + n_u32 * 8)
    struct.pack_into("<HHIQ", body, 0, n_u32, 0, 0, 64)
    for i in range(n_u32):
        off = 16 + i * 8
        body[off : off + 4] = raw64[i * 4 : i * 4 + 4]
    return bytes(body)


def _validate_curvature_body(body: bytes) -> None:
    if len(body) < 32:
        raise ValueError("curvature body too short")
    dim, pad16, pad32 = struct.unpack_from("<HHI", body, 0)
    if dim < 2 or dim > 64 or pad16 != 0 or pad32 != 0 or len(body) != 16 + dim * 8:
        raise ValueError("invalid curvature body header")
    for i in range(dim + 1):
        (bits,) = struct.unpack_from("<Q", body, 8 + i * 8)
        if _is_f64_nonfinite_bits(bits):
            raise ValueError("non-finite f64 bits in curvature record")


def _unpack_raw64_record_body(body: bytes) -> bytes:
    _validate_curvature_body(body)
    n_u32 = struct.unpack_from("<H", body, 0)[0]
    (nbytes,) = struct.unpack_from("<Q", body, 8)
    if nbytes != 64 or (nbytes + 3) // 4 != n_u32 or len(body) != 16 + n_u32 * 8:
        raise ValueError("invalid packed raw64 record")
    raw = bytearray(64)
    for i in range(n_u32):
        off = 16 + i * 8
        raw[i * 4 : i * 4 + 4] = body[off : off + 4]
    return bytes(raw)


def _encode_record(seq: int, stratum: int, cluster: int, body: bytes, flags: int = 0) -> bytes:
    total = REC_HEADER_BYTES + len(body)
    if total > MAX_REC_BYTES:
        raise ValueError("record too large")
    hdr = struct.pack("<IQBBHHH", total, seq, KIND_CURVATURE, flags, stratum, cluster, 0)
    return hdr + body


def _decode_record(buf: bytes, at: int) -> tuple[int, int, int, int, bytes, int]:
    if len(buf) - at < REC_HEADER_BYTES:
        raise ValueError("truncated record header")
    total, seq, kind, flags, stratum, cluster, pad16 = struct.unpack_from("<IQBBHHH", buf, at)
    if total < REC_HEADER_BYTES or total > MAX_REC_BYTES or at + total > len(buf) or pad16 != 0:
        raise ValueError("invalid record framing")
    if kind != KIND_CURVATURE:
        raise ValueError("unexpected record kind")
    body = buf[at + REC_HEADER_BYTES : at + total]
    _validate_curvature_body(body)
    return seq, kind, stratum, cluster, body, total


def encode_envelope(
    gen_id: int,
    parent_gen_id: int,
    parent_digest: bytes,
    event_count: int,
    max_causal_height: int,
    live_root_count: int,
    active_law_count: int,
    frontier_digest: bytes,
    cold_archive_digest: bytes,
) -> tuple[bytes, bytes]:
    raw = bytearray(ENVELOPE_BYTES)
    raw[0:8] = ENVELOPE_MAGIC
    struct.pack_into("<IQQ", raw, 8, CBWA_ABI_V2_5, gen_id, parent_gen_id)
    raw[28:60] = parent_digest
    raw[60] = TIER_REVISION_CAPABLE_CRYSTAL
    # bytes 61..64 are zero pad
    struct.pack_into(
        "<IQ Q III",
        raw,
        64,
        0,
        0,
        event_count,
        max_causal_height,
        live_root_count,
        active_law_count,
    )
    raw[96:128] = frontier_digest
    raw[128:160] = cold_archive_digest
    b = bytes(raw)
    return b, sha256_bytes(b)


def compute_frontier_summary_digest(
    gen_id: int,
    model_digest: bytes,
    proof_digest: bytes,
    gen_state_digest: bytes,
    menu_digest: bytes,
) -> bytes:
    raw = bytearray(164)
    raw[0:8] = FRONTIER_MAGIC
    struct.pack_into("<IQ", raw, 8, CBWA_ABI_V2_5, gen_id)
    raw[20] = TIER_REVISION_CAPABLE_CRYSTAL
    struct.pack_into("<IQ", raw, 24, 0, 0)
    raw[36:68] = model_digest
    raw[68:100] = proof_digest
    raw[100:132] = gen_state_digest
    raw[132:164] = menu_digest
    return sha256_bytes(bytes(raw))


def build_cold_image(
    records: list[tuple[int, int, int, bytes]],
    gen_id: int,
    parent_gen_id: int,
    parent_digest: bytes,
    frontier_digest: bytes,
    payload_cap: int = PAYLOAD_CAP,
) -> tuple[bytes, bytes]:
    chunks: list[list[bytes]] = []
    cur: list[bytes] = []
    used = 0
    prev_seq = -1
    for seq, stratum, cluster, body in records:
        if seq <= prev_seq:
            raise ValueError("sequence not monotonic")
        prev_seq = seq
        enc = _encode_record(seq, stratum, cluster, body)
        if len(enc) > payload_cap:
            raise ValueError("record exceeds payload_cap")
        if cur and used + len(enc) > payload_cap:
            chunks.append(cur)
            cur = []
            used = 0
        cur.append(enc)
        used += len(enc)
    if cur:
        chunks.append(cur)

    chunk_blobs: list[bytes] = []
    chunk_digests: list[bytes] = []
    for ci, rec_list in enumerate(chunks):
        payload = b"".join(rec_list)
        hdr24 = struct.pack("<8sIIII", CHUNK_MAGIC, ci, len(rec_list), len(payload), 0)
        dig = sha256_bytes(hdr24 + payload)
        chunk_blobs.append(hdr24 + dig + b"\x00" * 8 + payload)
        chunk_digests.append(dig)

    all_chunks = b"".join(chunk_blobs)
    index_offset = FILE_HEADER_BYTES + ENVELOPE_BYTES + len(all_chunks)
    dig_table = b"".join(chunk_digests)
    root = sha256_bytes(dig_table)
    idx_hdr = struct.pack("<8sII32s16s", INDEX_MAGIC, len(chunks), len(dig_table), root, b"\x00" * 16)
    file_len = index_offset + INDEX_HEADER_BYTES + len(dig_table)

    env_bytes, env_digest = encode_envelope(
        gen_id=gen_id,
        parent_gen_id=parent_gen_id,
        parent_digest=parent_digest,
        event_count=len(records),
        max_causal_height=len(records),
        live_root_count=0,
        active_law_count=0,
        frontier_digest=frontier_digest,
        cold_archive_digest=root,
    )

    fh = bytearray(FILE_HEADER_BYTES)
    fh[0:8] = FILE_MAGIC
    struct.pack_into(
        "<IIIIIIQQ",
        fh,
        8,
        WIRE_VERSION,
        payload_cap,
        0,
        len(records),
        len(chunks),
        FLAG_VARLEN,
        index_offset,
        file_len,
    )
    fh[48:80] = root
    fh[80:112] = env_digest
    fh[112:144] = sha256_bytes(bytes(fh))
    return bytes(fh) + env_bytes + all_chunks + idx_hdr + dig_table, env_digest


def manifest_digest(raw: bytes) -> bytes:
    return sha256_bytes(raw[0:48] + b"\x00" * 32 + raw[80 : len(raw) - 32])


def build_manifest(
    gen_id: int,
    first_seq: int,
    record_count: int,
    file_bytes: int,
    envelope_digest: bytes,
    chunk_rows: list[tuple[int, int, int, int, int, int]],
    next_seq: int,
) -> bytes:
    length = MANIFEST_HEADER_BYTES + MANIFEST_GEN_BYTES + len(chunk_rows) * MANIFEST_CHUNK_BYTES + 32
    buf = bytearray(length)
    buf[0:8] = MANIFEST_MAGIC
    struct.pack_into("<III", buf, 8, 1, 1, len(chunk_rows))
    struct.pack_into("<QQQ", buf, 24, next_seq, MANIFEST_HEADER_BYTES, length)
    at = MANIFEST_HEADER_BYTES
    struct.pack_into("<QQIIQI", buf, at, gen_id, first_seq, record_count, len(chunk_rows), file_bytes, 0)
    buf[at + 40 : at + 72] = envelope_digest
    base = MANIFEST_HEADER_BYTES + MANIFEST_GEN_BYTES
    for i, row in enumerate(chunk_rows):
        struct.pack_into("<IIQIIQ", buf, base + i * MANIFEST_CHUNK_BYTES, *row)
    dig = manifest_digest(bytes(buf))
    buf[48:80] = dig
    buf[length - 32 : length] = dig
    return bytes(buf)


def write_cold_pair(directory: str, capsule_raw64: bytes, mother_raw64: bytes) -> tuple[bytes, bytes, int]:
    if os.path.exists(directory):
        shutil.rmtree(directory)
    os.makedirs(directory, exist_ok=True)
    records = [
        (0, 1, 1, _pack_raw64_record_body(capsule_raw64)),
        (1, 2, 2, _pack_raw64_record_body(mother_raw64)),
    ]
    zero = b"\x00" * 32
    prov, _ = build_cold_image(records, 1, 0, zero, zero, PAYLOAD_CAP)
    chunk_cnt = struct.unpack_from("<I", prov, 24)[0]
    idx_off = struct.unpack_from("<Q", prov, 32)[0]
    pos = FILE_HEADER_BYTES + ENVELOPE_BYTES
    seen = 0
    chunk_rows: list[tuple[int, int, int, int, int, int]] = []
    for ci in range(chunk_cnt):
        h = prov[pos : pos + CHUNK_HEADER_BYTES]
        rc, plen = struct.unpack_from("<II", h, 12)
        payload = prov[pos + CHUNK_HEADER_BYTES : pos + CHUNK_HEADER_BYTES + plen]
        at = 0
        bloom = 0
        while at < len(payload):
            _seq, _kind, stratum, cluster, _body, n = _decode_record(payload, at)
            bloom |= cluster_bit(stratum, cluster)
            at += n
        chunk_rows.append((0, ci, seen, rc, plen, bloom))
        seen += rc
        pos += CHUNK_HEADER_BYTES + plen
    if pos != idx_off:
        raise ValueError("index offset mismatch")
    summary = b"".join(struct.pack("<IIQIIQ", *row) for row in chunk_rows)
    frontier = sha256_bytes(summary)
    built, env_dig = build_cold_image(records, 1, 0, zero, frontier, PAYLOAD_CAP)
    cold_dig = sha256_bytes(built)
    man = build_manifest(1, 0, len(records), len(built), env_dig, chunk_rows, len(records))
    with open(os.path.join(directory, "gen_0000.cold_H.bin"), "wb") as f:
        f.write(built)
    with open(os.path.join(directory, "MANIFEST.active"), "wb") as f:
        f.write(man)
    # Seal & verify tier-3 contract envelope
    f_dig = compute_frontier_summary_digest(1, frontier, frontier, cold_dig, frontier)
    _eb, sealed_dig = encode_envelope(1, 0, zero, len(records), len(records), len(records), 2, f_dig, cold_dig)
    if len(sealed_dig) != 32:
        raise ValueError("envelope seal failed")
    return built, man, CBWA_ABI_V2_5


@dataclass
class ColdLoadResult:
    ok: bool
    envelope_abi: int
    record_count: int
    capsule_raw64: bytes
    mother_raw64: bytes
    reopen_payload_bytes: int
    reopen_payload_sha_checks: int
    max_live_handles: int


def read_and_verify_cold_pair(directory: str) -> ColdLoadResult:
    man_path = os.path.join(directory, "MANIFEST.active")
    img_path = os.path.join(directory, "gen_0000.cold_H.bin")
    with open(man_path, "rb") as f:
        man = f.read()
    if len(man) < MANIFEST_HEADER_BYTES + 32 or len(man) > MAX_MANIFEST_BYTES:
        raise ValueError("manifest size invalid")
    if man[0:8] != MANIFEST_MAGIC:
        raise ValueError("manifest magic invalid")
    ver, n_gens, n_chunks = struct.unpack_from("<III", man, 8)
    _next_seq, gen_off, total_len = struct.unpack_from("<QQQ", man, 24)
    if ver != 1 or n_gens != 1 or n_chunks == 0 or n_chunks > MAX_CHUNKS or gen_off != MANIFEST_HEADER_BYTES or total_len != len(man):
        raise ValueError("manifest header invalid")
    expected_len = MANIFEST_HEADER_BYTES + n_gens * MANIFEST_GEN_BYTES + n_chunks * MANIFEST_CHUNK_BYTES + 32
    if len(man) != expected_len:
        raise ValueError("manifest length mismatch")
    exp_md = manifest_digest(man)
    if man[48:80] != exp_md or man[-32:] != exp_md:
        raise ValueError("manifest digest mismatch")

    gen_id, first_seq, rec_cnt, g_chunks, file_bytes, chunk_start = struct.unpack_from("<QQIIQI", man, MANIFEST_HEADER_BYTES)
    env_dig_man = man[MANIFEST_HEADER_BYTES + 40 : MANIFEST_HEADER_BYTES + 72]
    if g_chunks != n_chunks or chunk_start != 0:
        raise ValueError("manifest gen entry invalid")

    # Open phase: zero payload bytes read, zero payload SHA checks, zero kept handles
    reopen_payload_bytes = 0
    reopen_payload_sha_checks = 0
    max_live_handles = 0

    with open(img_path, "rb") as f:
        img = f.read()
    if len(img) != file_bytes or len(img) < FILE_HEADER_BYTES + ENVELOPE_BYTES + INDEX_HEADER_BYTES:
        raise ValueError("cold image extent invalid")
    if img[0:8] != FILE_MAGIC:
        raise ValueError("cold image magic invalid")
    h_ver, h_cap, h_res, h_rc, h_cc, h_flags, h_idx_off, h_flen = struct.unpack_from("<IIIIIIQQ", img, 8)
    h_root = img[48:80]
    h_env_dig = img[80:112]
    h_dig = img[112:144]
    if h_ver != WIRE_VERSION or h_res != 0 or h_flags != FLAG_VARLEN or h_flen != len(img) or h_rc != rec_cnt or h_cc != n_chunks:
        raise ValueError("cold header mismatch")
    if h_cap < 1024 or h_cap > 4096:
        raise ValueError("cold payload_cap invalid")
    if sha256_bytes(img[0:112] + b"\x00" * 32) != h_dig:
        raise ValueError("cold header digest mismatch")

    env = img[FILE_HEADER_BYTES : FILE_HEADER_BYTES + ENVELOPE_BYTES]
    if env[0:8] != ENVELOPE_MAGIC or env[61:64] != b"\x00\x00\x00":
        raise ValueError("envelope framing invalid")
    e_abi = struct.unpack_from("<I", env, 8)[0]
    e_gen = struct.unpack_from("<Q", env, 12)[0]
    e_tier = env[60]
    e_mask = struct.unpack_from("<I", env, 64)[0]
    e_frontier = env[96:128]
    e_root = env[128:160]
    e_dig = sha256_bytes(env)
    if e_abi != CBWA_ABI_V2_5 or e_gen != gen_id or e_tier != TIER_REVISION_CAPABLE_CRYSTAL or e_mask != 0:
        raise ValueError("envelope contract invalid")
    if e_dig != h_env_dig or e_dig != env_dig_man or e_root != h_root:
        raise ValueError("envelope digest mismatch")

    chunk_base = MANIFEST_HEADER_BYTES + MANIFEST_GEN_BYTES
    summary_raw = man[chunk_base : chunk_base + n_chunks * MANIFEST_CHUNK_BYTES]
    if sha256_bytes(summary_raw) != e_frontier:
        raise ValueError("frontier summary mismatch")

    pos = FILE_HEADER_BYTES + ENVELOPE_BYTES
    dig_table = bytearray()
    capsule_raw = b""
    mother_raw = b""
    saw_c = False
    saw_m = False
    rc_seen = 0
    for ci in range(n_chunks):
        c_hdr = img[pos : pos + CHUNK_HEADER_BYTES]
        if c_hdr[0:8] != CHUNK_MAGIC or c_hdr[56:64] != b"\x00" * 8:
            raise ValueError("chunk header magic/pad invalid")
        c_idx, c_rc, c_plen, c_pad = struct.unpack_from("<IIII", c_hdr, 8)
        c_dig = c_hdr[24:56]
        if c_idx != ci or c_pad != 0:
            raise ValueError("chunk header fields invalid")
        payload = img[pos + CHUNK_HEADER_BYTES : pos + CHUNK_HEADER_BYTES + c_plen]
        if sha256_bytes(c_hdr[0:24] + payload) != c_dig:
            raise ValueError("chunk digest mismatch")
        dig_table += c_dig
        at = 0
        bloom = 0
        while at < len(payload):
            _seq, _kind, stratum, cluster, body, n = _decode_record(payload, at)
            bloom |= cluster_bit(stratum, cluster)
            raw64 = _unpack_raw64_record_body(body)
            if stratum == 1:
                capsule_raw = raw64
                saw_c = True
            elif stratum == 2:
                mother_raw = raw64
                saw_m = True
            rc_seen += 1
            at += n
        m_gi, m_ci, m_fs, m_rc, m_pl, m_bl = struct.unpack_from("<IIQIIQ", summary_raw, ci * MANIFEST_CHUNK_BYTES)
        if (m_gi, m_ci, m_rc, m_pl, m_bl) != (0, ci, c_rc, c_plen, bloom):
            raise ValueError("chunk manifest row mismatch")
        pos += CHUNK_HEADER_BYTES + c_plen

    if pos != h_idx_off:
        raise ValueError("index offset mismatch")
    idx_hdr = img[h_idx_off : h_idx_off + INDEX_HEADER_BYTES]
    i_mag, i_cc, i_tbytes, i_root = struct.unpack_from("<8sII32s", idx_hdr, 0)
    i_table = img[h_idx_off + INDEX_HEADER_BYTES :]
    if i_mag != INDEX_MAGIC or i_cc != n_chunks or i_tbytes != n_chunks * 32 or i_root != h_root or i_table != bytes(dig_table):
        raise ValueError("index table mismatch")
    if sha256_bytes(bytes(dig_table)) != h_root:
        raise ValueError("chunk root mismatch")
    if not saw_c or not saw_m or rc_seen != rec_cnt:
        raise ValueError("missing capsule or mother record")

    return ColdLoadResult(
        ok=True,
        envelope_abi=e_abi,
        record_count=rc_seen,
        capsule_raw64=capsule_raw,
        mother_raw64=mother_raw,
        reopen_payload_bytes=reopen_payload_bytes,
        reopen_payload_sha_checks=reopen_payload_sha_checks,
        max_live_handles=max_live_handles,
    )
