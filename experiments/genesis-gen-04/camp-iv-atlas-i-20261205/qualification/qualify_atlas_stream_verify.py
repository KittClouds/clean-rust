"""ATLAS-00 qualification of scripts/atlas_stream_verify.py on synthetic streams only.

Synthetic streams are written by a small writer implemented here from the same format
description. Each negative test tampers one field and checks that the verifier reports it.
Receipt: receipts/ATLAS-00-STREAM-VERIFIER-QUALIFICATION-V01.json
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import shutil
import struct
import sys
from datetime import datetime, timezone

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "scripts"))
import atlas_stream_verify as av  # noqa: E402

WORK = HERE / "work-stream"
RECEIPT = ROOT / "receipts" / "ATLAS-00-STREAM-VERIFIER-QUALIFICATION-V01.json"
SOURCE = "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef"
results: list[dict] = []


def write_stream(path: Path, kind_code: int, source: str, records: list[bytes], *,
                 complete: int = 1, count_override: int | None = None,
                 digest_override: bytes | None = None) -> None:
    digest = hashlib.sha256()
    body = bytearray()
    for record in records:
        prefix = struct.pack("<I", len(record))
        digest.update(prefix)
        digest.update(record)
        body += prefix + record
    count = len(records) if count_override is None else count_override
    dig = digest.digest() if digest_override is None else digest_override
    header = MAGIC_BYTES + bytes([av.VERSION, kind_code, complete]) + source.encode("ascii") \
        + struct.pack("<Q", count) + dig
    assert len(header) == av.HEADER_BYTES
    path.write_bytes(header + bytes(body))


MAGIC_BYTES = av.MAGIC


def check(name: str, passed: bool, observed: dict) -> None:
    results.append({"test": name, "passed": bool(passed), "observed": observed})
    print(f"{'PASS' if passed else 'FAIL'}  {name}")


def expect_error(fn) -> str | None:
    try:
        fn()
    except av.StreamError as exc:
        return str(exc)
    return None


def main() -> int:
    if WORK.exists():
        shutil.rmtree(WORK)
    WORK.mkdir(parents=True)
    records = [b"", b"\x10\x01\x02\x03", b"\x11" + b"\xff" * 300, b"\x12abc", bytes(range(256))]
    good = WORK / "good.bin"
    write_stream(good, 1, SOURCE, records)
    other = WORK / "other.bin"
    write_stream(other, 1, SOURCE, records)

    rv = av.verify(good, "postings", SOURCE, len(records), None)
    check("S1 synthetic round trip verifies (count, digest, size, kind, source)",
          rv["all_checks_passed"] is True, rv["checks"])

    rc = av.compare(good, other, "postings")
    check("S2 identical streams compare identical with zero mismatches",
          rc["identical"] is True and rc["mismatch_count"] == 0 and rc["records_compared"] == len(records), rc)

    diff = WORK / "diff.bin"
    changed = list(records)
    changed[2] = b"\x11" + b"\xfe" * 300
    write_stream(diff, 1, SOURCE, changed)
    rd = av.compare(good, diff, "postings")
    check("S3 one changed record is found at the right index with metadata-only witness",
          rd["identical"] is False and rd["mismatch_count"] == 1 and rd["first_mismatch_index"] == 2
          and "a_record_sha256" in rd["witnesses"][0] and "\\x11" not in json.dumps(rd["witnesses"]), rd["witnesses"][:1])

    extra = WORK / "extra.bin"
    write_stream(extra, 1, SOURCE, records + [b"tail"])
    rx = av.compare(good, extra, "postings")
    check("S4 extra trailing record in B is reported as a count difference",
          rx["identical"] is False and rx["mismatch_count"] == 1 and rx["witnesses"][0]["reason"] == "record_count_differs",
          rx["witnesses"][:1])

    bad_count = WORK / "bad_count.bin"
    write_stream(bad_count, 1, SOURCE, records, count_override=len(records) + 1)
    check("S5 header count tampered is caught by scan comparison",
          av.verify(bad_count, "postings", SOURCE, None, None)["checks"]["header_count_matches_scan"] is False, {})

    bad_digest = WORK / "bad_digest.bin"
    write_stream(bad_digest, 1, SOURCE, records, digest_override=b"\x00" * 32)
    check("S6 header digest tampered is caught by scan comparison",
          av.verify(bad_digest, "postings", SOURCE, None, None)["checks"]["header_digest_matches_scan"] is False, {})

    incomplete = WORK / "incomplete.bin"
    write_stream(incomplete, 1, SOURCE, records, complete=0)
    check("S7 incomplete stream (flag 0) is reported",
          av.verify(incomplete, "postings", SOURCE, None, None)["checks"]["complete_flag_is_1"] is False, {})

    magic = WORK / "magic.bin"
    raw = bytearray(good.read_bytes())
    raw[0:8] = b"NOTMAGIC"
    magic.write_bytes(bytes(raw))
    err = expect_error(lambda: av.verify(magic, "postings", SOURCE, None, None))
    check("S8 bad magic rejected before any scan", err == "bad magic", {"error": err})

    truncated = WORK / "truncated.bin"
    truncated.write_bytes(good.read_bytes()[:-2])
    err = expect_error(lambda: av.verify(truncated, "postings", SOURCE, None, None))
    check("S9 truncated final record rejected", err is not None and "truncated record" in err, {"error": err})

    trailing = WORK / "trailing.bin"
    trailing.write_bytes(good.read_bytes() + b"\x05\x00")
    err = expect_error(lambda: av.verify(trailing, "postings", SOURCE, None, None))
    check("S10 trailing partial length prefix rejected", err is not None and "truncated length prefix" in err, {"error": err})

    oversize = WORK / "oversize.bin"
    oversize.write_bytes(good.read_bytes()[:av.HEADER_BYTES] + struct.pack("<I", av.MAX_RECORD_BYTES + 1) + b"xx")
    err = expect_error(lambda: av.verify(oversize, "postings", SOURCE, None, None))
    check("S11 record length above cap rejected before allocation", err is not None and "above cap" in err, {"error": err})

    rk = av.verify(good, "occurrences", SOURCE, None, None)
    check("S12 wrong kind expectation is reported", rk["checks"]["kind_matches"] is False, {})

    rs = av.verify(good, "postings", "0" * 64, None, None)
    check("S13 wrong source expectation is reported", rs["checks"]["source_matches"] is False, {})

    rdig = av.verify(good, "postings", SOURCE, None, "1" * 64)
    check("S14 expected digest mismatch is reported", rdig["checks"]["expected_digest_matches"] is False, {})

    nonhex = WORK / "nonhex.bin"
    raw2 = bytearray(good.read_bytes())
    raw2[11:75] = b"Z" * 64
    nonhex.write_bytes(bytes(raw2))
    err = expect_error(lambda: av.verify(nonhex, "postings", None, None, None))
    check("S15 non-hex source digest rejected", err is not None and "not 64 lowercase hex" in err, {"error": err})

    empty = WORK / "empty.bin"
    write_stream(empty, 2, SOURCE, [])
    re_ = av.verify(empty, "occurrences", SOURCE, 0, None)
    check("S16 zero-record stream verifies", re_["all_checks_passed"] is True, re_["checks"])

    passed = sum(1 for r in results if r["passed"])
    receipt = {
        "schema": "genesis.atlas.stream-verifier-qualification/v1",
        "stage": "ATLAS-00",
        "verifier_path": "scripts/atlas_stream_verify.py",
        "verifier_sha256": hashlib.sha256((ROOT / "scripts" / "atlas_stream_verify.py").read_bytes()).hexdigest(),
        "synthetic_only": True,
        "tests_total": len(results),
        "tests_passed": passed,
        "all_passed": passed == len(results),
        "results": results,
        "generated_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }
    RECEIPT.parent.mkdir(parents=True, exist_ok=True)
    RECEIPT.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    shutil.rmtree(WORK, ignore_errors=True)
    print(f"\n{passed}/{len(results)} passed; receipt: {RECEIPT}")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
